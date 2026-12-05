import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../core/money.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import '../services/database_schema.dart';
import '../services/database_service.dart';
import 'base_repository.dart';

abstract class ISalesRepository {
  Future<Sale> createSale({
    required Sale sale,
    required List<CartItem> items,
    List<Map<String, dynamic>>? splitTenders,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String chequeDocumentPath = '',
    int pointsRedeemed = 0,
    int pointsEarned = 0,
    bool? enforceStock,
    double netExchangeRefund = 0.0,
    String exchangeRefundMethod = '',
  });
  Future<List<Sale>> getSales(
      {String? status, String? search, int? limit, int? offset});
  Future<List<Sale>> getRecentSales({int limit = 10});
  Future<PagedResult<Sale>> getSalesPaged({
    String? status,
    String? search,
    String conversionFilter = 'all',
    int? locationId,
    int? customerId,
    String? paymentStatus,
    int page = 1,
    int pageSize = 25,
    int? cursorId,
    bool includeTotalCount = true,
  });
  Future<List<Sale>> getQuotations(
      {String? search, String conversionFilter = 'all'});
  Future<Sale> convertQuotationToInvoice(
      {required int quotationId,
      String paymentMethod = 'cash',
      double? paidAmount,
      String note = ''});
  Future<List<SaleItem>> getSaleItems(int saleId);
  Future<void> settleSalePayment({
    required int saleId,
    required double amountPaid,
    required String paymentMethod,
    String accountName = 'Cash Register',
    String refNo = '',
    String note = '',
    String createdBy = 'Cashier',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String documentPath = '',
  });
  Future<void> transferSaleToCustomer({
    required int saleId,
    required Contact contact,
  });
  Future<int> parkSale(ParkedSale parked);
  Future<List<ParkedSale>> getParkedSales();
  Future<int> deleteParkedSale(int id);
}

/// Manages POS sales, invoice numbering, parked carts, due settlements, and sales returns.
class SalesRepository extends BaseRepository implements ISalesRepository {
  const SalesRepository([super.dbService]);

  // POS & Sales
  Future<String> generateNextInvoiceNo() async {
    return _generateUniqueInvoiceNo(db, prefix: 'INV-');
  }

  Future<String> _generateUniqueInvoiceNo(
    DatabaseExecutor executor, {
    String prefix = 'INV-',
  }) async {
    final maxIdRows =
        await executor.rawQuery('SELECT MAX(id) as max_id FROM sales');
    int nextNum = ((maxIdRows.first['max_id'] as int?) ?? 1000) + 1;

    final existingRows = await executor.rawQuery(
      "SELECT invoice_no FROM sales WHERE invoice_no LIKE ?",
      ['$prefix%'],
    );
    final existingSet = <String>{};
    for (final row in existingRows) {
      final inv = (row['invoice_no'] as String?) ?? '';
      existingSet.add(inv);
      final suffix = inv.substring(prefix.length);
      final parsed = int.tryParse(suffix);
      if (parsed != null && parsed >= nextNum) {
        nextNum = parsed + 1;
      }
    }

    String candidate = '$prefix$nextNum';
    while (existingSet.contains(candidate)) {
      nextNum++;
      candidate = '$prefix$nextNum';
    }
    return candidate;
  }

  Future<String> _ensureUniqueInvoiceNo(
    DatabaseExecutor executor,
    String desired,
  ) async {
    final trimmed = desired.trim();
    if (trimmed.isEmpty) {
      return _generateUniqueInvoiceNo(executor);
    }
    final dup = await executor.query(
      'sales',
      columns: ['id'],
      where: 'invoice_no = ?',
      whereArgs: [trimmed],
      limit: 1,
    );
    if (dup.isEmpty) return trimmed;
    final match = RegExp(r'^(.*?)(\d+)$').firstMatch(trimmed);
    final prefix = match != null ? match.group(1)! : '$trimmed-';
    return _generateUniqueInvoiceNo(executor, prefix: prefix);
  }

  Future<void> _adjustRegisterBucket(
    DatabaseExecutor executor, {
    int? cashRegisterId,
    required String column,
    required double delta,
    bool fallbackToOpenRegister = true,
  }) async {
    if (delta.abs() < 0.0001) return;
    if (cashRegisterId != null && cashRegisterId > 0) {
      final updated = await executor.rawUpdate(
        'UPDATE cash_registers SET $column = $column + ? WHERE id = ?',
        [delta, cashRegisterId],
      );
      if (updated > 0 || !fallbackToOpenRegister) return;
    } else if (!fallbackToOpenRegister) {
      return;
    }
    await executor.rawUpdate(
      "UPDATE cash_registers SET $column = $column + ? WHERE status = 'open'",
      [delta],
    );
  }

  List<Map<String, dynamic>>? _normalizeSplitTenders(
    List<Map<String, dynamic>>? rawSplits,
    double effectivePaid,
  ) {
    if (rawSplits == null || rawSplits.isEmpty) return rawSplits;
    double totalCents = 0;
    double cashCents = 0;
    double nonCashCents = 0;
    final cleaned = <Map<String, dynamic>>[];
    for (final st in rawSplits) {
      final amt = (st['amount'] as num?)?.toDouble() ?? 0.0;
      if (amt < -0.001) {
        throw StateError(
            'Negative split payment tender ($amt) is not allowed.');
      }
      final cents = Money.toPaisa(amt);
      if (cents <= 0) continue;
      final method = (st['method'] as String? ?? 'cash').trim();
      if (method.toLowerCase() == 'cash') {
        cashCents += cents;
      } else {
        nonCashCents += cents;
      }
      totalCents += cents;
      cleaned.add({...st, 'method': method, 'amount': Money.fromPaisa(cents)});
    }
    final paidCents = Money.toPaisa(effectivePaid).toDouble();
    if (nonCashCents > paidCents + 0.5) {
      throw StateError(
        'Non-cash split tenders (${(nonCashCents / 100.0).toStringAsFixed(2)}) exceed payable total (${effectivePaid.toStringAsFixed(2)}).',
      );
    }
    if (totalCents > paidCents + 0.5) {
      double excessCents = totalCents - paidCents;
      if (excessCents > cashCents + 0.5) {
        throw StateError(
          'Split payment change (${(excessCents / 100.0).toStringAsFixed(2)}) exceeds cash tendered (${(cashCents / 100.0).toStringAsFixed(2)}).',
        );
      }
      final normalized = <Map<String, dynamic>>[];
      for (final st in cleaned) {
        final m = (st['method'] as String).toLowerCase();
        if (m == 'cash' && excessCents > 0) {
          final curCents = ((st['amount'] as double) * 100).round().toDouble();
          final deduct = curCents < excessCents ? curCents : excessCents;
          final remCents = curCents - deduct;
          excessCents -= deduct;
          if (remCents > 0) {
            normalized.add({...st, 'amount': remCents / 100.0});
          }
        } else {
          normalized.add(st);
        }
      }
      return normalized;
    }
    return cleaned;
  }

  /// Computes the exclusive portion of [sale.taxAmount] that is added on top
  /// of item prices (excluding per-line tax-inclusive items).
  double _exclusiveOrderTaxForSale(Sale sale, List<CartItem> items) {
    if (sale.taxAmount <= 0) return 0.0;
    final posItems = items.where((i) => i.quantity > 0).toList();
    if (posItems.isEmpty) return sale.taxAmount;
    if (posItems.every((i) => i.taxInclusive)) return 0.0;
    if (posItems.every((i) => !i.taxInclusive)) return sale.taxAmount;

    final netSum = posItems.fold<double>(0.0, (s, i) => s + i.netTaxAmount);
    if (netSum > 0 && (netSum - sale.taxAmount).abs() <= 0.05) {
      return Money.round2(
        posItems
            .where((i) => !i.taxInclusive)
            .fold<double>(0.0, (s, i) => s + i.netTaxAmount),
      );
    }
    final posSub = posItems.fold<double>(0.0, (s, i) => s + i.subtotal);
    if (posSub <= 0) return sale.taxAmount;
    final exclSub = posItems
        .where((i) => !i.taxInclusive)
        .fold<double>(0.0, (s, i) => s + i.subtotal);
    return Money.round2(sale.taxAmount * (exclSub / posSub));
  }

