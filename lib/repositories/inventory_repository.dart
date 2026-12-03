import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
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

  /// Resolves the available quantity for a product at one branch. Legacy
  /// products without location rows retain their existing global quantity at HQ (id <= 1),
  /// while non-HQ branches default missing rows to 0.0.
  Future<double> getProductStockAtLocation(int productId, int locationId,
      {double? fallbackQuantity}) async {
    final safeLocId = locationId > 0 ? locationId : 1;
    final rows = await db.query(
      'product_locations',
      columns: ['qty_available'],
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, safeLocId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return (rows.first['qty_available'] as num?)?.toDouble() ?? 0.0;
    }
    return safeLocId <= 1 ? (fallbackQuantity ?? 0.0) : 0.0;
  }

  /// Batch-loads per-branch stock quantities for many [productIds] in a single SQL query,
  /// eliminating N+1 queries on POS catalog load & pagination.
  Future<Map<int, double>> getProductsStockAtLocationBatch(
    List<int> productIds,
    int locationId,
  ) async {
    final uniqueIds = productIds.where((id) => id > 0).toSet().toList();
    if (uniqueIds.isEmpty) return {};
    final safeLocId = locationId > 0 ? locationId : 1;
    final placeholders = List.filled(uniqueIds.length, '?').join(',');
    final rows = await db.query(
      'product_locations',
      columns: ['product_id', 'qty_available'],
      where: 'location_id = ? AND product_id IN ($placeholders)',
      whereArgs: [safeLocId, ...uniqueIds],
    );
    return {
      for (final r in rows)
        if (r['product_id'] != null)
          (r['product_id'] as num).toInt():
              (r['qty_available'] as num?)?.toDouble() ?? 0.0,
    };
  }

  /// Batch-loads the first active FEFO batch selling price per product at [locationId]
  /// in a single SQL query.
  Future<Map<int, double>> getActiveBatchSellingPricesAtLocationBatch(
    List<int> productIds,
    int locationId,
  ) async {
    final uniqueIds = productIds.where((id) => id > 0).toSet().toList();
    if (uniqueIds.isEmpty) return {};
    final safeLocId = locationId > 0 ? locationId : 1;
    final placeholders = List.filled(uniqueIds.length, '?').join(',');
    final rows = await db.query(
      'product_serials_batches',
      columns: ['product_id', 'selling_price'],
      where:
          "status = 'in_stock' AND quantity > 0 AND location_id = ? AND selling_price > 0 AND product_id IN ($placeholders)",
      whereArgs: [safeLocId, ...uniqueIds],
      orderBy: 'expiry_date ASC, id ASC',
    );
    final prices = <int, double>{};
    for (final r in rows) {
      final pid = (r['product_id'] as num?)?.toInt();
      if (pid == null || prices.containsKey(pid)) continue;
      final sp = (r['selling_price'] as num?)?.toDouble() ?? 0.0;
      if (sp > 0) prices[pid] = sp;
    }
    return prices;
  }

  /// Batch-loads all active FEFO batches per product at [locationId] in a single SQL query,
  /// enabling zero-query cart additions and batch price display in POS.
  Future<Map<int, List<ProductSerialBatch>>> getActiveBatchesAtLocationBatch(
    List<int> productIds,
    int locationId,
  ) async {
    final uniqueIds = productIds.where((id) => id > 0).toSet().toList();
    if (uniqueIds.isEmpty) return {};
    final safeLocId = locationId > 0 ? locationId : 1;
    final placeholders = List.filled(uniqueIds.length, '?').join(',');
    final rows = await db.query(
      'product_serials_batches',
      where:
          "status = 'in_stock' AND quantity > 0 AND location_id = ? AND product_id IN ($placeholders)",
      whereArgs: [safeLocId, ...uniqueIds],
      orderBy: 'expiry_date ASC, id ASC',
    );
    final grouped = <int, List<ProductSerialBatch>>{};
    for (final r in rows) {
      final batch = ProductSerialBatch.fromMap(r);
      grouped
          .putIfAbsent(batch.productId, () => <ProductSerialBatch>[])
          .add(batch);
    }
    return grouped;
  }

  /// Resolves available stock for [productId] at [locationId] inside [txn].
  /// For Location 1 with no `product_locations` row, returns `globalQty - otherLocSum`.
  /// For secondary branches (`locationId > 1`) with no row, returns `0.0`.
  Future<double> _getBranchAvailableStock(
    DatabaseExecutor txn,
    int productId,
    int locationId,
  ) async {
    final safeLocId = locationId > 0 ? locationId : 1;
    final locRows = await txn.query(
      'product_locations',
      columns: ['qty_available'],
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, safeLocId],
      limit: 1,
    );
    if (locRows.isNotEmpty) {
      return (locRows.first['qty_available'] as num?)?.toDouble() ?? 0.0;
    }
    if (safeLocId > 1) return 0.0;
    final pRows = await txn.query(
      'products',
      columns: ['stock_quantity'],
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (pRows.isEmpty) return 0.0;
    final globalQty =
        (pRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
    final otherRows = await txn.query(
      'product_locations',
      columns: ['qty_available'],
      where: 'product_id = ? AND location_id != 1',
      whereArgs: [productId],
    );
    final otherSum = otherRows.fold<double>(
      0.0,
      (s, r) => s + ((r['qty_available'] as num?)?.toDouble() ?? 0.0),
    );
    return (globalQty - otherSum).clamp(0.0, double.infinity);
  }

  /// Moves [qty] of in-stock batch/serial rows from [fromLocationId] to [toLocationId].
  Future<void> _moveBatchesBetweenLocations(
    DatabaseExecutor txn, {
    required int productId,
    required int fromLocationId,
    required int toLocationId,
    required double qty,
  }) async {
    if (qty <= 0 || fromLocationId == toLocationId) return;
    double rem = qty;
    final rows = await txn.rawQuery(
      "SELECT * FROM product_serials_batches "
      "WHERE product_id = ? AND COALESCE(location_id, 1) = ? AND status = 'in_stock' AND COALESCE(quantity, 0) > 0 "
      "ORDER BY CASE WHEN COALESCE(expiry_date, '') = '' THEN 1 ELSE 0 END, expiry_date ASC, id ASC",
      [productId, fromLocationId],
    );
    for (final b in rows) {
      if (rem <= 0.0001) break;
      final bId = b['id'] as int;
      final bQty = (b['quantity'] as num?)?.toDouble() ?? 0.0;
      if (bQty <= rem + 0.0001) {
        await txn.update(
          'product_serials_batches',
          {'location_id': toLocationId},
          where: 'id = ?',
          whereArgs: [bId],
        );
        rem -= bQty;
      } else {
        await txn.update(
          'product_serials_batches',
          {'quantity': double.parse((bQty - rem).toStringAsFixed(4))},
          where: 'id = ?',
          whereArgs: [bId],
        );
        final clone = Map<String, Object?>.from(b)
          ..remove('id')
          ..['location_id'] = toLocationId
          ..['quantity'] = double.parse(rem.toStringAsFixed(4))
          ..['created_at'] = DateTime.now().toIso8601String();
        await txn.insert('product_serials_batches', clone);
        rem = 0.0;
      }
    }
  }

  Future<int> createStockTransfer(StockTransfer transfer) async {
    requirePermission('inventory.transfer');
    if (transfer.fromLocationId == transfer.toLocationId) {
      throw ArgumentError(
          'Source and destination locations cannot be the same.');
    }
    final items = transfer.getItems();
    for (final item in items) {
      if (!item.quantity.isFinite || item.quantity <= 0) {
        throw ArgumentError(
            'Transfer quantity for "${item.productName}" must be greater than zero.');
      }
    }
    final transferId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, transfer.date);
      final id = await txn.insert('stock_transfers', transfer.toMap());
      final affectedProductIds = <int>{};
      if (transfer.status == 'completed' || transfer.status == 'in_transit') {
        for (final item in items) {
          final available = await _getBranchAvailableStock(
              txn, item.productId, transfer.fromLocationId);
          if (available + 0.0001 < item.quantity) {
            throw StateError(
              'Insufficient stock for "${item.productName}" at ${transfer.fromLocationName} '
              '(available: ${available.toStringAsFixed(2)}, requested: ${item.quantity.toStringAsFixed(2)}).',
            );
          }
          affectedProductIds.add(item.productId);
          if (transfer.status == 'completed') {
            // When crediting Location 1 (HQ), adjust Location 1 BEFORE debiting the
            // source branch so unseeded Location 1 baseline (`global - otherLocSum`)
            // never double-counts the transferred quantity!
            if (transfer.toLocationId <= 1) {
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.toLocationId,
                delta: item.quantity,
              );
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.fromLocationId,
                delta: -item.quantity,
              );
            } else {
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.fromLocationId,
                delta: -item.quantity,
              );
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.toLocationId,
                delta: item.quantity,
              );
            }
            await _moveBatchesBetweenLocations(
              txn,
              productId: item.productId,
              fromLocationId: transfer.fromLocationId,
              toLocationId: transfer.toLocationId,
              qty: item.quantity,
            );
          } else {
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: transfer.fromLocationId,
              delta: -item.quantity,
            );
            // 'in_transit': stock left source and has not yet arrived at destination
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId,
              variationId: item.variationId,
              delta: -item.quantity,
            );
          }
        }
        await queueProductSnapshotsInTxn(txn, affectedProductIds);
      }
      return id;
    });
    notifySyncAndRealtime(
      stockChanged:
          transfer.status == 'completed' || transfer.status == 'in_transit',
      source: 'stock_transfer_create',
      extra: {'transferId': transferId},
    );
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
      await enforceFiscalLock(txn, transfer.date);
      final oldStatus = transfer.status;
      if (oldStatus == newStatus) return true;

      final items = transfer.getItems();

      // 1. Moving from pending -> in_transit or completed
      if (oldStatus == 'pending' &&
          (newStatus == 'in_transit' || newStatus == 'completed')) {
        for (final item in items) {
          final available = await _getBranchAvailableStock(
              txn, item.productId, transfer.fromLocationId);
          if (available + 0.0001 < item.quantity) {
            throw StateError(
              'Insufficient stock for "${item.productName}" at ${transfer.fromLocationName} '
              '(available: ${available.toStringAsFixed(2)}, requested: ${item.quantity.toStringAsFixed(2)}).',
            );
          }
          if (newStatus == 'completed') {
            if (transfer.toLocationId <= 1) {
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.toLocationId,
                delta: item.quantity,
              );
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.fromLocationId,
                delta: -item.quantity,
              );
            } else {
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.fromLocationId,
                delta: -item.quantity,
              );
              await adjustLocationStock(
                txn,
                productId: item.productId,
                locationId: transfer.toLocationId,
                delta: item.quantity,
              );
            }
            await _moveBatchesBetweenLocations(
              txn,
              productId: item.productId,
              fromLocationId: transfer.fromLocationId,
              toLocationId: transfer.toLocationId,
              qty: item.quantity,
            );
          } else {
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: transfer.fromLocationId,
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
          await _moveBatchesBetweenLocations(
            txn,
            productId: item.productId,
            fromLocationId: transfer.fromLocationId,
            toLocationId: transfer.toLocationId,
            qty: item.quantity,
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
            await _moveBatchesBetweenLocations(
              txn,
              productId: item.productId,
              fromLocationId: transfer.toLocationId,
              toLocationId: transfer.fromLocationId,
              qty: item.quantity,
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
      await queueProductSnapshotsInTxn(
          txn, items.map((item) => item.productId));

      return true;
    });
    if (ok) {
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'stock_transfer_status',
        extra: {'transferId': transferId},
      );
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
    requirePermission('inventory.transfer');
    final deleted = await db.transaction((txn) async {
      final rows = await txn.query('stock_transfers',
          where: 'id = ?', whereArgs: [id], limit: 1);
      final affectedProductIds = <int>{};
      if (rows.isNotEmpty) {
        final transfer = StockTransfer.fromMap(rows.first);
        await enforceFiscalLock(txn, transfer.date);
        if (transfer.status == 'completed' || transfer.status == 'in_transit') {
          for (final item in transfer.getItems()) {
            affectedProductIds.add(item.productId);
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
              await _moveBatchesBetweenLocations(
                txn,
                productId: item.productId,
                fromLocationId: transfer.toLocationId,
                toLocationId: transfer.fromLocationId,
                qty: item.quantity,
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
          await queueProductSnapshotsInTxn(txn, affectedProductIds);
        }
      }
      return await txn
          .delete('stock_transfers', where: 'id = ?', whereArgs: [id]);
    });
    if (deleted > 0) {
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'stock_transfer_delete',
        extra: {'transferId': id},
      );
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
    final isQuarantineOnly = adjType == 'damaged_return_quarantine' ||
        adjustment.locationName.trim().toLowerCase() ==
            'damaged stock quarantine';
    final safeLocId = adjustment.locationId > 0 ? adjustment.locationId : 1;
    final items = adjustment.getItems();
    final adjId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, adjustment.date);
      if (!isAddition && !isQuarantineOnly) {
        for (final item in items) {
          final deductQty = item.quantity.abs();
          if (deductQty <= 0) continue;
          final available =
              await _getBranchAvailableStock(txn, item.productId, safeLocId);
          if (available + 0.0001 < deductQty) {
            throw StateError(
              'Insufficient stock for "${item.productName}" at ${adjustment.locationName} '
              '(available: ${available.toStringAsFixed(2)}, adjustment: ${deductQty.toStringAsFixed(2)}).',
            );
          }
        }
      }
      final id = await txn.insert('stock_adjustments', adjustment.toMap());
      final affectedProductIds = <int>{};
      if (!isQuarantineOnly) {
        for (final item in items) {
          final delta = isAddition ? item.quantity.abs() : -item.quantity.abs();
          affectedProductIds.add(item.productId);
          // Adjust location stock FIRST before mutating products.stock_quantity
          await adjustLocationStock(
            txn,
            productId: item.productId,
            locationId: safeLocId,
            delta: delta,
          );
          await adjustProductAndVariationStock(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            delta: delta,
          );
        }
      }
      await queueProductSnapshotsInTxn(txn, affectedProductIds);
      return id;
    });
    dbService.invalidateReportCache();
    notifySyncAndRealtime(
      stockChanged: true,
      source: 'stock_adjustment_create',
      extra: {'adjustmentId': adjId},
    );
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
      final affectedProductIds = <int>{};
      if (rows.isNotEmpty) {
        final adj = StockAdjustment.fromMap(rows.first);
        await enforceFiscalLock(txn, adj.date);
        final adjType = adj.adjustmentType.toLowerCase();
        final isQuarantineOnly = adjType == 'damaged_return_quarantine' ||
            adj.locationName.trim().toLowerCase() == 'damaged stock quarantine';
        if (!isQuarantineOnly) {
          final wasAddition = adjType == 'increase' || adjType == 'addition';
          for (final item in adj.getItems()) {
            final reverseDelta =
                wasAddition ? -item.quantity.abs() : item.quantity.abs();
            affectedProductIds.add(item.productId);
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
        await queueProductSnapshotsInTxn(txn, affectedProductIds);
      }
      return await txn
          .delete('stock_adjustments', where: 'id = ?', whereArgs: [id]);
    });
    if (deleted > 0) {
      dbService.invalidateReportCache();
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'stock_adjustment_delete',
        extra: {'adjustmentId': id},
      );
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
      await enforceFiscalLock(txn, nowStr);
      final shrinkageItems = <StockAdjustmentItem>[];
      final surplusItems = <StockAdjustmentItem>[];
      final affectedProductIds = <int>{};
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
        final systemQty =
            await _getBranchAvailableStock(txn, productId, safeLocId);
        final costPrice = (p['purchase_price'] as num?)?.toDouble() ?? 0.0;
        final pName = p['name'] as String? ?? 'Item #$productId';
        final pSku = p['sku'] as String? ?? '';

        final delta = double.parse((countedQty - systemQty).toStringAsFixed(4));
        if (delta.abs() < 0.0001) continue;

        affectedProductIds.add(productId);
        await adjustLocationStock(
          txn,
          productId: productId,
          locationId: safeLocId,
          delta: delta,
        );
        // If product is variable and has variations, adjust the default variation so
        // variation stock sum stays in sync with products.stock_quantity.
        int? targetVarId;
        if ((p['type'] as String? ?? 'single') == 'variable') {
          final vRows = await txn.query(
            'variations',
            columns: ['id'],
            where: 'product_id = ?',
            whereArgs: [productId],
            orderBy: 'id ASC',
            limit: 1,
          );
          if (vRows.isNotEmpty) {
            targetVarId = vRows.first['id'] as int?;
          }
        }
        await adjustProductAndVariationStock(
          txn,
          productId: productId,
          variationId: targetVarId,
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

      await queueProductSnapshotsInTxn(txn, affectedProductIds);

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
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'physical_stock_count',
      );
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
    requirePermission('product.edit',
        anyOf: const ['inventory.adjust', 'purchase.create', 'pos.sell']);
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
      where: "product_id = ? AND status = 'in_stock' AND quantity > 0",
      whereArgs: [productId],
      orderBy:
          "CASE WHEN COALESCE(expiry_date, '') = '' THEN 1 ELSE 0 END, expiry_date ASC, id ASC",
    );
    return res.map((m) => ProductSerialBatch.fromMap(m)).toList();
  }

  Future<void> updateProductSerialStatus(int id, String status,
      {int? saleId, int? purchaseId}) async {
    requirePermission('product.edit',
        anyOf: const ['inventory.adjust', 'purchase.create', 'pos.sell']);
    final updates = <String, dynamic>{'status': status};
    if (saleId != null) updates['sale_id'] = saleId;
    if (purchaseId != null) updates['purchase_id'] = purchaseId;
    await db.update('product_serials_batches', updates,
        where: 'id = ?', whereArgs: [id]);
  }

  Future<int> deleteProductSerialBatch(int id) async {
    requirePermission('product.edit',
        anyOf: const ['inventory.adjust', 'purchase.create']);
    return await db
        .delete('product_serials_batches', where: 'id = ?', whereArgs: [id]);
  }

  // ===================== PRODUCT BUNDLES & SYSTEM PACKAGES (SOLAR BOM) =====================

  Future<int> addProductBundleItem(ProductBundleItem item) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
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
    requirePermission('product.edit', anyOf: const ['product.create']);
    await db.transaction((txn) async {
      await txn.delete('product_bundles',
          where: 'parent_product_id = ?', whereArgs: [parentProductId]);
      for (final itm in items) {
        await txn.insert('product_bundles', itm.toMap());
      }
    });
  }

  Future<int> deleteBundleItem(int id) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    return await db.delete('product_bundles', where: 'id = ?', whereArgs: [id]);
  }
}
