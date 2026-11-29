import 'dart:convert';
import 'package:intl/intl.dart';
import '../models/models.dart';
import 'base_repository.dart';
import 'report_repository.dart';

abstract class IInventoryRepository {
  Future<List<Product>> getProducts(
      {int? categoryId, int? brandId, String? search});
  Future<Product?> getProductById(int id);
  Future<Product?> getProductByCode(String code);
  Future<int> addProduct(Product product);
  Future<int> updateProduct(Product product);
  Future<int> deleteProduct(int id, {bool force = false});
  Future<List<Category>> getCategories();
  Future<List<Brand>> getBrands();
  Future<List<ProductSerialBatch>> getProductSerialsBatches(int productId);
  Future<ProductSerialBatch?> getProductSerialByImei(String imei);
  Future<List<ProductSerialBatch>> getActiveBatchesForProduct(int productId);
  Future<List<ProductBundleItem>> getBundleItems(int parentProductId);
}

/// Manages stock transfers, stock adjustments, IMEI/serial batches, and product BOM bundles,
/// while exposing catalog queries through [ProductRepository].
class InventoryRepository extends BaseRepository
    implements IInventoryRepository {
  const InventoryRepository([super.dbService]);

  @override
  Future<List<Product>> getProducts(
          {int? categoryId, int? brandId, String? search}) =>
      dbService.productRepo.getProducts(
          categoryId: categoryId, brandId: brandId, search: search);

  @override
  Future<Product?> getProductById(int id) =>
      dbService.productRepo.getProductById(id);

  @override
  Future<Product?> getProductByCode(String code) =>
      dbService.productRepo.getProductByCode(code);

  @override
  Future<int> addProduct(Product product) =>
      dbService.productRepo.addProduct(product);

  @override
  Future<int> updateProduct(Product product) =>
      dbService.productRepo.updateProduct(product);

  @override
  Future<int> deleteProduct(int id, {bool force = false}) =>
      dbService.productRepo.deleteProduct(id, force: force);

  @override
  Future<List<Category>> getCategories() =>
      dbService.productRepo.getCategories();

  @override
  Future<List<Brand>> getBrands() => dbService.productRepo.getBrands();

  Future<String> generateNextTransferRef() async {
    final rows =
        await db.rawQuery('SELECT MAX(id) as max_id FROM stock_transfers');
    final maxId = (rows.first['max_id'] as int?) ?? 0;
    return 'ST-${DateTime.now().year}-${(maxId + 1).toString().padLeft(4, '0')}';
  }

  Future<List<StockTransfer>> getStockTransfers() async {
    final rows = await db.query('stock_transfers', orderBy: 'id DESC');
    return rows.map((e) => StockTransfer.fromMap(e)).toList();
  }

  Future<Map<int, double>> getProductLocationStocks(int productId) async {
    final rows = await db.query(
      'product_locations',
      where: 'product_id = ?',
      whereArgs: [productId],
    );
    return {
      for (final r in rows)
        (r['location_id'] as int? ?? 1):
            (r['qty_available'] as num?)?.toDouble() ?? 0.0,
    };
  }

  Future<int> createStockTransfer(StockTransfer transfer) async {
    requirePermission('inventory.transfer');
    if (transfer.fromLocationId == transfer.toLocationId) {
      throw ArgumentError(
          'Source and destination locations cannot be the same.');
    }
    final transferId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, transfer.date);
      final id = await txn.insert('stock_transfers', transfer.toMap());
      // Deduct stock from source location BEFORE mutating global stock (prevents Branch 1 2x deduction).
      // Global `products.stock_quantity` represents available company stock across all branches:
      // - While 'in_transit': source branch decreases by qty, global available decreases by qty.
      // - When 'completed': source branch decreases by qty, destination branch increases by qty,
      //   so net company-wide stock remains unchanged (SUM(product_locations) == products.stock_quantity).
      if (transfer.status == 'completed' || transfer.status == 'in_transit') {
        for (final item in transfer.getItems()) {
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: transfer.fromLocationId,
            delta: -item.quantity,
          );
          if (transfer.status == 'completed') {
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: transfer.toLocationId,
              delta: item.quantity,
            );
          } else {
            // 'in_transit': stock left source and has not yet arrived at destination
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId,
              variationId: item.variationId,
              delta: -item.quantity,
            );
          }
        }
      }
      return id;
    });
    await recordActivity(
      action: 'created',
      entityType: 'stock_transfer',
      entityId: transferId,
      newValues: {
        'ref_no': transfer.refNo,
        'status': transfer.status,
        'final_total': transfer.finalTotal,
      },
    );
    return transferId;
  }

  /// Update stock transfer status (e.g. 'pending' -> 'in_transit', 'in_transit' -> 'completed', or revert)
  Future<bool> updateStockTransferStatus(
      int transferId, String newStatus) async {
    requirePermission('inventory.transfer');
    final ok = await db.transaction((txn) async {
      final rows = await txn.query('stock_transfers',
          where: 'id = ?', whereArgs: [transferId], limit: 1);
      if (rows.isEmpty) return false;
      final transfer = StockTransfer.fromMap(rows.first);
      final oldStatus = transfer.status;
      if (oldStatus == newStatus) return true;

      final items = transfer.getItems();

      // 1. Moving from pending -> in_transit or completed
      if (oldStatus == 'pending' &&
          (newStatus == 'in_transit' || newStatus == 'completed')) {
        for (final item in items) {
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: transfer.fromLocationId,
            delta: -item.quantity,
          );
          if (newStatus == 'completed') {
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: transfer.toLocationId,
              delta: item.quantity,
            );
          } else {
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId,
              variationId: item.variationId,
              delta: -item.quantity,
            );
          }
        }
      }
      // 2. Moving from in_transit -> completed: credit destination AND restore global available stock
      else if (oldStatus == 'in_transit' && newStatus == 'completed') {
        for (final item in items) {
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: transfer.toLocationId,
            delta: item.quantity,
          );
          await adjustProductAndVariationStock(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            delta: item.quantity,
          );
        }
      }
      // 3. Reverting completed -> in_transit: remove destination credit and mark global stock in-transit
      else if (oldStatus == 'completed' && newStatus == 'in_transit') {
        for (final item in items) {
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: transfer.toLocationId,
            delta: -item.quantity,
          );
          await adjustProductAndVariationStock(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            delta: -item.quantity,
          );
        }
      }
      // 4. Reverting in_transit or completed -> pending
      else if ((oldStatus == 'in_transit' || oldStatus == 'completed') &&
          newStatus == 'pending') {
        for (final item in items) {
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: transfer.fromLocationId,
            delta: item.quantity,
          );
          if (oldStatus == 'completed') {
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: transfer.toLocationId,
              delta: -item.quantity,
            );
          } else {
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId,
              variationId: item.variationId,
              delta: item.quantity,
            );
          }
        }
      }

      // Update transfer record status
      await txn.update(
        'stock_transfers',
        {'status': newStatus},
        where: 'id = ?',
        whereArgs: [transferId],
      );

      return true;
    });
    if (ok) {
      await recordActivity(
        action: 'updated',
        entityType: 'stock_transfer',
        entityId: transferId,
        newValues: {'status': newStatus},
      );
    }
    return ok;
  }

  Future<int> deleteStockTransfer(int id) async {
    final deleted = await db.transaction((txn) async {
      final rows = await txn.query('stock_transfers',
          where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isNotEmpty) {
        final transfer = StockTransfer.fromMap(rows.first);
        if (transfer.status == 'completed' || transfer.status == 'in_transit') {
          for (final item in transfer.getItems()) {
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: transfer.fromLocationId,
              delta: item.quantity,
            );
            if (transfer.status == 'completed') {
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.toLocationId,
                delta: -item.quantity,
              );
            } else {
              await adjustProductAndVariationStock(
                txn,
                productId: item.productId,
                delta: item.quantity,
              );
            }
          }
        }
      }
      return await txn
          .delete('stock_transfers', where: 'id = ?', whereArgs: [id]);
    });
    if (deleted > 0) {
      await recordActivity(
        action: 'deleted',
        entityType: 'stock_transfer',
        entityId: id,
      );
    }
    return deleted;
  }

  // Stock Adjustments
  Future<String> generateNextAdjustmentRef() async {
    final rows =
        await db.rawQuery('SELECT MAX(id) as max_id FROM stock_adjustments');
    final maxId = (rows.first['max_id'] as int?) ?? 0;
    return 'ADJ-${DateTime.now().year}-${(maxId + 1).toString().padLeft(4, '0')}';
  }

  Future<List<StockAdjustment>> getStockAdjustments() async {
    final rows = await db.query('stock_adjustments', orderBy: 'id DESC');
    return rows.map((e) => StockAdjustment.fromMap(e)).toList();
  }

  Future<int> createStockAdjustment(StockAdjustment adjustment) async {
    requirePermission('inventory.adjust');
    final adjType = adjustment.adjustmentType.toLowerCase();
    final isAddition = adjType == 'increase' || adjType == 'addition';
    final adjId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, adjustment.date);
      final id = await txn.insert('stock_adjustments', adjustment.toMap());
      for (final item in adjustment.getItems()) {
        final delta = isAddition ? item.quantity.abs() : -item.quantity.abs();
        // Adjust location stock FIRST before mutating products.stock_quantity
        await adjustLocationStock(
          txn,
          productId: item.productId,
          locationId: adjustment.locationId > 0 ? adjustment.locationId : 1,
          delta: delta,
        );
        await adjustProductAndVariationStock(
          txn,
          productId: item.productId,
          variationId: item.variationId,
          delta: delta,
        );
      }
      return id;
    });
    await recordActivity(
      action: 'created',
      entityType: 'stock_adjustment',
      entityId: adjId,
      newValues: {
        'ref_no': adjustment.refNo,
        'adjustment_type': adjustment.adjustmentType,
        'total_amount': adjustment.totalAmount,
        'recovered_amount': adjustment.recoveredAmount,
      },
    );
    return adjId;
  }

  Future<int> deleteStockAdjustment(int id) async {
    requirePermission('inventory.adjust');
    final deleted = await db.transaction((txn) async {
      final rows = await txn.query('stock_adjustments',
          where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isNotEmpty) {
        final adj = StockAdjustment.fromMap(rows.first);
        await enforceFiscalLock(txn, adj.date);
        final adjType = adj.adjustmentType.toLowerCase();
        final wasAddition = adjType == 'increase' || adjType == 'addition';
        for (final item in adj.getItems()) {
          final reverseDelta =
              wasAddition ? -item.quantity.abs() : item.quantity.abs();
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: adj.locationId > 0 ? adj.locationId : 1,
            delta: reverseDelta,
          );
          await adjustProductAndVariationStock(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            delta: reverseDelta,
          );
        }
      }
      return await txn
          .delete('stock_adjustments', where: 'id = ?', whereArgs: [id]);
    });
    if (deleted > 0) {
      await recordActivity(
        action: 'deleted',
        entityType: 'stock_adjustment',
        entityId: id,
      );
    }
    return deleted;
  }

  /// Posts an atomic physical barcode stock-take (cycle count) batch, splitting
  /// negative variances into shrinkage (`normal`) and positive variances into
  /// found-stock (`increase`) adjustments while updating branch & global stock.
  Future<Map<String, dynamic>> submitPhysicalStockCount({
    required Map<int, double> countedQuantities,
    int locationId = 1,
    String locationName = 'Main Branch HQ',
    String reason = 'Physical Barcode Cycle Count',
  }) async {
    requirePermission('inventory.audit', anyOf: const ['inventory.adjust']);
    if (countedQuantities.isEmpty) {
      return {
        'adjustedCount': 0,
        'shrinkageCount': 0,
        'surplusCount': 0,
        'shrinkageCost': 0.0,
        'surplusCost': 0.0,
        'adjustmentIds': <int>[],
      };
    }
    for (final entry in countedQuantities.entries) {
      if (entry.value < 0) {
        throw ArgumentError(
          'Physical counted quantity for product #${entry.key} cannot be negative (${entry.value}).',
        );
      }
    }

    final safeLocId = locationId > 0 ? locationId : 1;
    final nowStr = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    final summary = await db.transaction((txn) async {
      final shrinkageItems = <StockAdjustmentItem>[];
      final surplusItems = <StockAdjustmentItem>[];
      double shrinkageCost = 0.0;
      double surplusCost = 0.0;

      for (final entry in countedQuantities.entries) {
        final productId = entry.key;
        final countedQty = entry.value;
        final pRows = await txn.query(
          'products',
          where: 'id = ?',
          whereArgs: [productId],
          limit: 1,
        );
        if (pRows.isEmpty) continue;
        final p = pRows.first;
        final manageStock = (p['manage_stock'] as int? ?? 1) != 0;
        if (!manageStock) continue;
        final systemQty = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final costPrice = (p['purchase_price'] as num?)?.toDouble() ?? 0.0;
        final pName = p['name'] as String? ?? 'Item #$productId';
        final pSku = p['sku'] as String? ?? '';

        final delta = double.parse((countedQty - systemQty).toStringAsFixed(4));
        if (delta.abs() < 0.0001) continue;

        await adjustLocationStock(
          txn,
          productId: productId,
          locationId: safeLocId,
          delta: delta,
        );
        await adjustProductAndVariationStock(
          txn,
          productId: productId,
          delta: delta,
        );

        final absQty = delta.abs();
        final itemVal = double.parse((absQty * costPrice).toStringAsFixed(2));
        final adjItem = StockAdjustmentItem(
          productId: productId,
          productName: pName,
          sku: pSku,
          quantity: absQty,
          unitPrice: costPrice,
        );
        if (delta < 0) {
          shrinkageItems.add(adjItem);
          shrinkageCost =
              double.parse((shrinkageCost + itemVal).toStringAsFixed(2));
        } else {
          surplusItems.add(adjItem);
          surplusCost =
              double.parse((surplusCost + itemVal).toStringAsFixed(2));
        }
      }

      final maxRows =
          await txn.rawQuery('SELECT MAX(id) as max_id FROM stock_adjustments');
      int nextSeq = ((maxRows.first['max_id'] as int?) ?? 0) + 1;
      final adjustmentIds = <int>[];

      if (shrinkageItems.isNotEmpty) {
        final ref =
            'CNT-${DateTime.now().year}-${nextSeq.toString().padLeft(4, '0')}-SHK';
        nextSeq++;
        final adj = StockAdjustment(
          refNo: ref,
          locationId: safeLocId,
          locationName: locationName,
          adjustmentType: 'normal',
          totalAmount: shrinkageCost,
          recoveredAmount: 0.0,
          reason: '$reason (Shrinkage)',
          date: nowStr,
          itemsJson: jsonEncode(shrinkageItems.map((e) => e.toMap()).toList()),
        );
        adjustmentIds.add(await txn.insert('stock_adjustments', adj.toMap()));
      }

      if (surplusItems.isNotEmpty) {
        final ref =
            'CNT-${DateTime.now().year}-${nextSeq.toString().padLeft(4, '0')}-SUR';
        final adj = StockAdjustment(
          refNo: ref,
          locationId: safeLocId,
          locationName: locationName,
          adjustmentType: 'increase',
          totalAmount: surplusCost,
          recoveredAmount: 0.0,
          reason: '$reason (Surplus)',
          date: nowStr,
          itemsJson: jsonEncode(surplusItems.map((e) => e.toMap()).toList()),
        );
        adjustmentIds.add(await txn.insert('stock_adjustments', adj.toMap()));
      }

      return {
        'adjustedCount': shrinkageItems.length + surplusItems.length,
        'shrinkageCount': shrinkageItems.length,
        'surplusCount': surplusItems.length,
        'shrinkageCost': shrinkageCost,
        'surplusCost': surplusCost,
        'adjustmentIds': adjustmentIds,
      };
    });

    if ((summary['adjustedCount'] as int) > 0) {
      await recordActivity(
        action: 'physical_stock_count',
        entityType: 'stock_adjustment',
        entityId: (summary['adjustmentIds'] as List<int>).firstOrNull,
        newValues: summary,
      );
      ReportRepository.clearCache();
    }
    return summary;
  }

  // ===================== SERIAL NUMBERS & BATCHES (IMEI / EXPIRY FIFO) =====================

  Future<int> addProductSerialBatch(ProductSerialBatch item) async {
    return await db.insert('product_serials_batches', item.toMap());
  }

  @override
  Future<List<ProductSerialBatch>> getProductSerialsBatches(int productId,
      {String? status}) async {
    final where = (status != null && status != 'All')
        ? 'product_id = ? AND status = ?'
        : 'product_id = ?';
    final whereArgs =
        (status != null && status != 'All') ? [productId, status] : [productId];

    final res = await db.query(
      'product_serials_batches',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'id ASC',
    );
    return res.map((m) => ProductSerialBatch.fromMap(m)).toList();
  }

  @override
  Future<ProductSerialBatch?> getProductSerialByImei(String imei) async {
    final clean = imei.trim();
    if (clean.isEmpty) return null;
    final res = await db.query(
      'product_serials_batches',
      where: 'serial_number_1 = ? OR serial_number_2 = ?',
      whereArgs: [clean, clean],
      limit: 1,
    );
    if (res.isEmpty) return null;
    return ProductSerialBatch.fromMap(res.first);
  }

  @override
  Future<List<ProductSerialBatch>> getActiveBatchesForProduct(
      int productId) async {
    final res = await db.query(
      'product_serials_batches',
      where: "product_id = ? AND status = 'in_stock'",
      whereArgs: [productId],
      orderBy: 'expiry_date ASC, id ASC',
    );
    return res.map((m) => ProductSerialBatch.fromMap(m)).toList();
  }

  Future<void> updateProductSerialStatus(int id, String status,
      {int? saleId, int? purchaseId}) async {
    final updates = <String, dynamic>{'status': status};
    if (saleId != null) updates['sale_id'] = saleId;
    if (purchaseId != null) updates['purchase_id'] = purchaseId;
    await db.update('product_serials_batches', updates,
        where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteProductSerialBatch(int id) async {
    return await db
        .delete('product_serials_batches', where: 'id = ?', whereArgs: [id]);
  }

  // ===================== PRODUCT BUNDLES & SYSTEM PACKAGES (SOLAR BOM) =====================

  Future<int> addProductBundleItem(ProductBundleItem item) async {
    return await db.insert('product_bundles', item.toMap());
  }

  @override
  Future<List<ProductBundleItem>> getBundleItems(int parentProductId) async {
    final res = await db.query(
      'product_bundles',
      where: 'parent_product_id = ?',
      whereArgs: [parentProductId],
      orderBy: 'sort_order ASC, id ASC',
    );
    return res.map((m) => ProductBundleItem.fromMap(m)).toList();
  }

  Future<void> saveBundleItems(
      int parentProductId, List<ProductBundleItem> items) async {
    await db.transaction((txn) async {
      await txn.delete('product_bundles',
          where: 'parent_product_id = ?', whereArgs: [parentProductId]);
      for (final itm in items) {
        await txn.insert('product_bundles', itm.toMap());
      }
    });
  }

  Future<int> deleteBundleItem(int id) async {
    return await db.delete('product_bundles', where: 'id = ?', whereArgs: [id]);
  }
}