  Future<int> _readOriginalEarnedPoints(
    DatabaseExecutor executor,
    Sale origSale,
  ) async {
    if (origSale.id != null) {
      final logs = await executor.query(
        'activity_log',
        columns: ['new_values'],
        where: "entity_type = 'sale' AND entity_id = ?",
        whereArgs: [origSale.id],
        orderBy: 'id DESC',
        limit: 1,
      );
      if (logs.isNotEmpty) {
        final rawJson = logs.first['new_values'] as String?;
        if (rawJson != null && rawJson.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawJson);
            if (decoded is Map && decoded.containsKey('points_earned')) {
              return (decoded['points_earned'] as num?)?.toInt() ?? 0;
            }
          } catch (_) {}
        }
      }
    }
    final match = RegExp(r'Earned \+(\d+)').firstMatch(origSale.note);
    return match != null ? (int.tryParse(match.group(1)!) ?? 0) : 0;
  }

  Future<int> _readPreviousLoyaltyDelta(
    DatabaseExecutor executor,
    int saleId,
    String oldNote,
  ) async {
    final logs = await executor.query(
      'activity_log',
      columns: ['new_values'],
      where: "entity_type = 'sale' AND entity_id = ?",
      whereArgs: [saleId],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (logs.isNotEmpty) {
      final rawJson = logs.first['new_values'] as String?;
      if (rawJson != null && rawJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawJson);
          if (decoded is Map &&
              (decoded.containsKey('points_earned') ||
                  decoded.containsKey('points_redeemed'))) {
            final earned = (decoded['points_earned'] as num?)?.toInt() ?? 0;
            final redeemed = (decoded['points_redeemed'] as num?)?.toInt() ?? 0;
            return earned - redeemed;
          }
        } catch (_) {}
      }
    }
    final earnedMatch = RegExp(r'Earned \+(\d+) pts').firstMatch(oldNote);
    final redeemedMatch = RegExp(r'Redeemed (\d+) pts').firstMatch(oldNote);
    final earned =
        earnedMatch != null ? (int.tryParse(earnedMatch.group(1)!) ?? 0) : 0;
    final redeemed = redeemedMatch != null
        ? (int.tryParse(redeemedMatch.group(1)!) ?? 0)
        : 0;
    return earned - redeemed;
  }

  Future<double> _resolveUnitCostAtSale(
    DatabaseExecutor txn, {
    required int? productId,
    required int? variationId,
    double fallbackCost = 0.0,
  }) async {
    if (variationId != null && variationId > 0) {
      final vRows = await txn.query(
        'variations',
        columns: ['purchase_price'],
        where: 'id = ?',
        whereArgs: [variationId],
        limit: 1,
      );
      if (vRows.isNotEmpty) {
        final vCost =
            (vRows.first['purchase_price'] as num?)?.toDouble() ?? 0.0;
        if (vCost > 0) return vCost;
      }
    }
    if (productId != null && productId > 0) {
      final pRows = await txn.query(
        'products',
        columns: ['purchase_price'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (pRows.isNotEmpty) {
        final pCost =
            (pRows.first['purchase_price'] as num?)?.toDouble() ?? 0.0;
        if (pCost > 0) return pCost;
      }
    }
    return fallbackCost > 0 ? fallbackCost : 0.0;
  }

  @override
  Future<Sale> createSale({
    required Sale sale,
    required List<CartItem> items,
    List<Map<String, dynamic>>? splitTenders,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String chequeDocumentPath = '',
    int pointsRedeemed = 0,
    int pointsEarned = 0,
    bool? enforceStock,
    double netExchangeRefund = 0.0,
    String exchangeRefundMethod = '',
  }) async {
    requirePermission('sale.create',
        anyOf: const ['pos.access', 'quotation.manage']);
    if (sale.paidAmount < -0.001 && sale.totalAmount >= 0) {
      throw StateError('Negative payment tender is not allowed.');
    }
    Future<Sale> runCreateTxn() => db.transaction((txn) async {
          if (sale.saleStatus == 'final') {
            await enforceFiscalLock(txn, sale.createdAt);
          }
          int? activeRegisterId = sale.cashRegisterId;
          if (activeRegisterId == null && sale.saleStatus == 'final') {
            final regRows = await txn.query(
              'cash_registers',
              columns: ['id'],
              where: "status = 'open'",
              orderBy: 'id DESC',
              limit: 1,
            );
            if (regRows.isNotEmpty) {
              activeRegisterId = regRows.first['id'] as int?;
            }
          }

          final shouldEnforceStock =
              enforceStock ?? !(await _isOversellingAllowed(txn));
          if (shouldEnforceStock && sale.saleStatus == 'final') {
            await _enforceAggregatedStock(
              txn,
              lines: [
                for (final item in items)
                  if (item.product.id != null && item.quantity > 0)
                    (
                      productId: item.product.id!,
                      variationId: item.variationId,
                      baseQty: (item.quantity + item.bonusQuantity) *
                          (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0),
                    ),
              ],
              locationId: sale.locationId,
            );
          }

          final exclusiveTaxAmt = _exclusiveOrderTaxForSale(sale, items);
          final computedCartNet = double.parse(
            (sale.subtotal - sale.discount + exclusiveTaxAmt + sale.shipping)
                .toStringAsFixed(2),
          );
          final resolvedRefund = Money.gt(netExchangeRefund, 0.0)
              ? Money.round2(netExchangeRefund)
              : (Money.lt(sale.totalAmount, 0.0)
                  ? Money.round2(sale.totalAmount.abs())
                  : (computedCartNet < -0.005
                      ? Money.round2(computedCartNet.abs())
                      : 0.0));
          final effectiveTotal = resolvedRefund > 0
              ? 0.0
              : Money.clampNonNegative(sale.totalAmount);
          final effectivePaid = resolvedRefund > 0
              ? 0.0
              : Money.round2(sale.paidAmount.clamp(0.0, effectiveTotal));
          final effectivePayStatus = resolvedRefund > 0
              ? 'paid'
              : (Money.gte(effectivePaid, effectiveTotal)
                  ? 'paid'
                  : (Money.gt(effectivePaid, 0.0) ? 'partial' : 'due'));
          final normalizedSplits = resolvedRefund > 0
              ? const <Map<String, dynamic>>[]
              : _normalizeSplitTenders(splitTenders, effectivePaid);
          final safePointsEarned =
              (pointsEarned < 0 || resolvedRefund > 0) ? 0 : pointsEarned;
          final safePointsRedeemed = pointsRedeemed < 0 ? 0 : pointsRedeemed;

          // 1. Allocate invoice_no inside transaction and guarantee uniqueness
          final requestedInvoiceNo = sale.invoiceNo.trim().isNotEmpty
              ? sale.invoiceNo.trim()
              : await dbService.settingsRepo
                  .generateNextInvoiceNumberInTxn(txn);
          final uniqueInvoiceNo =
              await _ensureUniqueInvoiceNo(txn, requestedInvoiceNo);
          final saleMap = sale.toMap();
          saleMap['invoice_no'] = uniqueInvoiceNo;
          saleMap['total_amount'] = effectiveTotal;
          saleMap['paid_amount'] = effectivePaid;
          saleMap['due_amount'] = double.parse(
            (effectiveTotal - effectivePaid)
                .clamp(0.0, double.infinity)
                .toStringAsFixed(2),
          );
          saleMap['payment_status'] = effectivePayStatus;
          if (activeRegisterId != null) {
            saleMap['cash_register_id'] = activeRegisterId;
          }
          final saleId = await txn.insert('sales', saleMap);

          // 2. Insert items, decrement stock & location stock, and FEFO batches
          final totalPosSub = items
              .where((i) => i.quantity > 0 && i.subtotal > 0)
              .fold<double>(0.0, (s, i) => s + i.subtotal);
          final affectedProductIds = <int>{};
          for (final item in items) {
            final unitCost = await _resolveUnitCostAtSale(
              txn,
              productId: item.product.id,
              variationId: item.variationId,
              fallbackCost: item.unitCostAtSale > 0
                  ? item.unitCostAtSale
                  : item.product.purchasePrice,
            );
            item.unitCostAtSale = unitCost;
            if (item.netTaxAmount <= 0 &&
                sale.taxAmount > 0 &&
                item.quantity > 0 &&
                totalPosSub > 0) {
              item.netTaxAmount = double.parse(
                (sale.taxAmount * (item.subtotal / totalPosSub) +
                        item.taxAmount)
                    .toStringAsFixed(2),
              );
            }
            final saleItemId =
                await txn.insert('sale_items', item.toMap(saleId));

            if (sale.saleStatus == 'final' && item.product.id != null) {
              final baseDeduction = (item.quantity + item.bonusQuantity) *
                  (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);

              final isBundle = item.product.type == 'combo' ||
                  item.product.type == 'bundle' ||
                  item.product.type == 'composite';
              List<Map<String, dynamic>> bundleComponents = [];
              if (isBundle) {
                bundleComponents = await txn.query(
                  'product_bundles',
                  where: 'parent_product_id = ?',
                  whereArgs: [item.product.id!],
                );
              }

              if (bundleComponents.isNotEmpty) {
                for (final comp in bundleComponents) {
                  final subProdId = comp['sub_product_id'] as int;
                  affectedProductIds.add(subProdId);
                  final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
                  final compDeduction = baseDeduction * compQty;
                  await adjustLocationStock(
                    txn,
                    productId: subProdId,
                    locationId: sale.locationId,
                    delta: -compDeduction,
                  );
                  await adjustProductAndVariationStock(
                    txn,
                    productId: subProdId,
                    delta: -compDeduction,
                  );
                  if (compDeduction > 0) {
                    await _deductStockBatchesInOrder(
                      txn,
                      productId: subProdId,
                      baseUnits: compDeduction,
                      saleId: saleId,
                      locationId: sale.locationId,
                    );
                  }
                }
              } else {
                affectedProductIds.add(item.product.id!);
                await adjustLocationStock(
                  txn,
                  productId: item.product.id!,
                  locationId: sale.locationId,
                  delta: -baseDeduction,
                );
                await adjustProductAndVariationStock(
                  txn,
                  productId: item.product.id!,
                  variationId: item.variationId,
                  delta: -baseDeduction,
                );
              }

              // Automate FIFO/FEFO or LIFO batch / serial deduction and lock true batch COGS
              if (bundleComponents.isEmpty && baseDeduction > 0) {
                final batchUnitCost = await _deductStockBatchesInOrder(
                  txn,
                  productId: item.product.id!,
                  baseUnits: baseDeduction,
                  saleId: saleId,
                  batchNumber: item.batchNumber,
                  locationId: sale.locationId,
                );
                if (batchUnitCost != null && batchUnitCost > 0) {
                  item.unitCostAtSale = batchUnitCost;
                  await txn.update(
                    'sale_items',
                    {'unit_cost_at_sale': batchUnitCost},
                    where: 'id = ?',
                    whereArgs: [saleItemId],
                  );
                }
              } else if (bundleComponents.isEmpty && baseDeduction < 0) {
                // Negative-qty exchange line: restore returned quantity into matching batch
                final restoreUnits = -baseDeduction;
                final safeLoc = sale.locationId > 0 ? sale.locationId : 1;
                final targetBatch = (item.batchNumber ?? '').trim();
                final batchRow = await txn.rawQuery(
                  "SELECT id FROM product_serials_batches "
                  "WHERE product_id = ? AND location_id = ? "
                  "AND COALESCE(serial_number_1, '') = '' AND COALESCE(serial_number_2, '') = '' "
                  "ORDER BY "
                  "CASE WHEN ? != '' AND LOWER(TRIM(COALESCE(batch_number, ''))) = LOWER(TRIM(?)) THEN 0 ELSE 1 END, "
                  "id DESC LIMIT 1",
                  [item.product.id!, safeLoc, targetBatch, targetBatch],
                );
                if (batchRow.isNotEmpty) {
                  await txn.rawUpdate(
                    "UPDATE product_serials_batches "
                    "SET status = 'in_stock', sale_id = NULL, quantity = COALESCE(quantity, 0) + ? "
                    "WHERE id = ?",
                    [restoreUnits, batchRow.first['id']],
                  );
                }
              }
            }
          }

          final nowStr = DateTime.now().toIso8601String();
          final effectiveDue = double.parse(
            (effectiveTotal - effectivePaid)
                .clamp(0.0, double.infinity)
                .toStringAsFixed(2),
          );

          // 3. Update customer balance & loyalty points (Final sales only)
          if (sale.saleStatus == 'final') {
            if (resolvedRefund > 0) {
              final refMethod = (exchangeRefundMethod.isNotEmpty
                      ? exchangeRefundMethod
                      : sale.paymentMethod)
                  .toLowerCase();
              await _recordNegativeExchangeRefund(
                txn,
                saleId: saleId,
                sale: sale,
                refundAmount: resolvedRefund,
                refundMethod: refMethod,
                refNo: uniqueInvoiceNo,
                cashRegisterId: activeRegisterId,
                nowStr: nowStr,
              );
            } else if (sale.customerId != null && effectiveDue > 0) {
              await txn.rawUpdate(
                'UPDATE contacts SET balance = balance + ? WHERE id = ?',
                [effectiveDue, sale.customerId],
              );
            }

            if (sale.customerId != null) {
              final netPointsDelta = safePointsEarned - safePointsRedeemed;
              if (netPointsDelta != 0) {
                await txn.rawUpdate(
                  'UPDATE contacts SET loyalty_points = MAX(0, loyalty_points + ?) WHERE id = ?',
                  [netPointsDelta.toDouble(), sale.customerId],
                );
              }
            }
          }

          // 4. Update Cash register sales, Payment Accounts & Payment Transactions Ledger if final
          if (sale.saleStatus == 'final' && resolvedRefund <= 0) {
            await _recordFinalSaleTenders(
              txn,
              saleId: saleId,
              sale: sale,
              refNo: uniqueInvoiceNo,
              effectivePaid: effectivePaid,
              normalizedSplits: normalizedSplits,
              cashRegisterId: activeRegisterId,
              chequeNumber: chequeNumber,
              bankName: bankName,
              chequeDueDate: chequeDueDate,
              chequeDocumentPath: chequeDocumentPath,
              nowStr: nowStr,
            );
          }

          // Queue sale & updated product snapshots for live MySQL sync
          await queueSyncItemInTxn(
            txn,
            entityType: 'sale',
            entityId: saleId.toString(),
            action: 'create',
            payload: {
              'sale': {...saleMap, 'id': saleId},
              'items': items.map((i) => i.toMap(saleId)).toList(),
            },
          );
          await queueProductSnapshotsInTxn(txn, affectedProductIds);

          await recordActivity(
            action: 'created',
            entityType: sale.saleStatus == 'quotation' ? 'quotation' : 'sale',
            entityId: saleId,
            newValues: {
              'invoice_no': uniqueInvoiceNo,
              'customer_name': sale.customerName,
              'total_amount': effectiveTotal,
              'sale_status': sale.saleStatus,
              'points_earned': safePointsEarned,
              'points_redeemed': safePointsRedeemed,
            },
            txn: txn,
          );

          return Sale(
            id: saleId,
            invoiceNo: uniqueInvoiceNo,
            customerId: sale.customerId,
            customerName: sale.customerName,
            locationId: sale.locationId,
            cashRegisterId: activeRegisterId,
            subtotal: sale.subtotal,
            discount: sale.discount,
            taxAmount: sale.taxAmount,
            taxRate: sale.taxRate,
            shipping: sale.shipping,
            totalAmount: effectiveTotal,
            paidAmount: effectivePaid,
            paymentMethod: sale.paymentMethod,
            paymentStatus: effectivePayStatus,
            saleStatus: sale.saleStatus,
            orderStatus: sale.orderStatus,
            note: sale.note,
            createdAt: sale.createdAt,
            userName: sale.userName,
            convertedFromQuotationId: sale.convertedFromQuotationId,
            convertedToSaleId: sale.convertedToSaleId,
            convertedFromOrderId: sale.convertedFromOrderId,
            commissionAgentId: sale.commissionAgentId,
            commissionAgentName: sale.commissionAgentName,
            commissionPercent: sale.commissionPercent,
            commissionAmount: sale.commissionAmount,
            representativeName: sale.representativeName,
            taxGroupId: sale.taxGroupId,
            taxBreakdownJson: sale.taxBreakdownJson,
            items: items
                .map((e) => SaleItem(
                      saleId: saleId,
                      productId: e.product.id,
                      variationId: e.variationId,
                      variationName: e.variationName,
                      productName: e.product.name,
                      sku: e.product.sku,
                      unitPrice: e.unitPrice,
                      quantity: e.quantity,
                      bonusQuantity: e.bonusQuantity,
                      discount: e.calculatedDiscount,
                      discountType: e.discountType,
                      discountValue: e.discountValue,
                      packDiscount: e.packDiscount,
                      taxAmount: e.taxAmount,
                      taxName: e.taxName,
                      unitCostAtSale: e.unitCostAtSale,
                      netTaxAmount: e.netTaxAmount,
                      taxInclusive: e.taxInclusive,
                      unitName: e.selectedUnitName,
                      unitMultiplier: e.unitMultiplier,
                      subtotal: e.subtotal,
                    ))
                .toList(),
          );
        });
    late final Sale createdSale;
    try {
      createdSale = await runCreateTxn();
    } catch (e) {
      if (e.toString().toLowerCase().contains('no column named')) {
        await DatabaseSchema.ensureCoreLedgerColumns(db);
        createdSale = await runCreateTxn();
      } else {
        rethrow;
      }
    }
    notifySyncAndRealtime(
      stockChanged: createdSale.saleStatus == 'final',
      source: 'sale_create',
      extra: {
        'invoice_no': createdSale.invoiceNo,
        'location_id': sale.locationId,
        'product_ids': items.map((i) => i.product.id).whereType<int>().toList(),
      },
    );
    return createdSale;
  }

  Future<void> _assertWithinTransactionEditWindow(
    dynamic txn,
    Sale existing,
  ) async {
    if (existing.saleStatus != 'final') return;
    final bsRows = await txn.query(
      'business_settings',
      columns: ['transaction_edit_days'],
      orderBy: 'id DESC',
      limit: 1,
    );
    final editDays = bsRows.isNotEmpty
        ? ((bsRows.first['transaction_edit_days'] as num?)?.toInt() ?? 0)
        : 0;
    if (editDays <= 0) return;
    final created =
        DateTime.tryParse(existing.createdAt.replaceFirst(' ', 'T'));
    if (created == null) return;
    final ageDays = DateTime.now().difference(created).inDays;
    if (ageDays > editDays) {
      throw StateError(
        'Transaction edit window ($editDays days) has expired for ${existing.invoiceNo}.',
      );
    }
  }

  Future<void> _recordNegativeExchangeRefund(
    DatabaseExecutor txn, {
    required int saleId,
    required Sale sale,
    required double refundAmount,
    required String refundMethod,
    required String refNo,
    required int? cashRegisterId,
    required String nowStr,
  }) async {
    if (Money.lte(refundAmount, 0.0)) return;
    final refMethod = refundMethod.trim().toLowerCase();
    if ((refMethod == 'credit_note' ||
            refMethod == 'credit' ||
            refMethod == 'balance_adjustment') &&
        sale.customerId != null) {
      await txn.rawUpdate(
        'UPDATE contacts SET balance = balance - ? WHERE id = ?',
        [refundAmount, sale.customerId],
      );
      return;
    }

    if (refMethod == 'cash') {
      await _adjustRegisterBucket(
        txn,
        cashRegisterId: cashRegisterId,
        column: 'total_sales_cash',
        delta: -refundAmount,
      );
    }
    final acc = await adjustPaymentAccountBalance(
      txn,
      paymentMethod: refMethod == 'cash' ? 'cash' : refMethod,
      delta: -refundAmount,
    );
    final refundDate = sale.createdAt.isNotEmpty ? sale.createdAt : nowStr;
    final refundNote = 'Exchange refund for $refNo';
    final ptId = await txn.insert('payment_transactions', {
      'transaction_type': 'sale_return',
      'parent_id': saleId,
      'contact_id': sale.customerId,
      'contact_name': sale.customerName,
      'payment_method': refMethod,
      'amount': refundAmount,
      'account_id': acc.$1,
      'account_name': acc.$2,
      'cash_register_id': cashRegisterId,
      'transaction_date': refundDate,
      'ref_no': refNo,
      'note': refundNote,
      'created_by': AuthService.currentUser?.name ?? 'Cashier',
      'created_at': nowStr,
    });
    if (refMethod != 'cheque' && acc.$1 != null && acc.$1! > 0) {
      await recordAccountTransactionInTxn(
        txn,
        accountId: acc.$1!,
        type: 'debit',
        subType: 'sale_return',
        amount: refundAmount,
        refNo: refNo,
        operationDate: refundDate,
        note: refundNote,
        transactionId: saleId,
        transactionPaymentId: ptId,
        createdBy: AuthService.currentUser?.name ?? 'Cashier',
      );
    }
  }

  Future<void> _recordFinalSaleTenders(
    DatabaseExecutor txn, {
    required int saleId,
    required Sale sale,
    required String refNo,
    required double effectivePaid,
    List<Map<String, dynamic>>? normalizedSplits,
    required int? cashRegisterId,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String chequeDocumentPath = '',
    required String nowStr,
    String? noteOverride,
  }) async {
    final txnDate = sale.createdAt.isNotEmpty ? sale.createdAt : nowStr;
    final txnNote = noteOverride ?? sale.note;
    if (normalizedSplits != null && normalizedSplits.isNotEmpty) {
      for (final st in normalizedSplits) {
        final amt = (st['amount'] as num?)?.toDouble() ?? 0.0;
        final m = (st['method'] as String?)?.toLowerCase() ?? 'cash';
        if (Money.lte(amt, 0.0)) continue;
        final isCheque = m == 'cheque';
        if (!isCheque) {
          final col = m == 'cash'
              ? 'total_sales_cash'
              : (m == 'card' ? 'total_sales_card' : 'total_sales_other');
          await _adjustRegisterBucket(
            txn,
            cashRegisterId: cashRegisterId,
            column: col,
            delta: amt,
          );
        }
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: m,
          delta: amt,
          preferredAccountId: st['accountId'] as int?,
          accountNameHint: st['accountName'] as String?,
        );
        final chNo = (st['chequeNumber'] as String?) ?? chequeNumber;
        final chBank = (st['bankName'] as String?) ?? bankName;
        final chDue = (st['chequeDueDate'] as String?) ?? chequeDueDate;
        final isBankOrWallet =
            m == 'bank_transfer' || m == 'easypaisa' || m == 'jazzcash';
        final tenderDoc = (st['documentPath'] as String?) ??
            (st['chequeDocumentPath'] as String?) ??
            ((isCheque || isBankOrWallet) ? chequeDocumentPath : '');
        final ptId = await txn.insert('payment_transactions', {
          'transaction_type': 'sale',
          'parent_id': saleId,
          'contact_id': sale.customerId,
          'contact_name': sale.customerName,
          'payment_method': st['method'] ?? 'cash',
          'amount': amt,
          'account_id': acc.$1,
          'account_name': acc.$2,
          'cash_register_id': cashRegisterId,
          'transaction_date': txnDate,
          'ref_no': refNo,
          'note': txnNote,
          'created_by': AuthService.currentUser?.name ?? 'Cashier',
          'created_at': nowStr,
          'cheque_number': isCheque ? chNo : '',
          'bank_name': isCheque ? chBank : '',
          'cheque_due_date': isCheque ? chDue : '',
          'cheque_status': isCheque ? 'pending' : '',
          'document_path': tenderDoc,
        });
        if (!isCheque && acc.$1 != null && acc.$1! > 0) {
          await recordAccountTransactionInTxn(
            txn,
            accountId: acc.$1!,
            type: 'credit',
            subType: 'sale',
            amount: amt,
            refNo: refNo,
            operationDate: txnDate,
            note: txnNote,
            transactionId: saleId,
            transactionPaymentId: ptId,
            createdBy: AuthService.currentUser?.name ?? 'Cashier',
          );
        }
      }
      return;
    }

    if (Money.gt(effectivePaid, 0.0)) {
      final m = sale.paymentMethod.toLowerCase();
      final isCheque = m == 'cheque';
      if (!isCheque) {
        final col = m == 'cash'
            ? 'total_sales_cash'
            : (m == 'card' ? 'total_sales_card' : 'total_sales_other');
        await _adjustRegisterBucket(
          txn,
          cashRegisterId: cashRegisterId,
          column: col,
          delta: effectivePaid,
        );
      }
      final acc = await adjustPaymentAccountBalance(
        txn,
        paymentMethod: m,
        delta: effectivePaid,
      );
      final ptId = await txn.insert('payment_transactions', {
        'transaction_type': 'sale',
        'parent_id': saleId,
        'contact_id': sale.customerId,
        'contact_name': sale.customerName,
        'payment_method': sale.paymentMethod,
        'amount': effectivePaid,
        'account_id': acc.$1,
        'account_name': acc.$2,
        'cash_register_id': cashRegisterId,
        'transaction_date': txnDate,
        'ref_no': refNo,
        'note': txnNote,
        'created_by': AuthService.currentUser?.name ?? 'Cashier',
        'created_at': nowStr,
        'cheque_number': isCheque ? chequeNumber : '',
        'bank_name': isCheque ? bankName : '',
        'cheque_due_date': isCheque ? chequeDueDate : '',
        'cheque_status': isCheque ? 'pending' : '',
        'document_path': (isCheque ||
                m == 'bank_transfer' ||
                m == 'easypaisa' ||
                m == 'jazzcash')
            ? chequeDocumentPath
            : '',
      });
      if (!isCheque && acc.$1 != null && acc.$1! > 0) {
        await recordAccountTransactionInTxn(
          txn,
          accountId: acc.$1!,
          type: 'credit',
          subType: 'sale',
          amount: effectivePaid,
          refNo: refNo,
          operationDate: txnDate,
          note: txnNote,
          transactionId: saleId,
          transactionPaymentId: ptId,
          createdBy: AuthService.currentUser?.name ?? 'Cashier',
        );
      }
    }
  }

  Future<void> _revertRegisterTendersForSale(
    DatabaseExecutor txn,
    Sale sale,
  ) async {
    if (sale.id == null || sale.saleStatus != 'final') return;
    final txns = await txn.query(
      'payment_transactions',
      where: "transaction_type IN ('sale', 'sale_return') AND parent_id = ?",
      whereArgs: [sale.id],
    );
    if (txns.isNotEmpty) {
      for (final row in txns) {
        final amt = (row['amount'] as num?)?.toDouble() ?? 0.0;
        final m = (row['payment_method'] as String? ?? 'cash').toLowerCase();
        if (Money.lte(amt, 0.0)) continue;
        final txnType =
            (row['transaction_type'] as String? ?? 'sale').toLowerCase();
        final chStatus =
            (row['cheque_status'] as String? ?? '').trim().toLowerCase();
        if (chStatus == 'pending' ||
            chStatus == 'bounced' ||
            chStatus == 'cancelled') {
          continue;
        }
        // Sale inflow reverts by -amt; exchange sale_return outflow reverts by +amt
        final reverseDelta = txnType == 'sale_return' ? amt : -amt;
        final regId = (row['cash_register_id'] as int?) ?? sale.cashRegisterId;
        final col = m == 'cash'
            ? 'total_sales_cash'
            : (m == 'card' ? 'total_sales_card' : 'total_sales_other');
        await _adjustRegisterBucket(
          txn,
          cashRegisterId: regId,
          column: col,
          delta: reverseDelta,
          fallbackToOpenRegister: false,
        );
        final ptId = (row['id'] as num?)?.toInt();
        final reversedLedger = ptId != null &&
            ptId > 0 &&
            await reverseAccountTransactionsInTxn(
              txn,
              transactionPaymentId: ptId,
            );
        if (!reversedLedger) {
          final accId = row['account_id'] as int?;
          final accName = (row['account_name'] as String?) ?? '';
          await adjustPaymentAccountBalance(
            txn,
            paymentMethod: m,
            delta: reverseDelta,
            preferredAccountId: accId,
            accountNameHint: accName,
            skipBalanceMutationForCheque: false,
          );
        }
      }
    } else if (Money.gt(sale.paidAmount, 0.0)) {
      final m = sale.paymentMethod.toLowerCase();
      final col = m == 'cash'
          ? 'total_sales_cash'
          : (m == 'card' ? 'total_sales_card' : 'total_sales_other');
      await _adjustRegisterBucket(
        txn,
        cashRegisterId: sale.cashRegisterId,
        column: col,
        delta: -sale.paidAmount,
        fallbackToOpenRegister: false,
      );
      if (m != 'cheque') {
        await adjustPaymentAccountBalance(
          txn,
          paymentMethod: m,
          delta: -sale.paidAmount,
        );
      }
    }
  }

  Future<void> _restoreSaleBatchesInTxn(
    DatabaseExecutor txn, {
    required int saleId,
    required List<Map<String, Object?>> oldItems,
    required int locationId,
  }) async {
    final safeLoc = locationId > 0 ? locationId : 1;
    for (final row in oldItems) {
      final oldItem = SaleItem.fromMap(row);
      if (oldItem.productId == null || oldItem.quantity <= 0) continue;
      final restoreBatchQty = (oldItem.quantity + oldItem.bonusQuantity) *
          (oldItem.unitMultiplier > 0 ? oldItem.unitMultiplier : 1.0);
      if (oldItem.batchNumber != null && oldItem.batchNumber!.isNotEmpty) {
        await txn.rawUpdate(
          'UPDATE product_serials_batches '
          'SET status = \'in_stock\', sale_id = NULL, quantity = quantity + ? '
          'WHERE id = (SELECT id FROM product_serials_batches '
          'WHERE product_id = ? AND batch_number = ? AND location_id = ? '
          'AND COALESCE(serial_number_1, \'\') = \'\' AND COALESCE(serial_number_2, \'\') = \'\' '
          'ORDER BY id DESC LIMIT 1)',
          [
            restoreBatchQty,
            oldItem.productId,
            oldItem.batchNumber,
            safeLoc,
          ],
        );
      } else {
        // Restore auto-FIFO/FEFO/LIFO depleted non-serial batch even if partially consumed (`sale_id IS NULL`)
        final targetBatchRows = await txn.rawQuery(
          'SELECT id FROM product_serials_batches '
          'WHERE product_id = ? AND location_id = ? '
          'AND COALESCE(serial_number_1, \'\') = \'\' AND COALESCE(serial_number_2, \'\') = \'\' '
          'ORDER BY CASE WHEN sale_id = ? THEN 0 ELSE 1 END, id DESC LIMIT 1',
          [oldItem.productId, safeLoc, saleId],
        );
        if (targetBatchRows.isNotEmpty) {
          await txn.rawUpdate(
            'UPDATE product_serials_batches '
            'SET status = \'in_stock\', sale_id = NULL, quantity = COALESCE(quantity, 0) + ? '
            'WHERE id = ?',
            [restoreBatchQty, targetBatchRows.first['id']],
          );
        }
      }
    }
    await txn.rawUpdate(
      'UPDATE product_serials_batches '
      'SET status = \'in_stock\', sale_id = NULL '
      'WHERE sale_id = ?',
      [saleId],
    );
  }

  Future<Sale> updateSale({
    required int saleId,
    required Sale sale,
    required List<CartItem> items,
    List<Map<String, dynamic>>? splitTenders,
    int pointsRedeemed = 0,
    int pointsEarned = 0,
    double netExchangeRefund = 0.0,
    String exchangeRefundMethod = '',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String chequeDocumentPath = '',
  }) async {
    requirePermission('sale.edit',
        anyOf: const ['sale.create', 'pos.access', 'quotation.manage']);
    if (sale.paidAmount < -0.001 && sale.totalAmount >= 0) {
      throw StateError('Negative payment tender is not allowed.');
    }
    final updated = await db.transaction((txn) async {
      final oldSaleRows = await txn.query('sales',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [saleId],
          limit: 1);
      final oldSale =
          oldSaleRows.isNotEmpty ? Sale.fromMap(oldSaleRows.first) : null;
      if (oldSale != null) {
        await _assertWithinTransactionEditWindow(txn, oldSale);
        await enforceFiscalLock(txn, oldSale.createdAt);
        if (oldSale.saleStatus == 'final') {
          final retRows = await txn.rawQuery(
            'SELECT COUNT(*) AS cnt FROM sale_returns WHERE sale_id = ?',
            [saleId],
          );
          final retCount = (retRows.first['cnt'] as num?)?.toInt() ?? 0;
          if (retCount > 0) {
            throw StateError(
              'Cannot edit sale invoice "${oldSale.invoiceNo}" because $retCount linked Sale Return(s) exist.',
            );
          }
          await enforceRegisterNotClosed(
            txn,
            oldSale.cashRegisterId,
            entityLabel: 'sale invoice "${oldSale.invoiceNo}"',
          );
        }
      }
      if (sale.saleStatus == 'final') {
        await enforceFiscalLock(txn, sale.createdAt);
      }
      final wasFinal = oldSale?.saleStatus == 'final';
      final isNowFinal = sale.saleStatus == 'final';
      final affectedProductIds = <int>{};

      String fallbackChequeNumber = chequeNumber;
      String fallbackBankName = bankName;
      String fallbackChequeDueDate = chequeDueDate;
      String fallbackChequeDocPath = chequeDocumentPath;
      final existingPtRows = await txn.query(
        'payment_transactions',
        where: "transaction_type IN ('sale', 'sale_return') AND parent_id = ?",
        whereArgs: [saleId],
        orderBy: 'id DESC',
      );
      for (final ptRow in existingPtRows) {
        if (fallbackChequeNumber.isEmpty) {
          fallbackChequeNumber =
              (ptRow['cheque_number'] as String? ?? '').trim();
        }
        if (fallbackBankName.isEmpty) {
          fallbackBankName = (ptRow['bank_name'] as String? ?? '').trim();
        }
        if (fallbackChequeDueDate.isEmpty) {
          fallbackChequeDueDate =
              (ptRow['cheque_due_date'] as String? ?? '').trim();
        }
        if (fallbackChequeDocPath.isEmpty) {
          fallbackChequeDocPath =
              (ptRow['document_path'] as String? ?? '').trim();
        }
      }

      // If it was already final, restore old item stock, location stock, FEFO batches, loyalty, register buckets, and customer balance first
      if (wasFinal && oldSale != null) {
        final oldItems = await txn
            .query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
        for (final row in oldItems) {
          final item = SaleItem.fromMap(row);
          if (item.productId != null) {
            final restoreQty = (item.quantity + item.bonusQuantity) *
                (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);
            final bundleComponents = await txn.query(
              'product_bundles',
              where: 'parent_product_id = ?',
              whereArgs: [item.productId!],
            );
            if (bundleComponents.isNotEmpty) {
              for (final comp in bundleComponents) {
                final subProdId = comp['sub_product_id'] as int;
                affectedProductIds.add(subProdId);
                final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
                final compRestore = restoreQty * compQty;
                await adjustLocationStock(
                  txn,
                  productId: subProdId,
                  locationId: oldSale.locationId,
                  delta: compRestore,
                );
                await adjustProductAndVariationStock(
                  txn,
                  productId: subProdId,
                  delta: compRestore,
                );
              }
            } else {
              affectedProductIds.add(item.productId!);
              await adjustLocationStock(
                txn,
                productId: item.productId!,
                locationId: oldSale.locationId,
                delta: restoreQty,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: item.productId!,
                variationId: item.variationId,
                delta: restoreQty,
              );
            }
          }
        }
        // Restore serial rows (quantity = 1.0) linked to this sale
        await txn.rawUpdate(
          'UPDATE product_serials_batches '
          'SET status = \'in_stock\', sale_id = NULL, quantity = 1.0 '
          'WHERE sale_id = ? AND (COALESCE(serial_number_1, \'\') != \'\' OR COALESCE(serial_number_2, \'\') != \'\')',
          [saleId],
        );
        // Restore batch quantities per old sale item (including bonusQuantity)
        await _restoreSaleBatchesInTxn(
          txn,
          saleId: saleId,
          oldItems: oldItems,
          locationId: oldSale.locationId,
        );
        if (oldSale.customerId != null) {
          if (oldSale.dueAmount > 0) {
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance - ? WHERE id = ?',
              [oldSale.dueAmount, oldSale.customerId],
            );
          }
          final oldRefMethod = oldSale.paymentMethod.trim().toLowerCase();
          if (oldSale.totalAmount < -0.005 &&
              (oldRefMethod == 'credit_note' ||
                  oldRefMethod == 'credit' ||
                  oldRefMethod == 'balance_adjustment')) {
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance + ? WHERE id = ?',
              [Money.round2(oldSale.totalAmount.abs()), oldSale.customerId],
            );
          }
          final prevLoyaltyDelta =
              await _readPreviousLoyaltyDelta(txn, saleId, oldSale.note);
          if (prevLoyaltyDelta != 0) {
            await txn.rawUpdate(
              'UPDATE contacts SET loyalty_points = MAX(0, loyalty_points - ?) WHERE id = ?',
              [prevLoyaltyDelta.toDouble(), oldSale.customerId],
            );
          }
        }
        await _revertRegisterTendersForSale(txn, oldSale);
        await txn.delete(
          'payment_transactions',
          where:
              "transaction_type IN ('sale', 'sale_return') AND parent_id = ?",
          whereArgs: [saleId],
        );
      }

      int? activeRegisterId = sale.cashRegisterId ?? oldSale?.cashRegisterId;
      if (activeRegisterId == null && isNowFinal) {
        final regRows = await txn.query(
          'cash_registers',
          columns: ['id'],
          where: "status = 'open'",
          orderBy: 'id DESC',
          limit: 1,
        );
        if (regRows.isNotEmpty) {
          activeRegisterId = regRows.first['id'] as int?;
        }
      }

      if (isNowFinal && !(await _isOversellingAllowed(txn))) {
        await _enforceAggregatedStock(
          txn,
          lines: [
            for (final item in items)
              if (item.product.id != null && item.quantity > 0)
                (
                  productId: item.product.id!,
                  variationId: item.variationId,
                  baseQty: (item.quantity + item.bonusQuantity) *
                      (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0),
                ),
          ],
          locationId: sale.locationId,
        );
      }

      final exclusiveTaxAmt = _exclusiveOrderTaxForSale(sale, items);
      final computedCartNet = double.parse(
        (sale.subtotal - sale.discount + exclusiveTaxAmt + sale.shipping)
            .toStringAsFixed(2),
      );
      final resolvedRefund = Money.gt(netExchangeRefund, 0.0)
          ? Money.round2(netExchangeRefund)
          : (Money.lt(sale.totalAmount, 0.0)
              ? Money.round2(sale.totalAmount.abs())
              : (computedCartNet < -0.005
                  ? Money.round2(computedCartNet.abs())
                  : 0.0));
      final effectiveTotal =
          resolvedRefund > 0 ? 0.0 : Money.clampNonNegative(sale.totalAmount);
      final effectivePaid = resolvedRefund > 0
          ? 0.0
          : Money.round2(sale.paidAmount.clamp(0.0, effectiveTotal));
      final effectivePayStatus = resolvedRefund > 0
          ? 'paid'
          : (Money.gte(effectivePaid, effectiveTotal)
              ? 'paid'
              : (Money.gt(effectivePaid, 0.0) ? 'partial' : 'due'));
      final normalizedSplits = resolvedRefund > 0
          ? const <Map<String, dynamic>>[]
          : _normalizeSplitTenders(splitTenders, effectivePaid);
      final safePointsEarned =
          (pointsEarned < 0 || resolvedRefund > 0) ? 0 : pointsEarned;
      final safePointsRedeemed = pointsRedeemed < 0 ? 0 : pointsRedeemed;

      // Update the sales record
      final updateMap = sale.toMap();
      updateMap.remove('id');
      updateMap['total_amount'] = effectiveTotal;
      updateMap['paid_amount'] = effectivePaid;
      updateMap['due_amount'] = double.parse(
        (effectiveTotal - effectivePaid)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2),
      );
      updateMap['payment_status'] = effectivePayStatus;
      if (oldSale != null) {
        updateMap['converted_from_quotation_id'] ??=
            oldSale.convertedFromQuotationId;
        updateMap['converted_from_order_id'] ??= oldSale.convertedFromOrderId;
        updateMap['converted_to_sale_id'] ??= oldSale.convertedToSaleId;
        if ((updateMap['representative_name'] as String? ?? '')
                .trim()
                .isEmpty &&
            oldSale.representativeName.trim().isNotEmpty) {
          updateMap['representative_name'] = oldSale.representativeName;
        }
        if (updateMap['commission_agent_id'] == null &&
            oldSale.commissionAgentId != null) {
          updateMap['commission_agent_id'] = oldSale.commissionAgentId;
          updateMap['commission_agent_name'] = oldSale.commissionAgentName;
          updateMap['commission_percent'] = oldSale.commissionPercent;
          updateMap['commission_amount'] = oldSale.commissionAmount;
        }
      }
      if (activeRegisterId != null) {
        updateMap['cash_register_id'] = activeRegisterId;
      }
      await txn
          .update('sales', updateMap, where: 'id = ?', whereArgs: [saleId]);

      // Capture historical unit_cost_at_sale before deleting old sale_items
      final prevCostRows = await txn.query(
        'sale_items',
        columns: ['product_id', 'variation_id', 'unit_cost_at_sale'],
        where: 'sale_id = ?',
        whereArgs: [saleId],
      );
      final prevCosts = <String, double>{};
      for (final r in prevCostRows) {
        final pid = r['product_id'] as int?;
        final vid = r['variation_id'] as int? ?? 0;
        final c = (r['unit_cost_at_sale'] as num?)?.toDouble() ?? 0.0;
        if (pid != null && c > 0) {
          prevCosts['$pid:$vid'] = c;
        }
      }

      // Delete old sale_items
      await txn.delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);

      // Insert new sale items and decrement stock if now final
      final savedItems = <SaleItem>[];
      final updPosSub = items
          .where((i) => i.quantity > 0 && i.subtotal > 0)
          .fold<double>(0.0, (s, i) => s + i.subtotal);
      for (final item in items) {
        final costKey = '${item.product.id ?? 0}:${item.variationId ?? 0}';
        final preservedCost = prevCosts[costKey] ?? 0.0;
        final resolvedCost = preservedCost > 0
            ? preservedCost
            : await _resolveUnitCostAtSale(
                txn,
                productId: item.product.id,
                variationId: item.variationId,
                fallbackCost: item.unitCostAtSale > 0
                    ? item.unitCostAtSale
                    : item.product.purchasePrice,
              );
        item.unitCostAtSale = resolvedCost;
        if (item.netTaxAmount <= 0 &&
            sale.taxAmount > 0 &&
            item.quantity > 0 &&
            updPosSub > 0) {
          item.netTaxAmount = double.parse(
            (sale.taxAmount * (item.subtotal / updPosSub) + item.taxAmount)
                .toStringAsFixed(2),
          );
        }
        final insertedItemId =
            await txn.insert('sale_items', item.toMap(saleId));
        savedItems.add(SaleItem(
          id: insertedItemId,
          saleId: saleId,
          productId: item.product.id,
          variationId: item.variationId,
          variationName: item.variationName,
          productName: item.product.name,
          sku: item.product.sku,
          unitPrice: item.unitPrice,
          quantity: item.quantity,
          bonusQuantity: item.bonusQuantity,
          discount: item.calculatedDiscount,
          discountType: item.discountType,
          discountValue: item.discountValue,
          packDiscount: item.packDiscount,
          taxAmount: item.taxAmount,
          taxName: item.taxName,
          unitCostAtSale: item.unitCostAtSale,
          netTaxAmount: item.netTaxAmount,
          taxInclusive: item.taxInclusive,
          unitName: item.selectedUnitName,
          unitMultiplier: item.unitMultiplier,
          subtotal: item.subtotal,
        ));

        if (isNowFinal && item.product.id != null) {
          final baseDeduction = (item.quantity + item.bonusQuantity) *
              (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);
          final isCombo = item.product.type == 'combo' ||
              item.product.type == 'bundle' ||
              item.product.type == 'composite';
          final bundleComponents = isCombo
              ? await txn.query(
                  'product_bundles',
                  where: 'parent_product_id = ?',
                  whereArgs: [item.product.id!],
                )
              : <Map<String, dynamic>>[];

          if (bundleComponents.isNotEmpty) {
            for (final comp in bundleComponents) {
              final subProdId = comp['sub_product_id'] as int;
              affectedProductIds.add(subProdId);
              final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
              final compDeduction = baseDeduction * compQty;
              await adjustLocationStock(
                txn,
                productId: subProdId,
                locationId: sale.locationId,
                delta: -compDeduction,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: subProdId,
                delta: -compDeduction,
              );
              if (compDeduction > 0) {
                await _deductStockBatchesInOrder(
                  txn,
                  productId: subProdId,
                  baseUnits: compDeduction,
                  saleId: saleId,
                  locationId: sale.locationId,
                );
              }
            }
          } else {
            affectedProductIds.add(item.product.id!);
            await adjustLocationStock(
              txn,
              productId: item.product.id!,
              locationId: sale.locationId,
              delta: -baseDeduction,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: item.product.id!,
              variationId: item.variationId,
              delta: -baseDeduction,
            );
          }

          if (bundleComponents.isEmpty && baseDeduction > 0) {
            final batchUnitCost = await _deductStockBatchesInOrder(
              txn,
              productId: item.product.id!,
              baseUnits: baseDeduction,
              saleId: saleId,
              batchNumber: item.batchNumber,
              locationId: sale.locationId,
            );
            if (batchUnitCost != null && batchUnitCost > 0) {
              item.unitCostAtSale = batchUnitCost;
              await txn.update(
                'sale_items',
                {'unit_cost_at_sale': batchUnitCost},
                where: 'id = ?',
                whereArgs: [insertedItemId],
              );
            }
          } else if (bundleComponents.isEmpty && baseDeduction < 0) {
            final restoreUnits = -baseDeduction;
            final safeLoc = sale.locationId > 0 ? sale.locationId : 1;
            final targetBatch = (item.batchNumber ?? '').trim();
            final batchRow = await txn.rawQuery(
              "SELECT id FROM product_serials_batches "
              "WHERE product_id = ? AND location_id = ? "
              "AND COALESCE(serial_number_1, '') = '' AND COALESCE(serial_number_2, '') = '' "
              "ORDER BY "
              "CASE WHEN ? != '' AND LOWER(TRIM(COALESCE(batch_number, ''))) = LOWER(TRIM(?)) THEN 0 ELSE 1 END, "
              "id DESC LIMIT 1",
              [item.product.id!, safeLoc, targetBatch, targetBatch],
            );
            if (batchRow.isNotEmpty) {
              await txn.rawUpdate(
                "UPDATE product_serials_batches "
                "SET status = 'in_stock', sale_id = NULL, quantity = COALESCE(quantity, 0) + ? "
                "WHERE id = ?",
                [restoreUnits, batchRow.first['id']],
              );
            }
          }
        }
      }

      final nowStr = DateTime.now().toIso8601String();
      final effectiveDue = double.parse(
        (effectiveTotal - effectivePaid)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2),
      );

      // Update customer balance & loyalty if now final
      if (isNowFinal) {
        if (resolvedRefund > 0) {
          final refMethod = (exchangeRefundMethod.isNotEmpty
                  ? exchangeRefundMethod
                  : sale.paymentMethod)
              .toLowerCase();
          await _recordNegativeExchangeRefund(
            txn,
            saleId: saleId,
            sale: sale,
            refundAmount: resolvedRefund,
            refundMethod: refMethod,
            refNo: sale.invoiceNo,
            cashRegisterId: activeRegisterId,
            nowStr: nowStr,
          );
        } else if (sale.customerId != null && effectiveDue > 0) {
          await txn.rawUpdate(
            'UPDATE contacts SET balance = balance + ? WHERE id = ?',
            [effectiveDue, sale.customerId],
          );
        }

        if (sale.customerId != null) {
          final netPointsDelta = safePointsEarned - safePointsRedeemed;
          if (netPointsDelta != 0) {
            await txn.rawUpdate(
              'UPDATE contacts SET loyalty_points = MAX(0, loyalty_points + ?) WHERE id = ?',
              [netPointsDelta.toDouble(), sale.customerId],
            );
          }
        }
      }

      // Update cash register, payment accounts & payment_transactions whenever updated sale is final
      if (isNowFinal && resolvedRefund <= 0) {
        await _recordFinalSaleTenders(
          txn,
          saleId: saleId,
          sale: sale,
          refNo: sale.invoiceNo,
          effectivePaid: effectivePaid,
          normalizedSplits: normalizedSplits,
          cashRegisterId: activeRegisterId,
          chequeNumber: fallbackChequeNumber,
          bankName: fallbackBankName,
          chequeDueDate: fallbackChequeDueDate,
          chequeDocumentPath: fallbackChequeDocPath,
          nowStr: nowStr,
        );
      }

      await queueSyncItemInTxn(
        txn,
        entityType: 'sale',
        entityId: saleId.toString(),
        action: 'update',
        payload: {
          'sale': {...updateMap, 'id': saleId},
          'items': items.map((i) => i.toMap(saleId)).toList(),
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'updated',
        entityType: sale.saleStatus == 'quotation' ? 'quotation' : 'sale',
        entityId: saleId,
        oldValues: oldSale == null
            ? null
            : {
                'invoice_no': oldSale.invoiceNo,
                'total_amount': oldSale.totalAmount,
                'sale_status': oldSale.saleStatus,
              },
        newValues: {
          'invoice_no': sale.invoiceNo,
          'total_amount': effectiveTotal,
          'sale_status': sale.saleStatus,
          'points_earned': safePointsEarned,
          'points_redeemed': safePointsRedeemed,
        },
        txn: txn,
      );

      return Sale.fromMap({...updateMap, 'id': saleId}, items: savedItems);
    });
    notifySyncAndRealtime(
      stockChanged: true,
      source: 'sale_update',
      extra: {'saleId': saleId},
    );
    return updated;
  }

  Future<void> deleteSale(int saleId, {String? reason}) async {
    requirePermission('sale.delete');
    bool wasFinalDeleted = false;
    await db.transaction((txn) async {
      final saleRows = await txn.query('sales',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [saleId],
          limit: 1);
      if (saleRows.isEmpty) return;
      final sale = Sale.fromMap(saleRows.first);
      await _assertWithinTransactionEditWindow(txn, sale);
      await enforceFiscalLock(txn, sale.createdAt);
      if (sale.saleStatus == 'final') {
        final retRows = await txn.rawQuery(
          'SELECT COUNT(*) AS cnt FROM sale_returns WHERE sale_id = ?',
          [saleId],
        );
        final retCount = (retRows.first['cnt'] as num?)?.toInt() ?? 0;
        if (retCount > 0) {
          throw StateError(
            'Cannot delete sale invoice "${sale.invoiceNo}" because $retCount linked Sale Return(s) exist. '
            'Voiding a returned invoice would double-restore stock and corrupt customer/cash ledgers.',
          );
        }
        await enforceRegisterNotClosed(
          txn,
          sale.cashRegisterId,
          entityLabel: 'sale invoice "${sale.invoiceNo}"',
        );
      }
      final affectedProductIds = <int>{};

      // If sale was final, revert stock, FEFO batches, cash register tenders & customer balance
      if (sale.saleStatus == 'final') {
        wasFinalDeleted = true;
        final itemRows = await txn
            .query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
        for (final row in itemRows) {
          final item = SaleItem.fromMap(row);
          if (item.productId != null) {
            final qtyToRestore = (item.quantity + item.bonusQuantity) *
                (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);
            final bundleComponents = await txn.query(
              'product_bundles',
              where: 'parent_product_id = ?',
              whereArgs: [item.productId!],
            );
            if (bundleComponents.isNotEmpty) {
              for (final comp in bundleComponents) {
                final subProdId = comp['sub_product_id'] as int;
                affectedProductIds.add(subProdId);
                final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
                final compRestore = qtyToRestore * compQty;
                await adjustLocationStock(
                  txn,
                  productId: subProdId,
                  locationId: sale.locationId,
                  delta: compRestore,
                );
                await adjustProductAndVariationStock(
                  txn,
                  productId: subProdId,
                  delta: compRestore,
                );
              }
            } else {
              affectedProductIds.add(item.productId!);
              await adjustLocationStock(
                txn,
                productId: item.productId!,
                locationId: sale.locationId,
                delta: qtyToRestore,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: item.productId!,
                variationId: item.variationId,
                delta: qtyToRestore,
              );
            }
          }
        }

        // Restore serial rows (quantity = 1.0) linked to this sale
        await txn.rawUpdate(
          'UPDATE product_serials_batches '
          'SET status = \'in_stock\', sale_id = NULL, quantity = 1.0 '
          'WHERE sale_id = ? AND (COALESCE(serial_number_1, \'\') != \'\' OR COALESCE(serial_number_2, \'\') != \'\')',
          [saleId],
        );
        // Restore batch quantities per deleted sale item (including bonusQuantity)
        await _restoreSaleBatchesInTxn(
          txn,
          saleId: saleId,
          oldItems: itemRows,
          locationId: sale.locationId,
        );

        // Revert customer balance & loyalty points if applicable
        if (sale.customerId != null) {
          if (sale.dueAmount > 0) {
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance - ? WHERE id = ?',
              [sale.dueAmount, sale.customerId],
            );
          }
          final delRefMethod = sale.paymentMethod.trim().toLowerCase();
          if (sale.totalAmount < -0.005 &&
              (delRefMethod == 'credit_note' ||
                  delRefMethod == 'credit' ||
                  delRefMethod == 'balance_adjustment')) {
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance + ? WHERE id = ?',
              [Money.round2(sale.totalAmount.abs()), sale.customerId],
            );
          }
          final prevLoyaltyDelta =
              await _readPreviousLoyaltyDelta(txn, saleId, sale.note);
          if (prevLoyaltyDelta != 0) {
            await txn.rawUpdate(
              'UPDATE contacts SET loyalty_points = MAX(0, loyalty_points - ?) WHERE id = ?',
              [prevLoyaltyDelta.toDouble(), sale.customerId],
            );
          }
        }

        // Revert cash register across all payment methods (cash, card, other, split)
        await _revertRegisterTendersForSale(txn, sale);
        await txn.delete(
          'payment_transactions',
          where:
              "transaction_type IN ('sale', 'sale_return') AND parent_id = ?",
          whereArgs: [saleId],
        );
      }

      // Clear source Quotation / Sales Order conversion links if this sale was converted from one
      if (sale.convertedFromQuotationId != null &&
          sale.convertedFromQuotationId! > 0) {
        await txn.update(
          'sales',
          {'converted_to_sale_id': null},
          where: 'id = ? AND converted_to_sale_id = ?',
          whereArgs: [sale.convertedFromQuotationId, saleId],
        );
      }
      if (sale.convertedFromOrderId != null && sale.convertedFromOrderId! > 0) {
        final delItems = await txn.query(
          'sale_items',
          columns: ['product_id', 'variation_id', 'quantity'],
          where: 'sale_id = ?',
          whereArgs: [saleId],
        );
        for (final di in delItems) {
          final pId = (di['product_id'] as num?)?.toInt();
          final vId = (di['variation_id'] as num?)?.toInt();
          final q = (di['quantity'] as num?)?.toDouble() ?? 0.0;
          if (pId != null && q > 0) {
            if (vId != null) {
              await txn.rawUpdate(
                'UPDATE sale_items SET fulfilled_quantity = MAX(0.0, COALESCE(fulfilled_quantity, 0.0) - ?) WHERE sale_id = ? AND product_id = ? AND variation_id = ?',
                [q, sale.convertedFromOrderId, pId, vId],
              );
            } else {
              await txn.rawUpdate(
                'UPDATE sale_items SET fulfilled_quantity = MAX(0.0, COALESCE(fulfilled_quantity, 0.0) - ?) WHERE sale_id = ? AND product_id = ? AND variation_id IS NULL',
                [q, sale.convertedFromOrderId, pId],
              );
            }
          }
        }
        final remainingChildren = await txn.rawQuery(
          'SELECT COUNT(*) AS cnt FROM sales WHERE converted_from_order_id = ? AND deleted_at IS NULL AND id != ?',
          [sale.convertedFromOrderId, saleId],
        );
        final childCount =
            (remainingChildren.first['cnt'] as num?)?.toInt() ?? 0;
        await txn.update(
          'sales',
          {
            'order_status': childCount == 0 ? 'ordered' : 'partial',
            'converted_to_sale_id': null,
          },
          where: 'id = ?',
          whereArgs: [sale.convertedFromOrderId],
        );
      }

      // Soft-delete sale record (preserves sale_items & audit history while excluding from active queries)
      await softDeleteRow(txn, 'sales', saleId, reason: reason);
      await queueSyncItemInTxn(
        txn,
        entityType: 'sale',
        entityId: saleId.toString(),
        action: 'delete',
        payload: {'id': saleId, 'invoice_no': sale.invoiceNo},
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'deleted',
        entityType: sale.saleStatus == 'quotation' ? 'quotation' : 'sale',
        entityId: saleId,
        oldValues: {
          'invoice_no': sale.invoiceNo,
          'total_amount': sale.totalAmount,
          'customer_name': sale.customerName,
        },
        txn: txn,
      );
    });
    notifySyncAndRealtime(
      stockChanged: wasFinalDeleted,
      source: 'sale_delete',
      extra: {'saleId': saleId},
    );
  }

  /// Queries quotations filtered optionally by conversion state (`all`, `pending`, `converted`).
  @override
  Future<List<Sale>> getQuotations({
    String? search,
    String conversionFilter = 'all',
  }) async {
    final conditions = <String>["sale_status = 'quotation'"];
    final args = <dynamic>[];
    if (conversionFilter == 'pending') {
      conditions
          .add('(converted_to_sale_id IS NULL OR converted_to_sale_id = 0)');
    } else if (conversionFilter == 'converted') {
      conditions.add(
          '(converted_to_sale_id IS NOT NULL AND converted_to_sale_id > 0)');
    }
    if (search != null && search.trim().isNotEmpty) {
      final q = '%${search.trim()}%';
      conditions.add(
          '(invoice_no LIKE ? OR customer_name LIKE ? OR COALESCE(representative_name, \'\') LIKE ?)');
      args.addAll([q, q, q]);
    }
    final rows = await db.query(
      'sales',
      where: conditions.isNotEmpty
          ? 'deleted_at IS NULL AND ${conditions.join(' AND ')}'
          : 'deleted_at IS NULL',
      whereArgs: args,
      orderBy: 'id DESC',
    );
    return rows.map((r) => Sale.fromMap(r)).toList();
  }

  /// Atomically converts a saved quotation into a finalized sales invoice,
  /// updating stock, customer khata, cash register, and conversion traceability links.
  @override
  Future<Sale> convertQuotationToInvoice({
    required int quotationId,
    String paymentMethod = 'cash',
    double? paidAmount,
    String note = '',
  }) async {
    requirePermission('quotation.convert',
        anyOf: const ['sale.create', 'pos.access', 'quotation.manage']);
    final createdInvoice = await db.transaction((txn) async {
      await enforceFiscalLock(txn, DateTime.now().toIso8601String());
      final quoteRows = await txn.query('sales',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [quotationId],
          limit: 1);
      if (quoteRows.isEmpty) {
        throw StateError('Quotation #$quotationId not found.');
      }
      final quotation = Sale.fromMap(quoteRows.first);
      if (quotation.saleStatus != 'quotation') {
        throw StateError('Record #${quotation.invoiceNo} is not a quotation.');
      }
      if (quotation.isConvertedQuotation) {
        throw StateError(
            'Quotation #${quotation.invoiceNo} has already been converted.');
      }

      final itemRows = await txn
          .query('sale_items', where: 'sale_id = ?', whereArgs: [quotationId]);
      final items = itemRows.map((r) => SaleItem.fromMap(r)).toList();

      if (!(await _isOversellingAllowed(txn))) {
        await _enforceAggregatedStock(
          txn,
          lines: [
            for (final item in items)
              if (item.productId != null && item.quantity > 0)
                (
                  productId: item.productId!,
                  variationId: item.variationId,
                  baseQty: (item.quantity + item.bonusQuantity) *
                      (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0),
                ),
          ],
          locationId: quotation.locationId,
        );
      }

      int? activeRegisterId;
      final regRows = await txn.query(
        'cash_registers',
        columns: ['id'],
        where: "status = 'open'",
        orderBy: 'id DESC',
        limit: 1,
      );
      if (regRows.isNotEmpty) {
        activeRegisterId = regRows.first['id'] as int?;
      }

      final invoiceNo = await _generateUniqueInvoiceNo(txn);
      final nowStr = DateTime.now().toIso8601String();
      final resolvedPaid = double.parse(
        (paidAmount ?? quotation.totalAmount)
            .clamp(0.0, quotation.totalAmount)
            .toStringAsFixed(2),
      );
      final payStatus =
          (resolvedPaid * 100).round() >= (quotation.totalAmount * 100).round()
              ? 'paid'
              : (resolvedPaid > 0 ? 'partial' : 'due');

      final invoiceSale = Sale(
        invoiceNo: invoiceNo,
        customerId: quotation.customerId,
        customerName: quotation.customerName,
        locationId: quotation.locationId,
        cashRegisterId: activeRegisterId,
        subtotal: quotation.subtotal,
        discount: quotation.discount,
        taxAmount: quotation.taxAmount,
        taxRate: quotation.taxRate,
        shipping: quotation.shipping,
        totalAmount: quotation.totalAmount,
        paidAmount: resolvedPaid,
        paymentMethod: paymentMethod,
        paymentStatus: payStatus,
        saleStatus: 'final',
        note: note.isNotEmpty
            ? note
            : 'Converted from Quotation #${quotation.invoiceNo}',
        createdAt: nowStr,
        userName: AuthService.currentUser?.name ?? quotation.userName,
        convertedFromQuotationId: quotationId,
        representativeName: quotation.representativeName,
        taxGroupId: quotation.taxGroupId,
        taxBreakdownJson: quotation.taxBreakdownJson,
      );

      final saleMap = invoiceSale.toMap();
      if (activeRegisterId != null) {
        saleMap['cash_register_id'] = activeRegisterId;
      }
      final saleId = await txn.insert('sales', saleMap);
      final savedItems = <SaleItem>[];
      final affectedProductIds = <int>{};

      for (final item in items) {
        final newItem = SaleItem(
          saleId: saleId,
          productId: item.productId,
          variationId: item.variationId,
          variationName: item.variationName,
          productName: item.productName,
          sku: item.sku,
          unitPrice: item.unitPrice,
          quantity: item.quantity,
          discount: item.discount,
          subtotal: item.subtotal,
          batchNumber: item.batchNumber,
          expiryDate: item.expiryDate,
          bonusQuantity: item.bonusQuantity,
          packDiscount: item.packDiscount,
          unitName: item.unitName,
          unitMultiplier: item.unitMultiplier,
          discountType: item.discountType,
          discountValue: item.discountValue,
          taxAmount: item.taxAmount,
          taxName: item.taxName,
          unitCostAtSale: await _resolveUnitCostAtSale(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            fallbackCost: item.unitCostAtSale,
          ),
          netTaxAmount: item.netTaxAmount,
          taxInclusive: item.taxInclusive,
        );
        final newItemId = await txn.insert('sale_items', newItem.toMap());
        savedItems.add(SaleItem.fromMap({...newItem.toMap(), 'id': newItemId}));

        if (item.productId != null) {
          final deductQty = (item.quantity + item.bonusQuantity) *
              (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);
          final bundleComponents = await txn.query(
            'product_bundles',
            where: 'parent_product_id = ?',
            whereArgs: [item.productId!],
          );
          if (bundleComponents.isNotEmpty) {
            for (final comp in bundleComponents) {
              final subProdId = comp['sub_product_id'] as int;
              affectedProductIds.add(subProdId);
              final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
              final compDeduct = deductQty * compQty;
              await adjustLocationStock(
                txn,
                productId: subProdId,
                locationId: quotation.locationId,
                delta: -compDeduct,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: subProdId,
                delta: -compDeduct,
              );
              if (compDeduct > 0) {
                await _deductStockBatchesInOrder(
                  txn,
                  productId: subProdId,
                  baseUnits: compDeduct,
                  saleId: saleId,
                  locationId: quotation.locationId,
                );
              }
            }
          } else {
            affectedProductIds.add(item.productId!);
            await adjustLocationStock(
              txn,
              productId: item.productId!,
              locationId: quotation.locationId,
              delta: -deductQty,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId!,
              variationId: item.variationId,
              delta: -deductQty,
            );
          }

          if (bundleComponents.isEmpty && deductQty > 0) {
            await _deductStockBatchesInOrder(
              txn,
              productId: item.productId!,
              baseUnits: deductQty,
              saleId: saleId,
              batchNumber: item.batchNumber,
              locationId: quotation.locationId,
            );
          }
        }
      }

      final dueAmt = double.parse(
        (invoiceSale.totalAmount - resolvedPaid)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2),
      );
      if (quotation.customerId != null && dueAmt > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance + ? WHERE id = ?',
          [dueAmt, quotation.customerId],
        );
      }

      if (resolvedPaid > 0) {
        await _recordFinalSaleTenders(
          txn,
          saleId: saleId,
          sale: invoiceSale,
          refNo: invoiceNo,
          effectivePaid: resolvedPaid,
          cashRegisterId: activeRegisterId,
          nowStr: nowStr,
          noteOverride:
              'Payment from converted quotation ${quotation.invoiceNo}',
        );
      }

      await txn.update(
        'sales',
        {'converted_to_sale_id': saleId},
        where: 'id = ?',
        whereArgs: [quotationId],
      );

      await queueSyncItemInTxn(
        txn,
        entityType: 'sale',
        entityId: saleId.toString(),
        action: 'create',
        payload: {
          'sale': {...saleMap, 'id': saleId},
          'items': savedItems.map((i) => i.toMap()).toList(),
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'created',
        entityType: 'sale',
        entityId: saleId,
        newValues: {
          'invoice_no': invoiceNo,
          'converted_from_quotation_id': quotationId,
          'quotation_no': quotation.invoiceNo,
          'total_amount': invoiceSale.totalAmount,
        },
        txn: txn,
      );

      return Sale(
        id: saleId,
        invoiceNo: invoiceSale.invoiceNo,
        customerId: invoiceSale.customerId,
        customerName: invoiceSale.customerName,
        locationId: invoiceSale.locationId,
        cashRegisterId: activeRegisterId,
        subtotal: invoiceSale.subtotal,
        discount: invoiceSale.discount,
        taxAmount: invoiceSale.taxAmount,
        taxRate: invoiceSale.taxRate,
        shipping: invoiceSale.shipping,
        totalAmount: invoiceSale.totalAmount,
        paidAmount: invoiceSale.paidAmount,
        paymentMethod: invoiceSale.paymentMethod,
        paymentStatus: invoiceSale.paymentStatus,
        saleStatus: invoiceSale.saleStatus,
        note: invoiceSale.note,
        createdAt: invoiceSale.createdAt,
        userName: invoiceSale.userName,
        convertedFromQuotationId: quotationId,
        representativeName: invoiceSale.representativeName,
        taxGroupId: invoiceSale.taxGroupId,
        taxBreakdownJson: invoiceSale.taxBreakdownJson,
        items: savedItems,
      );
    });

    notifySyncAndRealtime(
      stockChanged: true,
      source: 'quotation_convert',
      extra: {'saleId': createdInvoice.id},
    );
    return createdInvoice;
  }

  @override
  Future<List<Sale>> getSales(
      {String? status, String? search, int? limit, int? offset}) async {
    String where = 'deleted_at IS NULL';
    List<dynamic> whereArgs = [];

    if (status != null && status != 'all') {
      where = '$where AND sale_status = ?';
      whereArgs.add(status);
    }

    if (search != null && search.isNotEmpty) {
      where =
          '$where AND (invoice_no LIKE ? OR customer_name LIKE ? OR COALESCE(representative_name, \'\') LIKE ?)';
      whereArgs.addAll(['%$search%', '%$search%', '%$search%']);
    }

    final rows = await db.query(
      'sales',
      where: where,
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
      orderBy: 'id DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map((e) => Sale.fromMap(e)).toList();
  }

  @override
  Future<List<Sale>> getRecentSales({int limit = 10}) async {
    return getSales(limit: limit);
  }

  @override
  Future<PagedResult<Sale>> getSalesPaged({
    String? status,
    String? search,
    String conversionFilter = 'all',
    int? locationId,
    int? customerId,
    String? paymentStatus,
    int page = 1,
    int pageSize = 25,
    int? cursorId,
    bool includeTotalCount = true,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize < 1 ? 25 : pageSize;
    final baseConditions = <String>['deleted_at IS NULL'];
    final baseArgs = <dynamic>[];

    if (status != null && status.isNotEmpty) {
      baseConditions.add('sale_status = ?');
      baseArgs.add(status);
    }
    if (locationId != null) {
      baseConditions.add('COALESCE(location_id, 1) = ?');
      baseArgs.add(locationId);
    }
    if (customerId != null) {
      baseConditions.add('customer_id = ?');
      baseArgs.add(customerId);
    }
    if (paymentStatus != null &&
        paymentStatus.isNotEmpty &&
        paymentStatus != 'All') {
      baseConditions.add('LOWER(payment_status) = ?');
      baseArgs.add(paymentStatus.toLowerCase());
    }
    if (conversionFilter == 'pending') {
      baseConditions
          .add('(converted_to_sale_id IS NULL OR converted_to_sale_id = 0)');
    } else if (conversionFilter == 'converted') {
      baseConditions.add(
          '(converted_to_sale_id IS NOT NULL AND converted_to_sale_id > 0)');
    }
    final cleanSearch = search?.trim() ?? '';
    if (cleanSearch.isNotEmpty) {
      final q = '%$cleanSearch%';
      baseConditions.add(
          '(invoice_no LIKE ? OR customer_name LIKE ? OR COALESCE(representative_name, \'\') LIKE ?)');
      baseArgs.addAll([q, q, q]);
    }

    final queryConditions = List<String>.from(baseConditions);
    final queryArgs = List<dynamic>.from(baseArgs);
    if (cursorId != null) {
      queryConditions.add('id < ?');
      queryArgs.add(cursorId);
    }

    final rows = await db.query(
      'sales',
      where: queryConditions.isNotEmpty ? queryConditions.join(' AND ') : null,
      whereArgs: queryArgs.isNotEmpty ? queryArgs : null,
      orderBy: 'id DESC',
      limit: safePageSize + 1,
      offset: cursorId != null ? null : (safePage - 1) * safePageSize,
    );

    final hasMore = rows.length > safePageSize;
    final items = rows.take(safePageSize).map(Sale.fromMap).toList();

    int totalCount = 0;
    if (includeTotalCount) {
      final baseWhere = baseConditions.isNotEmpty
          ? 'WHERE ${baseConditions.join(' AND ')}'
          : '';
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS total FROM sales $baseWhere',
        baseArgs,
      );
      totalCount = (countRows.first['total'] as int?) ?? 0;
    }

    return PagedResult<Sale>(
      items: items,
      totalCount: totalCount,
      currentPage: safePage,
      pageSize: safePageSize,
      nextCursorId: items.isNotEmpty ? items.last.id : cursorId,
      hasMore: hasMore,
    );
  }

  /// Counts final, draft, quotation, and sales_order rows in one pass.
  Future<Map<String, int>> getSalesTabCounts() async {
    final rows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN sale_status = 'final' THEN 1 ELSE 0 END), 0) AS final_count,
        COALESCE(SUM(CASE WHEN sale_status = 'draft' THEN 1 ELSE 0 END), 0) AS draft_count,
        COALESCE(SUM(CASE WHEN sale_status = 'quotation' THEN 1 ELSE 0 END), 0) AS quotation_count,
        COALESCE(SUM(CASE WHEN sale_status = 'sales_order' THEN 1 ELSE 0 END), 0) AS sales_order_count
      FROM sales
      WHERE deleted_at IS NULL
    ''');
    final r = rows.first;
    return {
      'final': (r['final_count'] as num?)?.toInt() ?? 0,
      'draft': (r['draft_count'] as num?)?.toInt() ?? 0,
      'quotation': (r['quotation_count'] as num?)?.toInt() ?? 0,
      'sales_order': (r['sales_order_count'] as num?)?.toInt() ?? 0,
    };
  }

  // ==================== STEP 6.1: SALES ORDERS WORKFLOW ====================

  Future<String> generateNextSalesOrderNo() async {
    final rows = await db.rawQuery('SELECT MAX(id) as max_id FROM sales');
    final maxId = (rows.first['max_id'] as int?) ?? 1000;
    return 'SO-${maxId + 1}';
  }

  Future<Map<String, dynamic>> getPendingSalesOrdersSummary(
      {int limit = 5}) async {
    final rows = await db.query(
      'sales',
      where:
          "deleted_at IS NULL AND sale_status = 'sales_order' AND COALESCE(NULLIF(order_status, ''), 'ordered') != 'completed'",
      orderBy: 'id DESC',
    );
    final orders = rows.map((e) => Sale.fromMap(e)).toList();
    final totalAmt = orders.fold<double>(0.0, (s, o) => s + o.totalAmount);
    return {
      'count': orders.length,
      'totalAmount': totalAmt,
      'orders': orders.take(limit).toList(),
    };
  }

  /// Converts a Sales Order (partial or full line quantities) into a final Sale invoice,
  /// deducts stock cleanly, records payment/cheque ledger, and transitions order_status
  /// across `ordered` -> `partial` -> `completed`.
  Future<Sale> convertSalesOrderToInvoice({
    required int orderId,
    Map<int, double>? fulfillQuantitiesByItemId,
    String paymentMethod = 'cash',
    double? paidAmount,
    String note = '',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
  }) async {
    requirePermission('sale.create',
        anyOf: const ['pos.access', 'sales_order.manage']);
    final createdInvoice = await db.transaction((txn) async {
      await enforceFiscalLock(txn, DateTime.now().toIso8601String());
      final orderRows = await txn.query(
        'sales',
        where: "id = ? AND deleted_at IS NULL AND sale_status = 'sales_order'",
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) {
        throw Exception('Sales Order #$orderId not found.');
      }
      final order = Sale.fromMap(orderRows.first);
      if (order.orderStatus == 'completed') {
        throw Exception('Sales Order ${order.invoiceNo} is already completed.');
      }

      final itemRows = await txn.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [orderId],
        orderBy: 'id ASC',
      );
      final orderItems = itemRows.map((e) => SaleItem.fromMap(e)).toList();
      if (orderItems.isEmpty) {
        throw Exception('Sales Order ${order.invoiceNo} has no line items.');
      }

      final itemsToInvoice = <Map<String, dynamic>>[];
      double invoiceSubtotal = 0.0;
      double invoiceTax = 0.0;

      for (final item in orderItems) {
        final itemId = item.id!;
        final remaining = item.remainingQuantity;
        if (remaining <= 0) continue;

        final requested = fulfillQuantitiesByItemId != null
            ? (fulfillQuantitiesByItemId[itemId] ?? 0.0)
            : remaining;
        final fulfillQty = requested.clamp(0.0, remaining).toDouble();
        if (fulfillQty <= 0) continue;

        final ratio = item.quantity > 0 ? (fulfillQty / item.quantity) : 0.0;
        final lineSub =
            double.parse((item.unitPrice * fulfillQty).toStringAsFixed(2));
        final lineDisc =
            double.parse((item.discount * ratio).toStringAsFixed(2));
        final netLineSub = double.parse((lineSub - lineDisc)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2));
        final lineTax =
            double.parse((item.taxAmount * ratio).toStringAsFixed(2));
        final proratedBonus =
            double.parse((item.bonusQuantity * ratio).toStringAsFixed(4));

        invoiceSubtotal =
            double.parse((invoiceSubtotal + netLineSub).toStringAsFixed(2));
        invoiceTax = double.parse((invoiceTax + lineTax).toStringAsFixed(2));

        itemsToInvoice.add({
          'sourceItem': item,
          'fulfillQty': fulfillQty,
          'proratedBonus': proratedBonus,
          'lineSubtotal': netLineSub,
          'lineDisc': lineDisc,
          'lineTax': lineTax,
        });
      }

      if (itemsToInvoice.isEmpty) {
        throw Exception('No remaining item quantity selected to convert.');
      }

      if (!(await _isOversellingAllowed(txn))) {
        await _enforceAggregatedStock(
          txn,
          lines: [
            for (final entry in itemsToInvoice)
              if ((entry['sourceItem'] as SaleItem).productId != null &&
                  (entry['fulfillQty'] as double) > 0)
                (
                  productId: (entry['sourceItem'] as SaleItem).productId!,
                  variationId: (entry['sourceItem'] as SaleItem).variationId,
                  baseQty: ((entry['fulfillQty'] as double) +
                          (entry['proratedBonus'] as double)) *
                      ((entry['sourceItem'] as SaleItem).unitMultiplier > 0
                          ? (entry['sourceItem'] as SaleItem).unitMultiplier
                          : 1.0),
                ),
          ],
          locationId: order.locationId,
        );
      }

      final orderNetItemsSum = orderItems.fold<double>(0.0, (sum, it) {
        final net = it.subtotal > 0
            ? it.subtotal
            : ((it.unitPrice * it.quantity) - it.discount)
                .clamp(0.0, double.infinity);
        return sum + net;
      });
      final orderSubtotal =
          orderNetItemsSum > 0 ? orderNetItemsSum : order.subtotal;
      final orderScale = orderSubtotal > 0
          ? (invoiceSubtotal / orderSubtotal).clamp(0.0, 1.0)
          : 1.0;
      final invoiceOrderDiscount =
          double.parse((order.discount * orderScale).toStringAsFixed(2));
      final taxableBase =
          (invoiceSubtotal - invoiceOrderDiscount).clamp(0.0, double.infinity);
      final isTaxInclusiveOrder = itemsToInvoice.isNotEmpty &&
          itemsToInvoice
              .every((e) => (e['sourceItem'] as SaleItem).taxInclusive);
      if (invoiceTax <= 0.0001) {
        if (order.taxRate > 0) {
          invoiceTax = isTaxInclusiveOrder
              ? double.parse(
                  (taxableBase -
                          (taxableBase / (1.0 + (order.taxRate / 100.0))))
                      .toStringAsFixed(2),
                )
              : double.parse(
                  (taxableBase * (order.taxRate / 100.0)).toStringAsFixed(2),
                );
        } else if (order.taxAmount > 0) {
          invoiceTax =
              double.parse((order.taxAmount * orderScale).toStringAsFixed(2));
        }
      }
      final isFirstConversion =
          order.orderStatus.trim().isEmpty || order.orderStatus == 'ordered';
      final invoiceShipping = isFirstConversion ? order.shipping : 0.0;
      final finalTotal = double.parse(
        (invoiceSubtotal -
                invoiceOrderDiscount +
                (isTaxInclusiveOrder ? 0.0 : invoiceTax) +
                invoiceShipping)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2),
      );
      final resolvedPaid = double.parse(
        (paidAmount ?? finalTotal).clamp(0.0, finalTotal).toStringAsFixed(2),
      );
      final paymentStatus =
          (resolvedPaid * 100).round() >= (finalTotal * 100).round()
              ? 'paid'
              : (resolvedPaid > 0 ? 'partial' : 'due');
      final commAmt = order.commissionPercent > 0
          ? double.parse(((finalTotal * order.commissionPercent) / 100.0)
              .toStringAsFixed(2))
          : 0.0;

      int? activeRegisterId;
      final regRows = await txn.query(
        'cash_registers',
        columns: ['id'],
        where: "status = 'open'",
        orderBy: 'id DESC',
        limit: 1,
      );
      if (regRows.isNotEmpty) {
        activeRegisterId = regRows.first['id'] as int?;
      }

      final invoiceNo = await _generateUniqueInvoiceNo(txn);
      final nowStr = DateTime.now().toIso8601String();

      final invoiceSale = Sale(
        invoiceNo: invoiceNo,
        customerId: order.customerId,
        customerName: order.customerName,
        locationId: order.locationId,
        cashRegisterId: activeRegisterId,
        subtotal: invoiceSubtotal,
        discount: invoiceOrderDiscount,
        taxAmount: invoiceTax,
        taxRate: order.taxRate,
        shipping: invoiceShipping,
        totalAmount: finalTotal,
        paidAmount: resolvedPaid,
        paymentMethod: paymentMethod,
        paymentStatus: paymentStatus,
        saleStatus: 'final',
        orderStatus: '',
        note: note.trim().isNotEmpty
            ? note.trim()
            : 'Converted from Sales Order #${order.invoiceNo}',
        createdAt: nowStr,
        userName: AuthService.currentUser?.name ?? order.userName,
        convertedFromOrderId: orderId,
        commissionAgentId: order.commissionAgentId,
        commissionAgentName: order.commissionAgentName,
        commissionPercent: order.commissionPercent,
        commissionAmount: commAmt,
        representativeName: order.representativeName,
        taxGroupId: order.taxGroupId,
        taxBreakdownJson: order.taxBreakdownJson,
      );

      final saleMap = invoiceSale.toMap();
      if (activeRegisterId != null) {
        saleMap['cash_register_id'] = activeRegisterId;
      }
      final saleId = await txn.insert('sales', saleMap);
      final savedItems = <SaleItem>[];
      final affectedProductIds = <int>{};

      final sumLineTaxes = itemsToInvoice.fold<double>(
          0.0, (s, e) => s + (e['lineTax'] as double));
      final orderLevelTaxToDistribute =
          (invoiceTax - sumLineTaxes).abs() <= 0.05
              ? 0.0
              : (invoiceTax - sumLineTaxes).clamp(0.0, double.infinity);
      final orderTaxPaisa = Money.toPaisa(orderLevelTaxToDistribute);
      final invoiceSubPaisa = Money.toPaisa(invoiceSubtotal);
      int allocatedOrderTaxPaisa = 0;

      for (int idx = 0; idx < itemsToInvoice.length; idx++) {
        final entry = itemsToInvoice[idx];
        final item = entry['sourceItem'] as SaleItem;
        final fulfillQty = entry['fulfillQty'] as double;
        final proratedBonus = entry['proratedBonus'] as double;
        final lineDisc = entry['lineDisc'] as double;
        final lineTax = entry['lineTax'] as double;
        final lineSub = entry['lineSubtotal'] as double;

        int sharePaisa = 0;
        if (orderTaxPaisa > 0 && invoiceSubPaisa > 0) {
          if (idx == itemsToInvoice.length - 1) {
            sharePaisa = (orderTaxPaisa - allocatedOrderTaxPaisa)
                .clamp(0, orderTaxPaisa);
          } else {
            sharePaisa =
                ((orderTaxPaisa * Money.toPaisa(lineSub)) / invoiceSubPaisa)
                    .round();
            allocatedOrderTaxPaisa += sharePaisa;
          }
        }
        final itemNetTax = Money.fromPaisa(Money.toPaisa(lineTax) + sharePaisa);

        final newItem = SaleItem(
          saleId: saleId,
          productId: item.productId,
          variationId: item.variationId,
          variationName: item.variationName,
          productName: item.productName,
          sku: item.sku,
          unitPrice: item.unitPrice,
          quantity: fulfillQty,
          fulfilledQuantity: fulfillQty,
          discount: lineDisc,
          subtotal: lineSub,
          batchNumber: item.batchNumber,
          expiryDate: item.expiryDate,
          bonusQuantity: proratedBonus,
          packDiscount: item.packDiscount,
          unitName: item.unitName,
          unitMultiplier: item.unitMultiplier,
          discountType: item.discountType,
          discountValue: item.discountValue,
          taxAmount: lineTax,
          taxName: item.taxName,
          unitCostAtSale: await _resolveUnitCostAtSale(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            fallbackCost: item.unitCostAtSale,
          ),
          netTaxAmount: itemNetTax,
          taxInclusive: item.taxInclusive,
        );
        final newItemId = await txn.insert('sale_items', newItem.toMap());
        savedItems.add(SaleItem.fromMap({...newItem.toMap(), 'id': newItemId}));

        // Update fulfilled_quantity on source Sales Order line item
        await txn.rawUpdate(
          'UPDATE sale_items SET fulfilled_quantity = fulfilled_quantity + ? WHERE id = ?',
          [fulfillQty, item.id],
        );

        // Deduct live stock + branch stock + bundles + FEFO batches
        if (item.productId != null) {
          final deductQty = (fulfillQty + proratedBonus) *
              (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);
          final bundleComponents = await txn.query(
            'product_bundles',
            where: 'parent_product_id = ?',
            whereArgs: [item.productId!],
          );
          if (bundleComponents.isNotEmpty) {
            for (final comp in bundleComponents) {
              final subProdId = comp['sub_product_id'] as int;
              affectedProductIds.add(subProdId);
              final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
              final compDeduct = deductQty * compQty;
              await adjustLocationStock(
                txn,
                productId: subProdId,
                locationId: order.locationId,
                delta: -compDeduct,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: subProdId,
                delta: -compDeduct,
              );
              if (compDeduct > 0) {
                await _deductStockBatchesInOrder(
                  txn,
                  productId: subProdId,
                  baseUnits: compDeduct,
                  saleId: saleId,
                  locationId: order.locationId,
                );
              }
            }
          } else {
            affectedProductIds.add(item.productId!);
            await adjustLocationStock(
              txn,
              productId: item.productId!,
              locationId: order.locationId,
              delta: -deductQty,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId!,
              variationId: item.variationId,
              delta: -deductQty,
            );
          }

          if (bundleComponents.isEmpty && deductQty > 0) {
            await _deductStockBatchesInOrder(
              txn,
              productId: item.productId!,
              baseUnits: deductQty,
              saleId: saleId,
              batchNumber: item.batchNumber,
              locationId: order.locationId,
            );
          }
        }
      }

      // Check whether all Sales Order items are now completely fulfilled
      final refreshedItems = await txn.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [orderId],
      );
      final allCompleted = refreshedItems.every((r) {
        final qty = (r['quantity'] as num?)?.toDouble() ?? 0.0;
        final fulfilled = (r['fulfilled_quantity'] as num?)?.toDouble() ?? 0.0;
        return fulfilled >= qty - 0.0001;
      });
      await txn.update(
        'sales',
        {
          'order_status': allCompleted ? 'completed' : 'partial',
          if (allCompleted) 'converted_to_sale_id': saleId,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      final dueAmt = double.parse(
        (finalTotal - resolvedPaid)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2),
      );
      if (order.customerId != null && dueAmt > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance + ? WHERE id = ?',
          [dueAmt, order.customerId],
        );
      }

      if (resolvedPaid > 0) {
        await _recordFinalSaleTenders(
          txn,
          saleId: saleId,
          sale: invoiceSale,
          refNo: invoiceNo,
          effectivePaid: resolvedPaid,
          cashRegisterId: activeRegisterId,
          chequeNumber: chequeNumber,
          bankName: bankName,
          chequeDueDate: chequeDueDate,
          nowStr: nowStr,
          noteOverride: 'Invoice from Sales Order ${order.invoiceNo}',
        );
      }

      await queueSyncItemInTxn(
        txn,
        entityType: 'sale',
        entityId: saleId.toString(),
        action: 'create',
        payload: {
          'sale': {...saleMap, 'id': saleId},
          'items': savedItems.map((i) => i.toMap()).toList(),
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'converted',
        entityType: 'sales_order',
        entityId: orderId,
        newValues: {
          'invoice_no': invoiceNo,
          'invoice_id': saleId,
          'order_status': allCompleted ? 'completed' : 'partial',
          'total_amount': finalTotal,
        },
        txn: txn,
      );

      return Sale(
        id: saleId,
        invoiceNo: invoiceSale.invoiceNo,
        customerId: invoiceSale.customerId,
        customerName: invoiceSale.customerName,
        locationId: invoiceSale.locationId,
        cashRegisterId: activeRegisterId,
        subtotal: invoiceSale.subtotal,
        discount: invoiceSale.discount,
        taxAmount: invoiceSale.taxAmount,
        taxRate: invoiceSale.taxRate,
        shipping: invoiceSale.shipping,
        totalAmount: invoiceSale.totalAmount,
        paidAmount: invoiceSale.paidAmount,
        paymentMethod: invoiceSale.paymentMethod,
        paymentStatus: invoiceSale.paymentStatus,
        saleStatus: 'final',
        note: invoiceSale.note,
        createdAt: invoiceSale.createdAt,
        userName: invoiceSale.userName,
        convertedFromOrderId: orderId,
        commissionAgentId: invoiceSale.commissionAgentId,
        commissionAgentName: invoiceSale.commissionAgentName,
        commissionPercent: invoiceSale.commissionPercent,
        commissionAmount: invoiceSale.commissionAmount,
        representativeName: invoiceSale.representativeName,
        items: savedItems,
      );
    });

    notifySyncAndRealtime(
      stockChanged: true,
      source: 'sales_order_convert',
      extra: {'saleId': createdInvoice.id},
    );
    return createdInvoice;
  }

  @override
  Future<List<SaleItem>> getSaleItems(int saleId) async {
    final rows =
        await db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
    return rows.map((e) => SaleItem.fromMap(e)).toList();
  }

  Future<Sale?> getSaleByInvoiceNo(String invoiceNo) async {
    final clean = invoiceNo.trim();
    if (clean.isEmpty) return null;
    final rows = await db.query(
      'sales',
      where:
          'deleted_at IS NULL AND (invoice_no = ? OR invoice_no = ? OR invoice_no LIKE ?)',
      whereArgs: [clean, 'INV-$clean', '%$clean%'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final sale = Sale.fromMap(rows.first);
    final items = await getSaleItems(sale.id!);
    return Sale.fromMap(sale.toMap(), items: items);
  }

  /// Settle partial / due sales payment and update customer balance ledger
  @override
  Future<void> settleSalePayment({
    required int saleId,
    required double amountPaid,
    required String paymentMethod,
    String accountName = 'Cash Register',
    String refNo = '',
    String note = '',
    String createdBy = 'Cashier',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String documentPath = '',
  }) async {
    requirePermission('contact.khata_payment',
        anyOf: const ['sale.edit', 'sale.create', 'pos.access']);
    if (Money.lte(amountPaid, 0.0)) {
      throw ArgumentError('Settlement amount must be greater than zero.');
    }
    final methodCheck = paymentMethod.trim().toLowerCase();
    if (methodCheck == 'credit' ||
        methodCheck == 'credit_note' ||
        methodCheck == 'advance' ||
        methodCheck == 'balance_adjustment') {
      throw ArgumentError(
        'Cannot settle due invoice with non-funded method "$paymentMethod".',
      );
    }
    await db.transaction((txn) async {
      final nowStr = DateTime.now().toIso8601String();
      await enforceFiscalLock(txn, nowStr);
      final saleRows = await txn.query('sales',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [saleId],
          limit: 1);
      if (saleRows.isEmpty) throw Exception('Sale #$saleId not found');
      final sale = Sale.fromMap(saleRows.first);
      if (sale.saleStatus != 'final') {
        throw StateError('Cannot settle payment on a non-final sale.');
      }

      final totalPaisa = Money.toPaisa(sale.totalAmount);
      final currentPaidPaisa = Money.toPaisa(sale.paidAmount);
      final remainingDuePaisa = totalPaisa - currentPaidPaisa;
      if (remainingDuePaisa <= 0) {
        throw StateError('Sale ${sale.invoiceNo} is already fully paid.');
      }
      final requestedPaisa = Money.toPaisa(amountPaid);
      final appliedPaisa = requestedPaisa > remainingDuePaisa
          ? remainingDuePaisa
          : requestedPaisa;
      final effectivePaidAmt = Money.fromPaisa(appliedPaisa);
      final newPaidPaisa = currentPaidPaisa + appliedPaisa;
      final newPaidAmount = Money.fromPaisa(newPaidPaisa);
      final newDuePaisa = totalPaisa - newPaidPaisa;
      final newDueAmount =
          newDuePaisa <= 0 ? 0.0 : Money.fromPaisa(newDuePaisa);
      final newStatus = newPaidPaisa >= totalPaisa ? 'paid' : 'partial';

      await txn.update(
        'sales',
        {
          'paid_amount': newPaidAmount,
          'due_amount': newDueAmount,
          'payment_status': newStatus,
        },
        where: 'id = ?',
        whereArgs: [saleId],
      );

      // Deduct recovered payment from customer's due ledger
      if (sale.customerId != null) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [effectivePaidAmt, sale.customerId],
        );
      }

      int? activeRegisterId;
      final openReg = await txn.query(
        'cash_registers',
        columns: ['id'],
        where: "status = 'open'",
        orderBy: 'id DESC',
        limit: 1,
      );
      if (openReg.isNotEmpty) {
        activeRegisterId = openReg.first['id'] as int?;
      }
      final acc = await adjustPaymentAccountBalance(
        txn,
        paymentMethod: paymentMethod,
        delta: effectivePaidAmt,
        accountNameHint: accountName,
      );

      final m = paymentMethod.toLowerCase();
      final isCheque = m == 'cheque';
      final resolvedRef = refNo.isNotEmpty
          ? refNo
          : 'REC-${DateTime.now().millisecondsSinceEpoch}';
      final resolvedNote =
          note.isNotEmpty ? note : 'Ledger due recovery for ${sale.invoiceNo}';
      // Record in payment_transactions table
      final ptId = await txn.insert('payment_transactions', {
        'transaction_type': 'sale',
        'parent_id': saleId,
        'contact_id': sale.customerId,
        'contact_name': sale.customerName,
        'payment_method': paymentMethod,
        'amount': effectivePaidAmt,
        'account_id': acc.$1,
        'account_name': acc.$2,
        'cash_register_id': activeRegisterId,
        'transaction_date': nowStr,
        'ref_no': resolvedRef,
        'note': resolvedNote,
        'cheque_number': isCheque ? chequeNumber : '',
        'bank_name': isCheque ? bankName : '',
        'cheque_due_date': isCheque ? chequeDueDate : '',
        'cheque_status': isCheque ? 'pending' : '',
        'document_path': documentPath,
        'created_by': createdBy,
        'created_at': nowStr,
      });
      if (!isCheque && acc.$1 != null && acc.$1! > 0) {
        await recordAccountTransactionInTxn(
          txn,
          accountId: acc.$1!,
          type: 'credit',
          subType: 'sale',
          amount: effectivePaidAmt,
          refNo: resolvedRef,
          operationDate: nowStr,
          note: resolvedNote,
          transactionId: saleId,
          transactionPaymentId: ptId,
          createdBy: createdBy,
        );
      }

      // Update active open cash register (skip uncleared cheques)
      if (!isCheque) {
        final col = m == 'cash'
            ? 'total_sales_cash'
            : (m == 'card' ? 'total_sales_card' : 'total_sales_other');
        await _adjustRegisterBucket(
          txn,
          cashRegisterId: activeRegisterId,
          column: col,
          delta: effectivePaidAmt,
        );
      }
    });
  }

  @override
  Future<void> transferSaleToCustomer({
    required int saleId,
    required Contact contact,
  }) async {
    requirePermission('sale.edit', anyOf: const ['sale.delete']);
    await db.transaction((txn) async {
      final saleRows = await txn.query('sales',
          where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (saleRows.isEmpty) throw Exception('Sale #$saleId not found');
      final sale = Sale.fromMap(saleRows.first);
      await enforceFiscalLock(txn, sale.createdAt);

      // Reassign customer on the sale record
      await txn.update(
        'sales',
        {
          'customer_id': contact.id,
          'customer_name': contact.name,
        },
        where: 'id = ?',
        whereArgs: [saleId],
      );

      // Only finalized sales carry ledger receivables or payment transactions
      if (sale.saleStatus != 'final') {
        await recordActivity(
          action: 'transferred',
          entityType: sale.saleStatus == 'quotation' ? 'quotation' : 'sale',
          entityId: saleId,
          oldValues: {'customer_id': sale.customerId},
          newValues: {'customer_id': contact.id, 'customer_name': contact.name},
          txn: txn,
        );
        return;
      }

      // Reassign customer on payment transactions linked to this invoice
      await txn.update(
        'payment_transactions',
        {
          'contact_id': contact.id,
          'contact_name': contact.name,
        },
        where: "transaction_type = 'sale' AND parent_id = ?",
        whereArgs: [saleId],
      );

      // Move unpaid receivable balance from old customer to new customer
      final due = sale.dueAmount;
      if (due > 0 && sale.customerId != contact.id) {
        if (sale.customerId != null) {
          await txn.rawUpdate(
            'UPDATE contacts SET balance = COALESCE(balance, 0) - ? WHERE id = ?',
            [due, sale.customerId],
          );
        }
        if (contact.id != null) {
          await txn.rawUpdate(
            'UPDATE contacts SET balance = COALESCE(balance, 0) + ? WHERE id = ?',
            [due, contact.id],
          );
        }
      }

      await recordActivity(
        action: 'transferred',
        entityType: 'sale',
        entityId: saleId,
        oldValues: {
          'customer_id': sale.customerId,
          'customer_name': sale.customerName,
          'due_amount': due,
        },
        newValues: {
          'customer_id': contact.id,
          'customer_name': contact.name,
          'due_amount': due,
        },
        txn: txn,
      );
    });
  }

  @override
  Future<int> parkSale(ParkedSale parked) async {
    final id = await db.insert('parked_sales', parked.toMap());
    DatabaseService.onRealtimeEvent?.call('drafts_updated', {
      'action': 'created',
      'id': id,
      'note': parked.note,
      'customer_name': parked.customerName,
      'total': parked.total,
    });
    return id;
  }

  @override
  Future<List<ParkedSale>> getParkedSales() async {
    final rows = await db.query('parked_sales', orderBy: 'id DESC');
    return rows.map((e) => ParkedSale.fromMap(e)).toList();
  }

  @override
  Future<int> deleteParkedSale(int id) async {
    requirePermission('pos.access', anyOf: const ['sale.delete', 'sale.edit']);
    final count =
        await db.delete('parked_sales', where: 'id = ?', whereArgs: [id]);
    if (count > 0) {
      DatabaseService.onRealtimeEvent?.call('drafts_updated', {
        'action': 'deleted',
        'id': id,
      });
    }
    return count;
  }

  // Purchases

  // ===================== SALES RETURNS =====================
  Future<List<SaleReturn>> getSaleReturns() async {
    final rows = await db.query('sale_returns', orderBy: 'id DESC');
    if (rows.isEmpty) return [];
    final retIds = rows.map((r) => r['id'] as int).toList(growable: false);
    final itemsByReturn = <int, List<SaleReturnItem>>{};
    const chunkSize = 400;
    for (int i = 0; i < retIds.length; i += chunkSize) {
      final chunk = retIds.sublist(
        i,
        (i + chunkSize) > retIds.length ? retIds.length : i + chunkSize,
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      final itemRows = await db.query(
        'sale_return_items',
        where: 'return_id IN ($placeholders)',
        whereArgs: chunk,
        orderBy: 'id ASC',
      );
      for (final ir in itemRows) {
        final rid = (ir['return_id'] as num?)?.toInt();
        if (rid != null) {
          itemsByReturn
              .putIfAbsent(rid, () => <SaleReturnItem>[])
              .add(SaleReturnItem.fromMap(ir));
        }
      }
    }
    return rows
        .map((r) => SaleReturn.fromMap(
              r,
              items: itemsByReturn[r['id'] as int] ?? const [],
            ))
        .toList();
  }

  Future<String> generateNextSaleReturnRef() async {
    final res =
        await db.rawQuery('SELECT COALESCE(MAX(id), 0) as c FROM sale_returns');
    final nextId = ((res.first['c'] as num?)?.toInt() ?? 0) + 1;
    return 'SR-${DateTime.now().year}-${nextId.toString().padLeft(4, '0')}';
  }

  /// Returns total already-returned quantities grouped by `product_id` for [saleId].
  Future<Map<int, double>> getReturnedQuantitiesForSale(int saleId) async {
    final rows = await db.rawQuery('''
      SELECT sri.product_id, SUM(sri.quantity) as returned_qty
      FROM sale_return_items sri
      JOIN sale_returns sr ON sr.id = sri.return_id
      WHERE sr.sale_id = ?
      GROUP BY sri.product_id
    ''', [saleId]);
    return {
      for (final r in rows)
        if (r['product_id'] != null)
          (r['product_id'] as int):
              (r['returned_qty'] as num?)?.toDouble() ?? 0.0,
    };
  }

  /// Returns total already-returned quantities keyed by `sale_items.id` for [saleId],
  /// distributing legacy rows where `sale_item_id IS NULL` across matching `product_id` lines.
  Future<Map<int, double>> getReturnedQuantitiesBySaleItem(int saleId) async {
    return _computeReturnedQuantitiesBySaleItem(db, saleId);
  }

  Future<Map<int, double>> _computeReturnedQuantitiesBySaleItem(
    DatabaseExecutor executor,
    int saleId,
  ) async {
    final saleItemRows = await executor.query(
      'sale_items',
      where: 'sale_id = ?',
      whereArgs: [saleId],
      orderBy: 'id ASC',
    );
    final result = <int, double>{
      for (final r in saleItemRows)
        if (r['id'] != null) (r['id'] as int): 0.0,
    };
    final returnRows = await executor.rawQuery('''
      SELECT sri.sale_item_id, sri.product_id, sri.variation_id,
             (sri.quantity * CASE WHEN COALESCE(sri.unit_multiplier, 1.0) > 0 THEN COALESCE(sri.unit_multiplier, 1.0) ELSE 1.0 END) AS base_qty
      FROM sale_return_items sri
      JOIN sale_returns sr ON sr.id = sri.return_id
      WHERE sr.sale_id = ?
      ORDER BY sri.id ASC
    ''', [saleId]);

    for (final ret in returnRows) {
      final qty = (ret['base_qty'] as num?)?.toDouble() ?? 0.0;
      if (qty <= 0) continue;
      final explicitSaleItemId = ret['sale_item_id'] as int?;
      if (explicitSaleItemId != null &&
          result.containsKey(explicitSaleItemId)) {
        result[explicitSaleItemId] = (result[explicitSaleItemId] ?? 0.0) + qty;
        continue;
      }
      final pid = ret['product_id'] as int?;
      final vid = ret['variation_id'] as int?;
      if (pid == null) continue;
      double rem = qty;
      for (final si in saleItemRows) {
        if (rem <= 0) break;
        final siId = si['id'] as int?;
        if (siId == null) continue;
        if (si['product_id'] != pid) continue;
        if (vid != null && si['variation_id'] != vid) continue;
        final siMult = (si['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
        final soldQty = ((si['quantity'] as num?)?.toDouble() ?? 0.0) *
            (siMult > 0 ? siMult : 1.0);
        final curRet = result[siId] ?? 0.0;
        final avail = (soldQty - curRet).clamp(0.0, double.infinity);
        if (avail <= 0) continue;
        final alloc = rem < avail ? rem : avail;
        result[siId] = curRet + alloc;
        rem -= alloc;
      }
      if (rem > 0) {
        final fallbackLine = saleItemRows
            .where((si) => si['product_id'] == pid && si['id'] != null)
            .firstOrNull;
        if (fallbackLine != null) {
          final fid = fallbackLine['id'] as int;
          result[fid] = (result[fid] ?? 0.0) + rem;
        }
      }
    }
    return result;
  }

  Future<int> addSaleReturn(SaleReturn sr, {int locationId = 1}) async {
    requirePermission('sale.return');
    final returnMethod = sr.paymentMethod.trim().toLowerCase();
    if ((returnMethod == 'credit_note' ||
            returnMethod == 'credit' ||
            returnMethod == 'balance_adjustment') &&
        sr.customerId == null) {
      throw StateError(
        'Credit note refund requires a registered customer account (not Walk-in).',
      );
    }
    final returnId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, sr.date);
      Sale? origSale;
      int targetLocId = locationId;
      if (sr.saleId != null && sr.saleId! > 0) {
        final origRows = await txn.query(
          'sales',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [sr.saleId],
          limit: 1,
        );
        if (origRows.isEmpty) {
          throw StateError('Original sale #${sr.saleId} not found.');
        }
        origSale = Sale.fromMap(origRows.first);
        if (origSale.saleStatus != 'final') {
          throw StateError(
            'Returns are only allowed against finalized sales invoices (status: ${origSale.saleStatus}).',
          );
        }
        if (targetLocId <= 1) {
          targetLocId = origSale.locationId;
        }

        final origItemRows = await txn.query(
          'sale_items',
          where: 'sale_id = ?',
          whereArgs: [sr.saleId],
          orderBy: 'id ASC',
        );
        final origItemsById = <int, SaleItem>{
          for (final r in origItemRows)
            if (r['id'] != null) (r['id'] as int): SaleItem.fromMap(r),
        };
        final returnedByLine =
            await _computeReturnedQuantitiesBySaleItem(txn, sr.saleId!);
        final returnedByProd = <int, double>{};
        final soldByProd = <int, double>{};
        for (final si in origItemsById.values) {
          if (si.productId != null && si.quantity > 0) {
            final siBase =
                si.quantity * (si.unitMultiplier > 0 ? si.unitMultiplier : 1.0);
            soldByProd[si.productId!] =
                (soldByProd[si.productId!] ?? 0.0) + siBase;
            returnedByProd[si.productId!] =
                (returnedByProd[si.productId!] ?? 0.0) +
                    (si.id != null ? (returnedByLine[si.id!] ?? 0.0) : 0.0);
          }
        }

        for (final item in sr.items) {
          if (item.quantity <= 0) {
            throw ArgumentError(
                'Return quantity must be positive for ${item.productName}.');
          }
          final itemMult = item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
          final retBaseQty = item.quantity * itemMult;
          if (item.saleItemId != null &&
              origItemsById.containsKey(item.saleItemId)) {
            final soldLine = origItemsById[item.saleItemId]!;
            final soldBaseQty = soldLine.quantity *
                (soldLine.unitMultiplier > 0 ? soldLine.unitMultiplier : 1.0);
            final prevRet = returnedByLine[item.saleItemId!] ?? 0.0;
            final remaining = soldBaseQty - prevRet;
            if (retBaseQty > remaining + 0.0001) {
              throw StateError(
                'Cannot return ${retBaseQty.toStringAsFixed(2)} base unit(s) of "${item.productName}": only ${remaining.clamp(0.0, double.infinity).toStringAsFixed(2)} remaining on invoice.',
              );
            }
            returnedByLine[item.saleItemId!] = prevRet + retBaseQty;
          } else if (item.productId > 0) {
            final totalSold = soldByProd[item.productId] ?? 0.0;
            final prevRet = returnedByProd[item.productId] ?? 0.0;
            final remaining = totalSold - prevRet;
            if (retBaseQty > remaining + 0.0001) {
              throw StateError(
                'Cannot return ${retBaseQty.toStringAsFixed(2)} base unit(s) of "${item.productName}": only ${remaining.clamp(0.0, double.infinity).toStringAsFixed(2)} remaining on invoice.',
              );
            }
            returnedByProd[item.productId] = prevRet + retBaseQty;
          }
        }
      }

      int? activeRegisterId;
      final regRows = await txn.query(
        'cash_registers',
        columns: ['id'],
        where: "status = 'open'",
        orderBy: 'id DESC',
        limit: 1,
      );
      if (regRows.isNotEmpty) {
        activeRegisterId = regRows.first['id'] as int?;
      }

      final map = {
        if (sr.id != null) 'id': sr.id,
        'ref_no': sr.returnNo,
        'sale_id': sr.saleId ?? 0,
        'invoice_no': sr.invoiceNo,
        'customer_id': sr.customerId,
        'customer_name': sr.customerName,
        'total_amount': sr.totalAmount,
        'refund_amount': sr.refundAmount,
        'refund_method': sr.paymentMethod,
        'status': sr.refundStatus,
        'date': sr.date,
        'reason': sr.reason,
        'note': sr.note.isNotEmpty ? sr.note : sr.reason,
        'created_by': sr.createdBy,
        'items_json': jsonEncode(sr.items.map((i) => i.toMap()).toList()),
        if (activeRegisterId != null) 'cash_register_id': activeRegisterId,
      };
      final id = await txn.insert('sale_returns', map);
      final affectedProductIds = <int>{};

      for (final item in sr.items) {
        final itemMap = item.toMap();
        itemMap['return_id'] = id;
        await txn.insert('sale_return_items', itemMap);

        final mult = item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
        final restockQty = item.quantity * mult;

        final isDamaged = item.isDamaged || item.destination == 'damaged';
        if (!isDamaged) {
          final bundleComponents = item.productId > 0
              ? await txn.query(
                  'product_bundles',
                  where: 'parent_product_id = ?',
                  whereArgs: [item.productId],
                )
              : <Map<String, dynamic>>[];
          if (bundleComponents.isNotEmpty) {
            for (final comp in bundleComponents) {
              final subProdId = comp['sub_product_id'] as int;
              affectedProductIds.add(subProdId);
              final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
              final compRestock = restockQty * compQty;
              await adjustLocationStock(
                txn,
                productId: subProdId,
                locationId: targetLocId,
                delta: compRestock,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: subProdId,
                delta: compRestock,
              );
            }
          } else if (item.productId > 0) {
            affectedProductIds.add(item.productId);
            await adjustLocationStock(
              txn,
              productId: item.productId,
              locationId: targetLocId,
              delta: restockQty,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: item.productId,
              variationId: item.variationId,
              delta: restockQty,
            );
            // Restore product_serials_batches for returned stock
            if (sr.saleId != null) {
              final restoredSerials = await txn.rawUpdate(
                "UPDATE product_serials_batches "
                "SET status = 'in_stock', sale_id = NULL, quantity = 1.0 "
                "WHERE id IN ("
                "  SELECT id FROM product_serials_batches "
                "  WHERE product_id = ? AND sale_id = ? "
                "  AND (COALESCE(serial_number_1, '') != '' OR COALESCE(serial_number_2, '') != '') "
                "  ORDER BY id DESC LIMIT ?"
                ")",
                [item.productId, sr.saleId, restockQty.ceil()],
              );
              if (restoredSerials == 0) {
                final targetBatch = item.batchNumber.trim();
                final batchRow = await txn.rawQuery(
                  "SELECT id FROM product_serials_batches "
                  "WHERE product_id = ? AND location_id = ? "
                  "AND COALESCE(serial_number_1, '') = '' AND COALESCE(serial_number_2, '') = '' "
                  "ORDER BY "
                  "CASE WHEN ? != '' AND LOWER(TRIM(COALESCE(batch_number, ''))) = LOWER(TRIM(?)) THEN 0 ELSE 1 END, "
                  "CASE WHEN sale_id = ? THEN 0 ELSE 1 END, id DESC LIMIT 1",
                  [
                    item.productId,
                    targetLocId,
                    targetBatch,
                    targetBatch,
                    sr.saleId,
                  ],
                );
                if (batchRow.isNotEmpty) {
                  await txn.rawUpdate(
                    "UPDATE product_serials_batches "
                    "SET status = 'in_stock', sale_id = NULL, quantity = COALESCE(quantity, 0) + ? "
                    "WHERE id = ?",
                    [restockQty, batchRow.first['id']],
                  );
                }
              }
            }
          }
        } else {
          final adjRef =
              'ADJ-DMG-$id-${item.productId}-${DateTime.now().millisecondsSinceEpoch % 10000}';
          await txn.insert('stock_adjustments', {
            'ref_no': adjRef,
            'location_id': targetLocId,
            'location_name': 'Damaged Stock Quarantine',
            'adjustment_type': 'abnormal',
            'total_amount': item.subtotal,
            'recovered_amount': 0.0,
            'reason':
                'Returned Damaged Stock (Ref: ${sr.returnNo}, Item: ${item.productName})',
            'date': DateTime.now().toIso8601String(),
            'items_json': jsonEncode([
              {
                'product_id': item.productId,
                'product_name': item.productName,
                'quantity': item.quantity,
                'unit_price': item.unitPrice,
                'subtotal': item.subtotal,
                'condition': 'damaged_quarantine',
              }
            ]),
          });
        }
      }

      final method = sr.paymentMethod.toLowerCase();
      if (sr.customerId != null &&
          sr.refundAmount > 0 &&
          (method == 'credit_note' ||
              method == 'credit' ||
              method == 'balance_adjustment')) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [sr.refundAmount, sr.customerId],
        );
      }

      // Reverse cumulative proportional loyalty points actually earned on the original sale
      int revokedPointsThisReturn = 0;
      if (sr.customerId != null &&
          sr.refundAmount > 0 &&
          origSale != null &&
          origSale.totalAmount > 0) {
        final earnedPts = await _readOriginalEarnedPoints(txn, origSale);
        if (earnedPts > 0) {
          final retSumRow = await txn.rawQuery(
            'SELECT COALESCE(SUM(refund_amount), 0.0) AS cum_ret FROM sale_returns WHERE sale_id = ?',
            [origSale.id],
          );
          final cumReturnedAmt =
              (retSumRow.first['cum_ret'] as num?)?.toDouble() ??
                  sr.refundAmount;
          int prevRevokedPts = 0;
          final priorReturnRows = await txn.query(
            'sale_returns',
            columns: ['id'],
            where: 'sale_id = ? AND id != ?',
            whereArgs: [origSale.id, id],
          );
          final priorReturnIds =
              priorReturnRows.map((r) => r['id']).whereType<int>().toList();
          bool foundInLogs = false;
          if (priorReturnIds.isNotEmpty) {
            final placeholders =
                List.filled(priorReturnIds.length, '?').join(',');
            final priorLogs = await txn.query(
              'activity_log',
              columns: ['new_values'],
              where:
                  "entity_type = 'sale_return' AND entity_id IN ($placeholders)",
              whereArgs: priorReturnIds,
            );
            for (final logRow in priorLogs) {
              final raw = logRow['new_values'] as String?;
              if (raw == null || raw.isEmpty) continue;
              try {
                final decoded = jsonDecode(raw);
                if (decoded is Map && decoded.containsKey('points_revoked')) {
                  foundInLogs = true;
                  prevRevokedPts +=
                      (decoded['points_revoked'] as num?)?.toInt() ?? 0;
                }
              } catch (_) {}
            }
          }
          if (!foundInLogs && priorReturnIds.isNotEmpty) {
            final prevRetAmt = (cumReturnedAmt - sr.refundAmount)
                .clamp(0.0, origSale.totalAmount);
            final prevRatio =
                (prevRetAmt / origSale.totalAmount).clamp(0.0, 1.0);
            prevRevokedPts =
                (earnedPts * prevRatio).round().clamp(0, earnedPts);
          }
          final cumRatio =
              (cumReturnedAmt / origSale.totalAmount).clamp(0.0, 1.0);
          final targetCumRevoked =
              (earnedPts * cumRatio).round().clamp(0, earnedPts);
          revokedPointsThisReturn = (targetCumRevoked - prevRevokedPts)
              .clamp(0, (earnedPts - prevRevokedPts).clamp(0, earnedPts));
          if (revokedPointsThisReturn > 0) {
            await txn.rawUpdate(
              'UPDATE contacts SET loyalty_points = MAX(0, loyalty_points - ?) WHERE id = ?',
              [revokedPointsThisReturn.toDouble(), sr.customerId],
            );
          }
        }
      }

      if (sr.refundAmount > 0 &&
          method != 'credit_note' &&
          method != 'balance_adjustment') {
        if (method == 'cash') {
          await _adjustRegisterBucket(
            txn,
            cashRegisterId: activeRegisterId,
            column: 'total_sales_cash',
            delta: -sr.refundAmount,
          );
        }
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: sr.paymentMethod,
          delta: -sr.refundAmount,
        );
        final nowStr = DateTime.now().toIso8601String();
        final opDate = sr.date.isNotEmpty ? sr.date : nowStr;
        final returnNote = sr.note.isNotEmpty ? sr.note : sr.reason;
        final ptId = await txn.insert('payment_transactions', {
          'transaction_type': 'sale_return',
          'parent_id': id,
          'contact_id': sr.customerId,
          'contact_name': sr.customerName,
          'payment_method': sr.paymentMethod,
          'amount': sr.refundAmount,
          'account_id': acc.$1,
          'account_name': acc.$2,
          'cash_register_id': activeRegisterId,
          'transaction_date': opDate,
          'ref_no': sr.returnNo,
          'note': returnNote,
          if (method == 'cheque') 'cheque_status': 'pending',
          'created_by': sr.createdBy,
          'created_at': nowStr,
        });
        if (method != 'cheque' && acc.$1 != null && acc.$1! > 0) {
          await recordAccountTransactionInTxn(
            txn,
            accountId: acc.$1!,
            type: 'debit',
            subType: 'sale_return',
            amount: sr.refundAmount,
            refNo: sr.returnNo,
            operationDate: opDate,
            note: returnNote,
            transactionId: id,
            transactionPaymentId: ptId,
            createdBy: sr.createdBy,
          );
        }
      }
      await recordActivity(
        action: 'created',
        entityType: 'sale_return',
        entityId: id,
        newValues: {
          'return_no': sr.returnNo,
          'sale_id': sr.saleId,
          'refund_amount': sr.refundAmount,
          'points_revoked': revokedPointsThisReturn,
        },
        txn: txn,
      );
      await queueSyncItemInTxn(
        txn,
        entityType: 'sale_return',
        entityId: id.toString(),
        action: 'create',
        payload: {
          'return': {...map, 'id': id}
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);
      return id;
    });
    notifySyncAndRealtime(
      stockChanged: true,
      source: 'sale_return',
      extra: {
        'action': 'sale_return',
        'location_id': locationId,
        'product_ids': sr.items.map((i) => i.productId).toList(),
      },
    );
    return returnId;
  }

  Future<bool> _isOversellingAllowed(DatabaseExecutor txn) async {
    final rows = await txn.query(
      'business_settings',
      columns: ['allow_overselling'],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return (rows.first['allow_overselling'] as int? ?? 0) == 1;
  }

  Future<void> _enforceAggregatedStock(
    DatabaseExecutor txn, {
    required List<({int productId, int? variationId, double baseQty})> lines,
    required int locationId,
  }) async {
    if (lines.isEmpty) return;
    final safeLocId = locationId > 0 ? locationId : 1;
    final aggregated =
        <String, ({int productId, int? variationId, double qty})>{};
    for (final line in lines) {
      if (line.baseQty <= 0) continue;
      final bundleComponents = await txn.query(
        'product_bundles',
        where: 'parent_product_id = ?',
        whereArgs: [line.productId],
      );
      if (bundleComponents.isNotEmpty) {
        for (final comp in bundleComponents) {
          final subProdId = comp['sub_product_id'] as int;
          final compQty = (comp['quantity'] as num?)?.toDouble() ?? 1.0;
          final key = '$subProdId:0';
          final prev = aggregated[key];
          aggregated[key] = (
            productId: subProdId,
            variationId: null,
            qty: (prev?.qty ?? 0.0) + (line.baseQty * compQty),
          );
        }
      } else {
        final key = '${line.productId}:${line.variationId ?? 0}';
        final prev = aggregated[key];
        aggregated[key] = (
          productId: line.productId,
          variationId: line.variationId,
          qty: (prev?.qty ?? 0.0) + line.baseQty,
        );
      }
    }
    for (final entry in aggregated.values) {
      final prodRows = await txn.query(
        'products',
        columns: ['name', 'stock_quantity', 'manage_stock'],
        where: 'id = ?',
        whereArgs: [entry.productId],
        limit: 1,
      );
      if (prodRows.isEmpty) continue;
      final manageStock = (prodRows.first['manage_stock'] as int? ?? 1) != 0;
      if (!manageStock) continue;
      final globalAvail =
          (prodRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      double avail = globalAvail;
      if (entry.variationId != null) {
        final varRows = await txn.query(
          'variations',
          columns: ['stock_quantity'],
          where: 'id = ?',
          whereArgs: [entry.variationId],
          limit: 1,
        );
        if (varRows.isNotEmpty) {
          avail = (varRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        }
      } else {
        final locRows = await txn.query(
          'product_locations',
          columns: ['qty_available'],
          where: 'product_id = ? AND location_id = ?',
          whereArgs: [entry.productId, safeLocId],
          limit: 1,
        );
        if (locRows.isNotEmpty) {
          avail = (locRows.first['qty_available'] as num?)?.toDouble() ?? 0.0;
        } else if (safeLocId > 1) {
          avail = 0.0;
        } else {
          final otherLocRows = await txn.query(
            'product_locations',
            columns: ['qty_available'],
            where: 'product_id = ? AND location_id != 1',
            whereArgs: [entry.productId],
          );
          final otherSum = otherLocRows.fold<double>(
            0.0,
            (s, r) => s + ((r['qty_available'] as num?)?.toDouble() ?? 0.0),
          );
          avail = (globalAvail - otherSum).clamp(0.0, double.infinity);
        }
      }
      if (entry.qty > avail + 0.0001) {
        throw StateError(
          'Insufficient stock for "${prodRows.first['name']}": available ${avail.toStringAsFixed(2)}, requested ${entry.qty.toStringAsFixed(2)}.',
        );
      }
    }
  }

  /// Deducts [baseUnits] from in-stock batches/serials in FIFO/FEFO or LIFO order.
  /// Returns the exact weighted unit purchase cost of the deducted batch(es) for
  /// true FIFO/FEFO/LIFO COGS locking, or `null` under AVCO / when no priced batch exists.
  Future<double?> _deductStockBatchesInOrder(
    DatabaseExecutor txn, {
    required int productId,
    required double baseUnits,
    required int saleId,
    String? batchNumber,
    int? locationId,
  }) async {
    if (baseUnits <= 0) return null;
    final bsMethodRows = await txn.query(
      'business_settings',
      columns: ['stock_accounting_method'],
      orderBy: 'id DESC',
      limit: 1,
    );
    final acctMethod = bsMethodRows.isNotEmpty
        ? (bsMethodRows.first['stock_accounting_method'] as String? ?? 'FIFO')
            .trim()
            .toUpperCase()
        : 'FIFO';
    final isAvco = acctMethod == 'AVCO' || acctMethod.contains('AVERAGE');
    final batchOrderBy = acctMethod == 'LIFO'
        ? 'id DESC'
        : "CASE WHEN COALESCE(expiry_date, '') = '' THEN '9999-12-31' ELSE expiry_date END ASC, id ASC";
    final clauses = <String>[
      "product_id = ?",
      "status = 'in_stock'",
      'quantity > 0'
    ];
    final args = <Object?>[productId];
    if (batchNumber != null && batchNumber.trim().isNotEmpty) {
      clauses.add('batch_number = ?');
      args.add(batchNumber.trim());
    }
    if (locationId != null && locationId > 0) {
      clauses.add('location_id = ?');
      args.add(locationId);
    }
    var batchRows = await txn.query(
      'product_serials_batches',
      where: clauses.join(' AND '),
      whereArgs: args,
      orderBy: batchOrderBy,
    );
    // If an explicit batchNumber ran out mid-sale, spill over to remaining in-stock batches in FIFO/FEFO/LIFO order
    if (batchNumber != null && batchNumber.trim().isNotEmpty) {
      final explicitAvail = batchRows.fold<double>(
        0.0,
        (s, b) => s + ((b['quantity'] as num?)?.toDouble() ?? 0.0),
      );
      if (explicitAvail + 0.0001 < baseUnits) {
        final spillClauses = <String>[
          "product_id = ?",
          "status = 'in_stock'",
          'quantity > 0',
          'COALESCE(batch_number, \'\') != ?',
        ];
        final spillArgs = <Object?>[productId, batchNumber.trim()];
        if (locationId != null && locationId > 0) {
          spillClauses.add('location_id = ?');
          spillArgs.add(locationId);
        }
        final spillRows = await txn.query(
          'product_serials_batches',
          where: spillClauses.join(' AND '),
          whereArgs: spillArgs,
          orderBy: batchOrderBy,
        );
        batchRows = [...batchRows, ...spillRows];
      }
    }
    if (batchRows.isEmpty) return null;
    double remainingUnits = baseUnits;
    double totalCostAccumulator = 0.0;
    double totalPricedUnits = 0.0;
    for (final b in batchRows) {
      if (remainingUnits <= 0.00001) break;
      final available = (b['quantity'] as num?)?.toDouble() ?? 0.0;
      if (available <= 0) continue;
      final taken = available < remainingUnits ? available : remainingUnits;
      final leftover = available - taken;
      final bCost = (b['purchase_price'] as num?)?.toDouble() ?? 0.0;
      if (bCost > 0) {
        totalCostAccumulator += taken * bCost;
        totalPricedUnits += taken;
      }
      await txn.update(
        'product_serials_batches',
        {
          'quantity': leftover,
          'status': leftover <= 0.00001 ? 'sold' : 'in_stock',
          if (leftover <= 0.00001) 'sale_id': saleId,
        },
        where: 'id = ?',
        whereArgs: [b['id']],
      );
      remainingUnits -= taken;
    }
    if (isAvco || totalPricedUnits <= 0.00001) return null;
    return double.parse(
      (totalCostAccumulator / totalPricedUnits).toStringAsFixed(2),
    );
  }
}
