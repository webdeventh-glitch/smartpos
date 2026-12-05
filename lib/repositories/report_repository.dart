import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/app_logger.dart';
import 'base_repository.dart';

class _ReportCacheEntry {
  final dynamic data;
  final DateTime expiresAt;
  const _ReportCacheEntry(this.data, this.expiresAt);
  bool get isValid => DateTime.now().isBefore(expiresAt);
}

/// Manages dashboard KPIs, P&L, stock valuation, expiry traceability, register shifts, and trend analytics.
class ReportRepository extends BaseRepository {
  const ReportRepository([super.dbService]);

  static final Map<String, _ReportCacheEntry> _queryCache = {};
  static const Duration _cacheTtl = Duration(seconds: 30);

  static void clearCache() => _queryCache.clear();

  static T? _getCached<T>(String key) {
    final entry = _queryCache[key];
    if (entry != null && entry.isValid && entry.data is T) {
      return entry.data as T;
    }
    return null;
  }

  static void _putCached(String key, dynamic data) {
    _queryCache[key] = _ReportCacheEntry(data, DateTime.now().add(_cacheTtl));
  }

  /// Ultimate POS Register & Cashier Shift Report
  Future<List<Map<String, dynamic>>> getRegisterReport({
    DateTime? startDate,
    DateTime? endDate,
    String? status,
    String? cashierName,
  }) async {
    final conditions = <String>[];
    final args = <dynamic>[];

    if (status != null && status != 'all' && status.isNotEmpty) {
      conditions.add('status = ?');
      args.add(status);
    }

    if (cashierName != null && cashierName.trim().isNotEmpty) {
      conditions.add('cashier_name LIKE ?');
      args.add('%${cashierName.trim()}%');
    }

    if (startDate != null && endDate != null) {
      final df = DateFormat('yyyy-MM-dd');
      conditions.add(
          'substr(opened_at, 1, 10) >= ? AND substr(opened_at, 1, 10) <= ?');
      args.addAll([df.format(startDate), df.format(endDate)]);
    }

    final whereClause =
        conditions.isNotEmpty ? 'WHERE ${conditions.join(' AND ')}' : '';
    final rows = await db.rawQuery(
      'SELECT * FROM cash_registers $whereClause ORDER BY id DESC',
      args,
    );

    return rows.map((r) {
      final map = Map<String, dynamic>.from(r);
      final opening = (map['opening_amount'] as num?)?.toDouble() ?? 0.0;
      final cashSales = (map['total_sales_cash'] as num?)?.toDouble() ?? 0.0;
      final cardSales = (map['total_sales_card'] as num?)?.toDouble() ?? 0.0;
      final otherSales = (map['total_sales_other'] as num?)?.toDouble() ?? 0.0;
      final cashIn = (map['total_cash_in'] as num?)?.toDouble() ?? 0.0;
      final cashOut = (map['total_cash_out'] as num?)?.toDouble() ?? 0.0;
      final closing = (map['closing_amount'] as num?)?.toDouble() ?? 0.0;
      final st = (map['status'] as String?) ?? 'closed';

      final totalSales = cashSales + cardSales + otherSales;
      final expectedCash = opening + cashSales + cashIn - cashOut;
      final diff = st == 'closed' ? (closing - expectedCash) : 0.0;

      map['total_sales'] = totalSales;
      map['expected_cash'] = expectedCash;
      map['difference'] = diff;
      return map;
    }).toList();
  }

  /// Ultimate POS Stock Expiry & Batch Traceability Report (multi-lot batches + legacy products)
  Future<List<Map<String, dynamic>>> getStockExpiryReport({
    String? filter,
    String? searchQuery,
  }) async {
    final batchRows = await db.rawQuery('''
      SELECT 
        p.id as product_id,
        p.name as product_name,
        p.sku,
        p.barcode,
        b.batch_number as batch_number,
        b.expiry_date as expiry_date,
        b.quantity as stock_quantity,
        CASE WHEN COALESCE(b.purchase_price, 0) > 0 THEN b.purchase_price ELSE p.purchase_price END as purchase_price,
        CASE WHEN COALESCE(b.selling_price, 0) > 0 THEN b.selling_price ELSE p.selling_price END as selling_price,
        c.name as category_name
      FROM product_serials_batches b
      JOIN products p ON b.product_id = p.id
      LEFT JOIN categories c ON p.category_id = c.id
      WHERE p.deleted_at IS NULL
        AND b.status = 'in_stock'
        AND COALESCE(b.quantity, 0) > 0
        AND b.expiry_date IS NOT NULL
        AND TRIM(b.expiry_date) != ''
      ORDER BY p.name ASC, b.id ASC
    ''');
    final batchedProductIds = <int>{
      for (final r in batchRows)
        if (r['product_id'] != null) (r['product_id'] as num).toInt(),
    };
    final legacyRows = await db.rawQuery('''
      SELECT 
        p.id as product_id,
        p.name as product_name,
        p.sku,
        p.barcode,
        p.batch_number,
        p.expiry_date,
        p.stock_quantity,
        p.purchase_price,
        p.selling_price,
        c.name as category_name
      FROM products p
      LEFT JOIN categories c ON p.category_id = c.id
      WHERE p.deleted_at IS NULL
        AND p.expiry_date IS NOT NULL 
        AND TRIM(p.expiry_date) != '' 
        AND p.stock_quantity > 0
      ORDER BY p.name ASC
    ''');
    final rows = <Map<String, dynamic>>[
      ...batchRows,
      for (final r in legacyRows)
        if (!batchedProductIds
            .contains((r['product_id'] as num?)?.toInt() ?? -1))
          r,
    ];

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final results = <Map<String, dynamic>>[];

    for (final r in rows) {
      final pName = (r['product_name'] as String?) ?? 'Product';
      final sku = (r['sku'] as String?) ?? '';
      final batch = (r['batch_number'] as String?) ?? '-';
      final expStr = (r['expiry_date'] as String?) ?? '';
      final stockQty = (r['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      final cost = (r['purchase_price'] as num?)?.toDouble() ?? 0.0;
      final price = (r['selling_price'] as num?)?.toDouble() ?? 0.0;

      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final q = searchQuery.toLowerCase().trim();
        final match = pName.toLowerCase().contains(q) ||
            sku.toLowerCase().contains(q) ||
            batch.toLowerCase().contains(q);
        if (!match) continue;
      }

      final expDate = parseExpiryDate(expStr);
      int? daysRemaining;
      String statusCategory = 'valid';

      if (expDate != null) {
        final expDay = DateTime(expDate.year, expDate.month, expDate.day);
        daysRemaining = expDay.difference(today).inDays;
        if (daysRemaining < 0) {
          statusCategory = 'expired';
        } else if (daysRemaining <= 30) {
          statusCategory = '30_days';
        } else if (daysRemaining <= 60) {
          statusCategory = '60_days';
        } else if (daysRemaining <= 90) {
          statusCategory = '90_days';
        } else {
          statusCategory = 'valid';
        }
      }

      if (filter != null && filter != 'all') {
        if (filter == 'expired' && statusCategory != 'expired') continue;
        if (filter == '30_days' &&
            statusCategory != '30_days' &&
            statusCategory != 'expired') {
          continue;
        }
        if (filter == '60_days' &&
            statusCategory != '30_days' &&
            statusCategory != '60_days' &&
            statusCategory != 'expired') {
          continue;
        }
        if (filter == '90_days' &&
            statusCategory != '30_days' &&
            statusCategory != '60_days' &&
            statusCategory != '90_days' &&
            statusCategory != 'expired') {
          continue;
        }
      }

      final costRisk = stockQty * cost;
      final retailRisk = stockQty * price;

      results.add({
        'product_id': r['product_id'],
        'product_name': pName,
        'sku': sku,
        'barcode': r['barcode'] ?? '',
        'batch_number': batch,
        'expiry_date': expStr,
        'parsed_expiry': expDate?.toIso8601String(),
        'days_remaining': daysRemaining,
        'status_category': statusCategory,
        'stock_quantity': stockQty,
        'purchase_price': cost,
        'selling_price': price,
        'stock_value_cost': costRisk,
        'stock_value_retail': retailRisk,
        'category_name': r['category_name'] ?? 'General',
      });
    }

    results.sort((a, b) {
      final daysA = a['days_remaining'] as int? ?? 999999;
      final daysB = b['days_remaining'] as int? ?? 999999;
      return daysA.compareTo(daysB);
    });

    return results;
  }

  Future<double> _getReturnedCogs({
    String? startDate,
    String? endDate,
  }) async {
    try {
      final args = <dynamic>[];
      var whereClause =
          " WHERE COALESCE(sri.is_damaged, 0) = 0 AND COALESCE(sri.destination, 'active') != 'damaged'";
      if (startDate != null && endDate != null) {
        whereClause +=
            ' AND substr(sr.date, 1, 10) >= ? AND substr(sr.date, 1, 10) <= ?';
        args.addAll([startDate, endDate]);
      }
      final rows = await db.rawQuery(
        'SELECT COALESCE(SUM(sri.quantity * (CASE WHEN sri.unit_multiplier > 0 THEN sri.unit_multiplier ELSE 1.0 END) * '
        '(CASE WHEN COALESCE(si.unit_cost_at_sale, 0) > 0 THEN si.unit_cost_at_sale ELSE COALESCE(p.purchase_price, 0) END)), 0) as ret_cogs '
        'FROM sale_return_items sri '
        'JOIN sale_returns sr ON sri.return_id = sr.id '
        'LEFT JOIN sale_items si ON sri.sale_item_id = si.id '
        'LEFT JOIN products p ON sri.product_id = p.id$whereClause',
        args,
      );
      return (rows.first['ret_cogs'] as num?)?.toDouble() ?? 0.0;
    } catch (e, st) {
      AppLogger.warning(
        'ReportRepository',
        'Failed loading returned COGS offset',
        e,
        st,
      );
      return 0.0;
    }
  }

  Future<({double totalLoss, double recovered, double netLoss})>
      _getStockShrinkageSummary({
    String? startDay,
    String? endDay,
  }) async {
    try {
      final args = <dynamic>[];
      var whereClause =
          " WHERE LOWER(COALESCE(adjustment_type, 'normal')) NOT IN ('increase', 'addition') "
          "AND COALESCE(location_name, '') != 'Damaged Stock Quarantine' "
          "AND COALESCE(ref_no, '') NOT LIKE 'ADJ-EDIT-%'";
      if (startDay != null && endDay != null) {
        whereClause +=
            ' AND substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?';
        args.addAll([startDay, endDay]);
      }
      final rows = await db.rawQuery(
        'SELECT COALESCE(SUM(total_amount), 0) as total_loss, '
        'COALESCE(SUM(recovered_amount), 0) as total_recovered, '
        'COALESCE(SUM(MAX(0, total_amount - COALESCE(recovered_amount, 0))), 0) as net_loss '
        'FROM stock_adjustments$whereClause',
        args,
      );
      final totalLoss = (rows.first['total_loss'] as num?)?.toDouble() ?? 0.0;
      final recovered =
          (rows.first['total_recovered'] as num?)?.toDouble() ?? 0.0;
      final netLoss = (rows.first['net_loss'] as num?)?.toDouble() ?? 0.0;
      return (totalLoss: totalLoss, recovered: recovered, netLoss: netLoss);
    } catch (e, st) {
      AppLogger.warning(
          'ReportRepository', 'Failed loading stock shrinkage summary', e, st);
      return (totalLoss: 0.0, recovered: 0.0, netLoss: 0.0);
    }
  }

  // Dashboard Aggregates (Step 7.1: Date Range Aware + Step 7.5 Cache)
  Future<Map<String, dynamic>> getDashboardMetrics({
    DateTime? startDate,
    DateTime? endDate,
    bool forceRefresh = false,
  }) async {
    final dfDay = DateFormat('yyyy-MM-dd');
    final startStr = startDate != null ? dfDay.format(startDate) : null;
    final expStartStr = startStr;
    final expEndStr = endDate != null ? dfDay.format(endDate) : null;

    final cacheKey =
        'dash_${dbService.dbFilePath ?? "mem"}_${startStr ?? "all"}_${expEndStr ?? "all"}';
    if (!forceRefresh) {
      final cached = _getCached<Map<String, dynamic>>(cacheKey);
      if (cached != null) return Map<String, dynamic>.from(cached);
    }

    final salesArgs = <dynamic>[];
    String salesDateClause = '';
    if (startStr != null && expEndStr != null) {
      salesDateClause =
          ' AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ?';
      salesArgs.addAll([startStr, expEndStr]);
    }

    final purchaseArgs = <dynamic>[];
    String purchaseDateClause =
        " WHERE deleted_at IS NULL AND COALESCE(is_purchase_order, 0) = 0 AND LOWER(COALESCE(status, '')) IN ('received', 'partial')";
    if (startStr != null && expEndStr != null) {
      purchaseDateClause +=
          ' AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ?';
      purchaseArgs.addAll([startStr, expEndStr]);
    }

    final expArgs = <dynamic>[];
    String expDateClause = ' WHERE deleted_at IS NULL';
    if (expStartStr != null && expEndStr != null) {
      expDateClause +=
          ' AND substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?';
      expArgs.addAll([expStartStr, expEndStr]);
    }

    // Total Sales & Invoice Due
    final salesResult = await db.rawQuery('''
      SELECT 
        COUNT(*) as total_invoices,
        SUM(total_amount) as total_sales,
        SUM(COALESCE(tax_amount, 0)) as output_tax,
        SUM(MAX(0, total_amount - paid_amount)) as total_invoice_due
      FROM sales WHERE deleted_at IS NULL AND sale_status = 'final'$salesDateClause
    ''', salesArgs);

    // Total Purchases & Purchase Due
    final purchaseResult = await db.rawQuery('''
      SELECT 
        COUNT(*) as total_purchases_count,
        SUM(total_amount) as total_purchases,
        SUM(MAX(0, total_amount - paid_amount)) as total_purchase_due
      FROM purchases$purchaseDateClause
    ''', purchaseArgs);

    // Total Expenses (subtracting refunded expenses)
    final expenseResult = await db.rawQuery('''
      SELECT SUM(CASE WHEN COALESCE(is_refund, 0) = 1 THEN -amount ELSE amount END) as total_expenses FROM expenses$expDateClause
    ''', expArgs);

    // Product Count, Stock Units, Low Stock & Out-of-Stock Count (managed stock only)
    final productResult = await db.rawQuery('''
      SELECT 
        COUNT(*) as total_products,
        SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity <= alert_quantity THEN 1 ELSE 0 END) as low_stock_count,
        SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity <= 0 THEN 1 ELSE 0 END) as out_of_stock_count,
        COALESCE(SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0 THEN stock_quantity ELSE 0 END), 0.0) as total_stock_units
      FROM products
      WHERE deleted_at IS NULL
    ''');

    // Customer & Supplier count
    final contactResult = await db.rawQuery('''
      SELECT 
        SUM(CASE WHEN type = 'customer' THEN 1 ELSE 0 END) as customer_count,
        SUM(CASE WHEN type = 'supplier' THEN 1 ELSE 0 END) as supplier_count
      FROM contacts
      WHERE deleted_at IS NULL
    ''');

    final totalSales =
        (salesResult.first['total_sales'] as num?)?.toDouble() ?? 0.0;
    final outputTax =
        (salesResult.first['output_tax'] as num?)?.toDouble() ?? 0.0;
    final invoiceDue =
        (salesResult.first['total_invoice_due'] as num?)?.toDouble() ?? 0.0;
    final totalPurchases =
        (purchaseResult.first['total_purchases'] as num?)?.toDouble() ?? 0.0;
    final purchaseDue =
        (purchaseResult.first['total_purchase_due'] as num?)?.toDouble() ?? 0.0;
    final totalExpenses =
        (expenseResult.first['total_expenses'] as num?)?.toDouble() ?? 0.0;
    final totalInvoices = (salesResult.first['total_invoices'] as int?) ?? 0;
    final totalPurchasesCount =
        (purchaseResult.first['total_purchases_count'] as int?) ?? 0;
    final totalProducts = (productResult.first['total_products'] as int?) ?? 0;
    final lowStockCount = (productResult.first['low_stock_count'] as int?) ?? 0;
    final outOfStockCount =
        (productResult.first['out_of_stock_count'] as int?) ?? 0;
    final totalStockUnits =
        (productResult.first['total_stock_units'] as num?)?.toDouble() ?? 0.0;
    final customerCount = (contactResult.first['customer_count'] as int?) ?? 0;
    final supplierCount = (contactResult.first['supplier_count'] as int?) ?? 0;

    int pendingChequesCount = 0;
    try {
      final chqRes = await db.rawQuery(
        "SELECT COUNT(*) as cnt FROM payment_transactions WHERE LOWER(payment_method) = 'cheque' AND COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending'",
      );
      pendingChequesCount = (chqRes.first['cnt'] as int?) ?? 0;
    } catch (_) {}

    double totalSellReturn = 0.0;
    try {
      final sRetRes = await db.rawQuery(
        expStartStr != null && expEndStr != null
            ? 'SELECT SUM(total_amount) as total FROM sale_returns WHERE substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?'
            : 'SELECT SUM(total_amount) as total FROM sale_returns',
        expStartStr != null && expEndStr != null
            ? [expStartStr, expEndStr]
            : const [],
      );
      totalSellReturn = (sRetRes.first['total'] as num?)?.toDouble() ?? 0.0;
    } catch (e, st) {
      AppLogger.warning(
          'DatabaseService', 'Failed loading sale_returns sum', e, st);
    }

    double totalPurchaseReturn = 0.0;
    try {
      final pRetRes = await db.rawQuery(
        expStartStr != null && expEndStr != null
            ? 'SELECT SUM(total_amount) as total FROM purchase_returns WHERE substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?'
            : 'SELECT SUM(total_amount) as total FROM purchase_returns',
        expStartStr != null && expEndStr != null
            ? [expStartStr, expEndStr]
            : const [],
      );
      totalPurchaseReturn = (pRetRes.first['total'] as num?)?.toDouble() ?? 0.0;
    } catch (e, st) {
      AppLogger.warning(
          'DatabaseService', 'Failed loading purchase_returns sum', e, st);
    }

    // True COGS for Dashboard period (prefer immutable unit_cost_at_sale snapshot)
    final cogsResult = await db.rawQuery(
      "SELECT SUM((si.quantity + COALESCE(si.bonus_quantity, 0)) * (CASE WHEN si.unit_multiplier > 0 THEN si.unit_multiplier ELSE 1.0 END) * "
      "(CASE WHEN COALESCE(si.unit_cost_at_sale, 0) > 0 THEN si.unit_cost_at_sale ELSE COALESCE(p.purchase_price, 0) END)) as cogs "
      "FROM sale_items si JOIN sales s ON si.sale_id = s.id LEFT JOIN products p ON si.product_id = p.id "
      "WHERE s.deleted_at IS NULL AND s.sale_status = 'final'${salesDateClause.replaceAll('created_at', 's.created_at')}",
      salesArgs,
    );
    final grossCogs = (cogsResult.first['cogs'] as num?)?.toDouble() ?? 0.0;
    final retCogs = await _getReturnedCogs(
      startDate: expStartStr,
      endDate: expEndStr,
    );
    final periodCogs = (grossCogs - retCogs).clamp(0.0, double.infinity);
    final returnedOutputTax = await _getReturnedOutputTax(
      startDay: expStartStr,
      endDay: expEndStr,
    );
    final netOutputTax =
        (outputTax - returnedOutputTax).clamp(0.0, outputTax).toDouble();
    final netSalesExTax = (totalSales - totalSellReturn - netOutputTax)
        .clamp(0.0, double.infinity);
    final shrinkage = await _getStockShrinkageSummary(
      startDay: expStartStr,
      endDay: expEndStr,
    );

    final result = {
      'totalSales': totalSales,
      'outputTax': outputTax,
      'returnedOutputTax': returnedOutputTax,
      'netOutputTax': netOutputTax,
      'netSalesExTax': netSalesExTax,
      'invoiceDue': invoiceDue,
      'totalPurchases': totalPurchases,
      'purchaseDue': purchaseDue,
      'totalExpenses': totalExpenses,
      'totalSellReturn': totalSellReturn,
      'totalPurchaseReturn': totalPurchaseReturn,
      'cogs': periodCogs,
      'netProfit':
          netSalesExTax - periodCogs - totalExpenses - shrinkage.netLoss,
      'totalProducts': totalProducts,
      'lowStockCount': lowStockCount,
      'outOfStockCount': outOfStockCount,
      'totalStockUnits': totalStockUnits,
      'totalInvoices': totalInvoices,
      'totalPurchasesCount': totalPurchasesCount,
      'pendingChequesCount': pendingChequesCount,
      'customerCount': customerCount,
      'supplierCount': supplierCount,
    };
    _putCached(cacheKey, result);
    return result;
  }

  /// Estimates the tax portion embedded inside sale returns for the given period
  /// so `netSalesExTax` does not double-deduct refunded tax.
  Future<double> _getReturnedOutputTax({
    String? startDay,
    String? endDay,
  }) async {
    try {
      final hasRange = startDay != null && endDay != null;
      final res = await db.rawQuery(
        'SELECT COALESCE(SUM('
        'CASE WHEN (COALESCE(s.total_amount, 0) - COALESCE(s.shipping, 0)) > 0 '
        'THEN sr.total_amount * (COALESCE(s.tax_amount, 0) / (COALESCE(s.total_amount, 0) - COALESCE(s.shipping, 0))) '
        'ELSE 0 END), 0.0) as ret_tax '
        'FROM sale_returns sr '
        'LEFT JOIN sales s ON sr.sale_id = s.id '
        '${hasRange ? 'WHERE substr(sr.date, 1, 10) >= ? AND substr(sr.date, 1, 10) <= ?' : ''}',
        hasRange ? [startDay, endDay] : const [],
      );
      return double.parse(
        ((res.first['ret_tax'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
      );
    } catch (_) {
      return 0.0;
    }
  }

  // Phase 7: Profit & Loss and Stock Valuation Reports
  Future<Map<String, dynamic>> getProfitAndLossReport({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final dfDay = DateFormat('yyyy-MM-dd');
    final startDay = startDate != null ? dfDay.format(startDate) : null;
    final endDay = endDate != null ? dfDay.format(endDate) : null;
    final hasRange = startDay != null && endDay != null;

    final salesArgs = hasRange ? [startDay, endDay] : const <dynamic>[];
    final salesDateClause = hasRange
        ? ' AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ?'
        : '';
    final joinedSalesDateClause = hasRange
        ? ' AND substr(s.created_at, 1, 10) >= ? AND substr(s.created_at, 1, 10) <= ?'
        : '';
    final dateColClause = hasRange
        ? ' WHERE substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?'
        : '';

    final salesRes = await db.rawQuery(
      "SELECT SUM(total_amount) as total_sales, SUM(COALESCE(tax_amount, 0)) as output_tax "
      "FROM sales WHERE deleted_at IS NULL AND sale_status = 'final'$salesDateClause",
      salesArgs,
    );
    final cogsRes = await db.rawQuery(
      "SELECT SUM((si.quantity + COALESCE(si.bonus_quantity, 0)) * (CASE WHEN si.unit_multiplier > 0 THEN si.unit_multiplier ELSE 1.0 END) * "
      "(CASE WHEN COALESCE(si.unit_cost_at_sale, 0) > 0 THEN si.unit_cost_at_sale ELSE COALESCE(p.purchase_price, 0) END)) as cogs "
      "FROM sale_items si "
      "JOIN sales s ON si.sale_id = s.id "
      "LEFT JOIN products p ON si.product_id = p.id "
      "WHERE s.deleted_at IS NULL AND s.sale_status = 'final'$joinedSalesDateClause",
      salesArgs,
    );
    final expWhere = hasRange
        ? ' WHERE deleted_at IS NULL AND substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?'
        : ' WHERE deleted_at IS NULL';
    final expRes = await db.rawQuery(
      "SELECT SUM(CASE WHEN COALESCE(is_refund, 0) = 1 THEN -amount ELSE amount END) as total_expenses "
      "FROM expenses$expWhere",
      salesArgs,
    );
    double saleReturnsTotal = 0.0;
    try {
      final retRes = await db.rawQuery(
        'SELECT SUM(total_amount) as total_ret FROM sale_returns$dateColClause',
        salesArgs,
      );
      saleReturnsTotal = (retRes.first['total_ret'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {}

    final grossSales =
        (salesRes.first['total_sales'] as num?)?.toDouble() ?? 0.0;
    final rawOutputTax =
        (salesRes.first['output_tax'] as num?)?.toDouble() ?? 0.0;
    final returnedTax = await _getReturnedOutputTax(
      startDay: startDay,
      endDay: endDay,
    );
    final outputTax = double.parse(
      (rawOutputTax - returnedTax).clamp(0.0, rawOutputTax).toStringAsFixed(2),
    );
    final netSalesExTax = double.parse(
      (grossSales - saleReturnsTotal - outputTax)
          .clamp(0.0, double.infinity)
          .toStringAsFixed(2),
    );
    final grossCogs = (cogsRes.first['cogs'] as num?)?.toDouble() ?? 0.0;
    final returnedCogs = await _getReturnedCogs(
      startDate: startDay,
      endDate: endDay,
    );
    final cogs = double.parse((grossCogs - returnedCogs)
        .clamp(0.0, double.infinity)
        .toStringAsFixed(2));
    final totalExpenses = double.parse(
        ((expRes.first['total_expenses'] as num?)?.toDouble() ?? 0.0)
            .toStringAsFixed(2));
    final shrinkage = await _getStockShrinkageSummary(
      startDay: startDay,
      endDay: endDay,
    );

    final grossProfit = double.parse((netSalesExTax - cogs).toStringAsFixed(2));
    final netProfit = double.parse(
      (grossProfit - totalExpenses - shrinkage.netLoss).toStringAsFixed(2),
    );

    return {
      'totalSales': netSalesExTax,
      'netSalesExTax': netSalesExTax,
      'grossSales': grossSales,
      'outputTax': outputTax,
      'totalSellReturn': saleReturnsTotal,
      'cogs': cogs,
      'grossProfit': grossProfit,
      'totalExpenses': totalExpenses,
      'stockAdjustmentLoss': shrinkage.netLoss,
      'recoveredAmount': shrinkage.recovered,
      'netProfit': netProfit,
    };
  }

  Future<Map<String, dynamic>> getStockValuationReport() async {
    final res = await db.rawQuery('''
      SELECT 
        COUNT(*) as total_items,
        COALESCE(SUM(CASE WHEN stock_quantity > 0 THEN stock_quantity ELSE 0 END), 0.0) as total_quantity,
        COALESCE(SUM(CASE WHEN stock_quantity > 0 THEN stock_quantity * purchase_price ELSE 0 END), 0.0) as stock_value_cost,
        COALESCE(SUM(CASE WHEN stock_quantity > 0 THEN stock_quantity * selling_price ELSE 0 END), 0.0) as stock_value_retail
      FROM products
      WHERE deleted_at IS NULL AND COALESCE(manage_stock, 1) != 0
    ''');

    final totalItems = (res.first['total_items'] as int?) ?? 0;
    final totalQuantity =
        (res.first['total_quantity'] as num?)?.toDouble() ?? 0.0;
    final stockValueCost =
        (res.first['stock_value_cost'] as num?)?.toDouble() ?? 0.0;
    final stockValueRetail =
        (res.first['stock_value_retail'] as num?)?.toDouble() ?? 0.0;
    final potentialProfit = stockValueRetail - stockValueCost;

    return {
      'totalItems': totalItems,
      'totalQuantity': totalQuantity,
      'stockValueCost': stockValueCost,
      'stockValueRetail': stockValueRetail,
      'potentialProfit': potentialProfit,
    };
  }

  /// Generates a comprehensive multi-dimensional enterprise business report
  Future<Map<String, dynamic>> getComprehensiveBusinessReport({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    String salesDateClause = '';
    String purchasesDateClause = '';
    String expensesDateClause = ' WHERE deleted_at IS NULL';
    final List<dynamic> salesArgs = [];
    final List<dynamic> purchasesArgs = [];
    final List<dynamic> expensesArgs = [];

    String? expStartDay;
    String? expEndDay;
    if (startDate != null && endDate != null) {
      expStartDay = DateFormat('yyyy-MM-dd').format(startDate);
      expEndDay = DateFormat('yyyy-MM-dd').format(endDate);

      salesDateClause =
          ' AND substr(s.created_at, 1, 10) >= ? AND substr(s.created_at, 1, 10) <= ?';
      purchasesDateClause =
          ' AND substr(p.created_at, 1, 10) >= ? AND substr(p.created_at, 1, 10) <= ?';
      expensesDateClause =
          ' WHERE deleted_at IS NULL AND substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?';

      salesArgs.addAll([expStartDay, expEndDay]);
      purchasesArgs.addAll([expStartDay, expEndDay]);
      expensesArgs.addAll([expStartDay, expEndDay]);
    }

    // 1. Sales Summary
    final salesRes = await db.rawQuery(
      "SELECT COUNT(*) as invoice_count, SUM(total_amount) as total_sales, SUM(paid_amount) as total_paid, SUM(MAX(total_amount - paid_amount, 0)) as total_due, SUM(tax_amount) as output_tax FROM sales s WHERE s.deleted_at IS NULL AND s.sale_status = 'final'$salesDateClause",
      salesArgs,
    );
    final invoiceCount = (salesRes.first['invoice_count'] as int?) ?? 0;
    final totalSales =
        (salesRes.first['total_sales'] as num?)?.toDouble() ?? 0.0;
    final totalPaidSales =
        (salesRes.first['total_paid'] as num?)?.toDouble() ?? 0.0;
    final totalDueSales =
        (salesRes.first['total_due'] as num?)?.toDouble() ?? 0.0;
    final outputTax = (salesRes.first['output_tax'] as num?)?.toDouble() ?? 0.0;

    // 2. COGS (prefer immutable unit_cost_at_sale snapshot, net of good-stock sale returns)
    final cogsRes = await db.rawQuery(
      "SELECT SUM((si.quantity + COALESCE(si.bonus_quantity, 0)) * (CASE WHEN si.unit_multiplier > 0 THEN si.unit_multiplier ELSE 1.0 END) * (CASE WHEN COALESCE(si.unit_cost_at_sale, 0) > 0 THEN si.unit_cost_at_sale ELSE COALESCE(p.purchase_price, 0) END)) as cogs FROM sale_items si JOIN sales s ON si.sale_id = s.id LEFT JOIN products p ON si.product_id = p.id WHERE s.deleted_at IS NULL AND s.sale_status = 'final'$salesDateClause",
      salesArgs,
    );
    final grossCogs = (cogsRes.first['cogs'] as num?)?.toDouble() ?? 0.0;
    double saleReturnsTotal = 0.0;
    try {
      final retRes = await db.rawQuery(
        expStartDay != null && expEndDay != null
            ? 'SELECT SUM(total_amount) as total_ret FROM sale_returns WHERE substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ?'
            : 'SELECT SUM(total_amount) as total_ret FROM sale_returns',
        expStartDay != null && expEndDay != null
            ? [expStartDay, expEndDay]
            : const [],
      );
      saleReturnsTotal = (retRes.first['total_ret'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {}
    final returnedCogs = await _getReturnedCogs(
      startDate: expStartDay,
      endDate: expEndDay,
    );
    final cogs = (grossCogs - returnedCogs).clamp(0.0, double.infinity);
    final returnedTax = await _getReturnedOutputTax(
      startDay: expStartDay,
      endDay: expEndDay,
    );
    final netOutputTax =
        (outputTax - returnedTax).clamp(0.0, outputTax).toDouble();
    final netSales =
        (totalSales - saleReturnsTotal).clamp(0.0, double.infinity);
    final netSalesExTax = (netSales - netOutputTax).clamp(0.0, double.infinity);
    final grossProfit = netSalesExTax - cogs;

    // 3. Purchases Summary & Real Input Tax (exclude unconverted/converted PO headers, include received & partial, net of purchase_returns)
    final purchasesRes = await db.rawQuery(
      "SELECT COUNT(*) as po_count, SUM(total_amount) as total_purchases, SUM(paid_amount) as total_paid, SUM(MAX(total_amount - paid_amount, 0)) as total_due, SUM(tax_amount) as input_tax FROM purchases p WHERE p.deleted_at IS NULL AND COALESCE(p.is_purchase_order, 0) = 0 AND p.status IN ('received', 'partial')$purchasesDateClause",
      purchasesArgs,
    );
    final poCount = (purchasesRes.first['po_count'] as int?) ?? 0;
    final grossPurchases =
        (purchasesRes.first['total_purchases'] as num?)?.toDouble() ?? 0.0;
    final totalPaidPurchases =
        (purchasesRes.first['total_paid'] as num?)?.toDouble() ?? 0.0;
    final totalDuePurchases =
        (purchasesRes.first['total_due'] as num?)?.toDouble() ?? 0.0;
    final grossInputTax =
        (purchasesRes.first['input_tax'] as num?)?.toDouble() ?? 0.0;
    double purchaseReturnsTotal = 0.0;
    double returnedInputTax = 0.0;
    try {
      final prRes = await db.rawQuery(
        expStartDay != null && expEndDay != null
            ? 'SELECT COALESCE(SUM(pr.total_amount), 0.0) as total_pr, '
                'COALESCE(SUM(CASE WHEN COALESCE(p.total_amount, 0) > 0 '
                'THEN pr.total_amount * (COALESCE(p.tax_amount, 0) / p.total_amount) ELSE 0 END), 0.0) as pr_tax '
                'FROM purchase_returns pr LEFT JOIN purchases p ON pr.purchase_id = p.id '
                'WHERE substr(pr.date, 1, 10) >= ? AND substr(pr.date, 1, 10) <= ?'
            : 'SELECT COALESCE(SUM(pr.total_amount), 0.0) as total_pr, '
                'COALESCE(SUM(CASE WHEN COALESCE(p.total_amount, 0) > 0 '
                'THEN pr.total_amount * (COALESCE(p.tax_amount, 0) / p.total_amount) ELSE 0 END), 0.0) as pr_tax '
                'FROM purchase_returns pr LEFT JOIN purchases p ON pr.purchase_id = p.id',
        expStartDay != null && expEndDay != null
            ? [expStartDay, expEndDay]
            : const [],
      );
      purchaseReturnsTotal =
          (prRes.first['total_pr'] as num?)?.toDouble() ?? 0.0;
      returnedInputTax = (prRes.first['pr_tax'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {}
    final totalPurchases = (grossPurchases - purchaseReturnsTotal)
        .clamp(0.0, double.infinity)
        .toDouble();
    final inputTax =
        (grossInputTax - returnedInputTax).clamp(0.0, grossInputTax).toDouble();

    // 4. Expenses Summary & Breakdown (subtracting expense refunds)
    final expRes = await db.rawQuery(
      "SELECT SUM(CASE WHEN COALESCE(is_refund, 0) = 1 THEN -amount ELSE amount END) as total_expenses FROM expenses$expensesDateClause",
      expensesArgs,
    );
    final totalExpenses =
        (expRes.first['total_expenses'] as num?)?.toDouble() ?? 0.0;

    final expCatRows = await db.rawQuery(
      "SELECT category, SUM(CASE WHEN COALESCE(is_refund, 0) = 1 THEN -amount ELSE amount END) as cat_total, COUNT(*) as cat_count FROM expenses$expensesDateClause GROUP BY category ORDER BY cat_total DESC",
      expensesArgs,
    );
    final expenseCategories = expCatRows
        .map((r) => {
              'category': r['category'] as String? ?? 'General Expense',
              'amount': (r['cat_total'] as num?)?.toDouble() ?? 0.0,
              'count': (r['cat_count'] as int?) ?? 0,
            })
        .toList();

    // 5. Stock Adjustments Net Shrinkage Loss (date-filtered)
    final shrinkage = await _getStockShrinkageSummary(
      startDay: expStartDay,
      endDay: expEndDay,
    );
    final recoveredAmount = shrinkage.recovered;

    final netProfit = grossProfit - totalExpenses - shrinkage.netLoss;
    final netTaxPayable = netOutputTax - inputTax;

    // 6. Top 50 Best-Selling / Trending Products (in base units)
    final topProductsRes = await db.rawQuery(
      "SELECT COALESCE(si.product_id, p.id, 0) as product_id, si.product_name, p.sku, SUM(si.quantity * (CASE WHEN si.unit_multiplier > 0 THEN si.unit_multiplier ELSE 1.0 END)) as total_qty, SUM(si.subtotal) as total_rev FROM sale_items si JOIN sales s ON si.sale_id = s.id LEFT JOIN products p ON si.product_id = p.id WHERE s.deleted_at IS NULL AND s.sale_status = 'final'$salesDateClause GROUP BY si.product_id, si.product_name, p.sku ORDER BY total_qty DESC LIMIT 50",
      salesArgs,
    );
    final topSellingProducts = topProductsRes
        .map((r) => {
              'productId': (r['product_id'] as num?)?.toInt() ?? 0,
              'name': r['product_name'] as String? ?? 'Product',
              'sku': r['sku'] as String? ?? '-',
              'quantity': (r['total_qty'] as num?)?.toDouble() ?? 0.0,
              'revenue': (r['total_rev'] as num?)?.toDouble() ?? 0.0,
            })
        .toList();

    // 7. Customer Receivables & Top Debtors (Top 50)
    final custDuesRes = await db.rawQuery(
        "SELECT SUM(balance) as total_ar FROM contacts WHERE deleted_at IS NULL AND type = 'customer' AND balance > 0");
    final totalCustomerDue =
        (custDuesRes.first['total_ar'] as num?)?.toDouble() ?? 0.0;

    final topDebtorsRes = await db.rawQuery(
        "SELECT id, name, phone, balance FROM contacts WHERE deleted_at IS NULL AND type = 'customer' AND balance > 0 ORDER BY balance DESC LIMIT 50");
    final topDebtors = topDebtorsRes
        .map((r) => {
              'id': (r['id'] as num?)?.toInt() ?? 0,
              'name': r['name'] as String? ?? 'Customer',
              'phone': r['phone'] as String? ?? '-',
              'balance': (r['balance'] as num?)?.toDouble() ?? 0.0,
            })
        .toList();

    // 8. Supplier Payables & Top Creditors (Top 50)
    final suppDuesRes = await db.rawQuery(
        "SELECT SUM(balance) as total_ap FROM contacts WHERE deleted_at IS NULL AND type = 'supplier' AND balance > 0");
    final totalSupplierPayable =
        (suppDuesRes.first['total_ap'] as num?)?.toDouble() ?? 0.0;

    final topCreditorsRes = await db.rawQuery(
        "SELECT id, name, phone, balance FROM contacts WHERE deleted_at IS NULL AND type = 'supplier' AND balance > 0 ORDER BY balance DESC LIMIT 50");
    final topCreditors = topCreditorsRes
        .map((r) => {
              'id': (r['id'] as num?)?.toInt() ?? 0,
              'name': r['name'] as String? ?? 'Supplier',
              'phone': r['phone'] as String? ?? '-',
              'balance': (r['balance'] as num?)?.toDouble() ?? 0.0,
            })
        .toList();

    // 9. Stock Valuation
    final stockValuation = await getStockValuationReport();

    return {
      'invoiceCount': invoiceCount,
      'totalSales': netSales,
      'netSalesExTax': netSalesExTax,
      'grossSales': totalSales,
      'totalSellReturn': saleReturnsTotal,
      'totalPaidSales': totalPaidSales,
      'totalDueSales': totalDueSales,
      'outputTax': outputTax,
      'returnedOutputTax': returnedTax,
      'netOutputTax': netOutputTax,
      'cogs': cogs,
      'grossProfit': grossProfit,
      'poCount': poCount,
      'grossPurchases': grossPurchases,
      'totalPurchaseReturn': purchaseReturnsTotal,
      'totalPurchases': totalPurchases,
      'totalPaidPurchases': totalPaidPurchases,
      'totalDuePurchases': totalDuePurchases,
      'inputTax': inputTax,
      'netTaxPayable': netTaxPayable,
      'totalExpenses': totalExpenses,
      'stockAdjustmentLoss': shrinkage.netLoss,
      'recoveredAmount': recoveredAmount,
      'netProfit': netProfit,
      'expenseCategories': expenseCategories,
      'topSellingProducts': topSellingProducts,
      'totalCustomerDue': totalCustomerDue,
      'topDebtors': topDebtors,
      'totalSupplierPayable': totalSupplierPayable,
      'topCreditors': topCreditors,
      'stockValuation': stockValuation,
    };
  }

  // Dead Stock & Expiring Products
  Future<List<Product>> getDeadStockProducts({int daysThreshold = 30}) async {
    final cutoffStr = DateFormat('yyyy-MM-dd')
        .format(DateTime.now().subtract(Duration(days: daysThreshold)));
    const query = '''
      SELECT p.* FROM products p
      WHERE p.deleted_at IS NULL
      AND p.stock_quantity > 0
      AND COALESCE(p.manage_stock, 1) != 0
      AND NOT EXISTS (
        SELECT 1 FROM sale_items si
        JOIN sales s ON si.sale_id = s.id
        WHERE si.product_id = p.id
          AND s.deleted_at IS NULL
          AND s.sale_status = 'final'
          AND substr(s.created_at, 1, 10) >= ?
      )
      ORDER BY p.stock_quantity DESC
    ''';
    final rows = await db.rawQuery(query, [cutoffStr]);
    return rows.map((e) => Product.fromMap(e)).toList();
  }

  Future<List<Product>> getExpiringProducts({int monthsAhead = 6}) async {
    final all = await dbService.productRepo.getProducts();
    final now = DateTime.now();
    final targetLimit = DateTime(now.year, now.month + monthsAhead, now.day);

    final expiring = <Product>[];
    for (final p in all) {
      if (p.expiryDate != null && p.expiryDate!.trim().isNotEmpty) {
        final expDate = parseExpiryDate(p.expiryDate);
        if (expDate != null && expDate.isBefore(targetLimit)) {
          expiring.add(p);
        }
      }
    }
    return expiring;
  }

  Future<List<Map<String, dynamic>>> getDailySalesTrend({
    int days = 7,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final anchorEnd = endDate ?? DateTime.now();
    final effectiveDays = (startDate != null && endDate != null)
        ? (endDate.difference(startDate).inDays + 1).clamp(1, 365)
        : days;
    final List<Map<String, dynamic>> results = [];

    final df = DateFormat('yyyy-MM-dd');
    final rangeStart = anchorEnd.subtract(Duration(days: effectiveDays - 1));
    final startStr = df.format(rangeStart);
    final endStr = df.format(anchorEnd);

    final rows = await db.rawQuery('''
      SELECT 
        substr(created_at, 1, 10) as date_str,
        COUNT(*) as order_count,
        SUM(total_amount) as total_revenue
      FROM sales
      WHERE sale_status = 'final'
        AND deleted_at IS NULL
        AND substr(created_at, 1, 10) >= ?
        AND substr(created_at, 1, 10) <= ?
      GROUP BY substr(created_at, 1, 10)
    ''', [startStr, endStr]);

    final Map<String, Map<String, dynamic>> byDate = {};
    for (final r in rows) {
      final d = r['date_str'] as String?;
      if (d != null) byDate[d] = r;
    }

    for (int i = effectiveDays - 1; i >= 0; i--) {
      final day = anchorEnd.subtract(Duration(days: i));
      final key = df.format(day);
      if (byDate.containsKey(key)) {
        results.add({
          'date': key,
          'dayLabel': DateFormat('E d').format(day),
          'orderCount': (byDate[key]!['order_count'] as int?) ?? 0,
          'revenue': (byDate[key]!['total_revenue'] as num?)?.toDouble() ?? 0.0,
        });
      } else {
        results.add({
          'date': key,
          'dayLabel': DateFormat('E d').format(day),
          'orderCount': 0,
          'revenue': 0.0,
        });
      }
    }

    return results;
  }

  Future<Map<String, double>> getPaymentMethodBreakdown({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final args = <dynamic>[];
    String dateClause = '';
    if (startDate != null && endDate != null) {
      final dfDay = DateFormat('yyyy-MM-dd');
      dateClause =
          ' AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ?';
      args.addAll([
        dfDay.format(startDate),
        dfDay.format(endDate),
      ]);
    }
    final rows = await db.rawQuery('''
      SELECT 
        payment_method,
        SUM(total_amount) as total_amount
      FROM sales
      WHERE deleted_at IS NULL AND sale_status = 'final'$dateClause
      GROUP BY payment_method
    ''', args);

    final Map<String, double> result = {};
    for (final r in rows) {
      final rawMethod = (r['payment_method'] as String?)?.trim();
      final method = (rawMethod != null && rawMethod.isNotEmpty)
          ? rawMethod.toUpperCase()
          : 'CASH';
      final total = (r['total_amount'] as num?)?.toDouble() ?? 0.0;
      result[method] = (result[method] ?? 0.0) + total;
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> getTopSellingProducts({
    int limit = 5,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final args = <dynamic>[];
    String dateClause = '';
    if (startDate != null && endDate != null) {
      final dfDay = DateFormat('yyyy-MM-dd');
      dateClause =
          ' AND substr(s.created_at, 1, 10) >= ? AND substr(s.created_at, 1, 10) <= ?';
      args.addAll([
        dfDay.format(startDate),
        dfDay.format(endDate),
      ]);
    }
    args.add(limit);

    final rows = await db.rawQuery('''
      SELECT 
        si.product_name,
        SUM(si.quantity * (CASE WHEN si.unit_multiplier > 0 THEN si.unit_multiplier ELSE 1.0 END)) as total_qty,
        SUM(si.subtotal) as total_revenue
      FROM sale_items si
      JOIN sales s ON si.sale_id = s.id
      WHERE s.deleted_at IS NULL AND s.sale_status = 'final'$dateClause
      GROUP BY si.product_id, si.product_name
      ORDER BY total_qty DESC
      LIMIT ?
    ''', args);

    return rows
        .map((r) => {
              'name': (r['product_name'] as String?) ?? 'Unknown Item',
              'qty': (r['total_qty'] as num?)?.toDouble() ?? 0.0,
              'revenue': (r['total_revenue'] as num?)?.toDouble() ?? 0.0,
            })
        .toList();
  }

  Future<Map<String, dynamic>> getTodaySalesMetrics() async {
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final res = await db.rawQuery('''
      SELECT 
        COUNT(*) as today_orders,
        SUM(total_amount) as today_sales,
        SUM(paid_amount) as today_cash
      FROM sales
      WHERE deleted_at IS NULL AND sale_status = 'final' AND substr(created_at, 1, 10) = ?
    ''', [todayStr]);

    final orders = (res.first['today_orders'] as int?) ?? 0;
    final sales = (res.first['today_sales'] as num?)?.toDouble() ?? 0.0;
    final cash = (res.first['today_cash'] as num?)?.toDouble() ?? 0.0;

    return {
      'todayOrders': orders,
      'todaySales': sales,
      'todayCash': cash,
    };
  }

  /// Tracks quotation conversion funnel metrics (Step 3.4).
  Future<Map<String, dynamic>> getQuotationConversionStats({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    String whereClause = "deleted_at IS NULL AND sale_status = 'quotation'";
    final List<dynamic> whereArgs = [];
    if (startDate != null && endDate != null) {
      final dfDay = DateFormat('yyyy-MM-dd');
      whereClause +=
          ' AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ?';
      whereArgs.addAll([dfDay.format(startDate), dfDay.format(endDate)]);
    }
    final rows = await db.query(
      'sales',
      columns: ['id', 'total_amount', 'converted_to_sale_id'],
      where: whereClause,
      whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
    );
    int convertedCount = 0;
    double quotedTotal = 0.0;
    double convertedTotal = 0.0;
    for (final r in rows) {
      final total = (r['total_amount'] as num?)?.toDouble() ?? 0.0;
      quotedTotal += total;
      final linkedSaleId = (r['converted_to_sale_id'] as num?)?.toInt();
      if (linkedSaleId != null && linkedSaleId > 0) {
        convertedCount++;
        convertedTotal += total;
      }
    }
    final totalQuotations = rows.length;
    final pendingQuotations = totalQuotations - convertedCount;
    final conversionRate =
        totalQuotations > 0 ? (convertedCount / totalQuotations) * 100.0 : 0.0;
    return {
      'totalQuotations': totalQuotations,
      'convertedQuotations': convertedCount,
      'pendingQuotations': pendingQuotations,
      'conversionRate': conversionRate,
      'quotedTotal': quotedTotal,
      'convertedTotal': convertedTotal,
    };
  }

  /// Modern POS Cashier & Daily Collection Handover Report.
  /// Aggregates per-cashier sales, payment-method collections, Khata recoveries,
  /// cash refunds, cash expenses, and exact Net Cash Handover to Owner, plus
  /// itemized finalized invoices for audit & printing.
  Future<Map<String, dynamic>> getCashierDailyCollectionReport({
    DateTime? startDate,
    DateTime? endDate,
    String? cashierName,
    List<String>? cashierAliases,
  }) async {
    final dfDay = DateFormat('yyyy-MM-dd');
    final startDay = startDate != null ? dfDay.format(startDate) : null;
    final endDay = endDate != null ? dfDay.format(endDate) : null;
    final hasRange = startDay != null && endDay != null;
    final rangeArgs = hasRange ? [startDay, endDay] : const <dynamic>[];

    final byCashier = <String, Map<String, dynamic>>{};
    Map<String, dynamic> bucketFor(String rawName) {
      final clean = rawName.trim().isEmpty ? 'Cashier' : rawName.trim();
      final key = clean.toLowerCase();
      return byCashier.putIfAbsent(
          key,
          () => {
                'cashierName': clean,
                'invoiceCount': 0,
                'grossSales': 0.0,
                'creditDue': 0.0,
                'cashSales': 0.0,
                'cardSales': 0.0,
                'bankOtherSales': 0.0,
                'khataCashCollected': 0.0,
                'khataBankCollected': 0.0,
                'cashRefunds': 0.0,
                'otherRefunds': 0.0,
                'cashExpenses': 0.0,
              });
    }

    // 1. Final Sales volume & dues per cashier
    final salesRows = await db.rawQuery(
      "SELECT COALESCE(NULLIF(TRIM(user_name), ''), 'Cashier') AS cashier, "
      "COUNT(*) AS cnt, "
      "COALESCE(SUM(total_amount), 0.0) AS gross_sales, "
      "COALESCE(SUM(MAX(total_amount - paid_amount, 0)), 0.0) AS credit_due "
      "FROM sales "
      "WHERE deleted_at IS NULL AND sale_status = 'final' "
      "${hasRange ? 'AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ? ' : ''}"
      "GROUP BY LOWER(COALESCE(NULLIF(TRIM(user_name), ''), 'Cashier'))",
      rangeArgs,
    );
    for (final r in salesRows) {
      final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
      b['invoiceCount'] =
          (b['invoiceCount'] as int) + ((r['cnt'] as num?)?.toInt() ?? 0);
      b['grossSales'] = (b['grossSales'] as double) +
          ((r['gross_sales'] as num?)?.toDouble() ?? 0.0);
      b['creditDue'] = (b['creditDue'] as double) +
          ((r['credit_due'] as num?)?.toDouble() ?? 0.0);
    }

    // 1b. Split-accurate Sale Payment Collections from payment_transactions (excluding pending/bounced/cancelled cheques)
    final saleTxnRows = await db.rawQuery(
      "SELECT COALESCE(NULLIF(TRIM(pt.created_by), ''), NULLIF(TRIM(s.user_name), ''), 'Cashier') AS cashier, "
      "COALESCE(SUM(CASE WHEN LOWER(pt.payment_method) = 'cash' THEN pt.amount ELSE 0 END), 0.0) AS cash_paid, "
      "COALESCE(SUM(CASE WHEN LOWER(pt.payment_method) = 'card' THEN pt.amount ELSE 0 END), 0.0) AS card_paid, "
      "COALESCE(SUM(CASE WHEN LOWER(pt.payment_method) NOT IN ('cash', 'card') THEN pt.amount ELSE 0 END), 0.0) AS other_paid "
      "FROM payment_transactions pt "
      "JOIN sales s ON pt.parent_id = s.id "
      "WHERE pt.transaction_type = 'sale' "
      "AND s.deleted_at IS NULL AND s.sale_status = 'final' "
      "AND LOWER(COALESCE(pt.cheque_status, '')) NOT IN ('pending', 'bounced', 'cancelled') "
      "${hasRange ? 'AND substr(pt.transaction_date, 1, 10) >= ? AND substr(pt.transaction_date, 1, 10) <= ? ' : ''}"
      "GROUP BY LOWER(COALESCE(NULLIF(TRIM(pt.created_by), ''), NULLIF(TRIM(s.user_name), ''), 'Cashier'))",
      rangeArgs,
    );
    for (final r in saleTxnRows) {
      final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
      b['cashSales'] = (b['cashSales'] as double) +
          ((r['cash_paid'] as num?)?.toDouble() ?? 0.0);
      b['cardSales'] = (b['cardSales'] as double) +
          ((r['card_paid'] as num?)?.toDouble() ?? 0.0);
      b['bankOtherSales'] = (b['bankOtherSales'] as double) +
          ((r['other_paid'] as num?)?.toDouble() ?? 0.0);
    }

    // Fallback for legacy sales without payment_transactions rows
    final legacySaleRows = await db.rawQuery(
      "SELECT COALESCE(NULLIF(TRIM(s.user_name), ''), 'Cashier') AS cashier, "
      "COALESCE(SUM(CASE WHEN LOWER(s.payment_method) = 'cash' THEN s.paid_amount ELSE 0 END), 0.0) AS cash_paid, "
      "COALESCE(SUM(CASE WHEN LOWER(s.payment_method) = 'card' THEN s.paid_amount ELSE 0 END), 0.0) AS card_paid, "
      "COALESCE(SUM(CASE WHEN LOWER(s.payment_method) NOT IN ('cash', 'card', 'cheque') THEN s.paid_amount ELSE 0 END), 0.0) AS other_paid "
      "FROM sales s "
      "WHERE s.deleted_at IS NULL AND s.sale_status = 'final' AND s.paid_amount > 0 "
      "AND NOT EXISTS (SELECT 1 FROM payment_transactions pt WHERE pt.transaction_type = 'sale' AND pt.parent_id = s.id) "
      "${hasRange ? 'AND substr(s.created_at, 1, 10) >= ? AND substr(s.created_at, 1, 10) <= ? ' : ''}"
      "GROUP BY LOWER(COALESCE(NULLIF(TRIM(s.user_name), ''), 'Cashier'))",
      rangeArgs,
    );
    for (final r in legacySaleRows) {
      final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
      b['cashSales'] = (b['cashSales'] as double) +
          ((r['cash_paid'] as num?)?.toDouble() ?? 0.0);
      b['cardSales'] = (b['cardSales'] as double) +
          ((r['card_paid'] as num?)?.toDouble() ?? 0.0);
      b['bankOtherSales'] = (b['bankOtherSales'] as double) +
          ((r['other_paid'] as num?)?.toDouble() ?? 0.0);
    }

    // 2. Customer Khata / Due Collections per cashier (exclude uncleared/bounced cheques)
    try {
      final khataRows = await db.rawQuery(
        "SELECT COALESCE(NULLIF(TRIM(created_by), ''), 'Cashier') AS cashier, "
        "COALESCE(SUM(CASE WHEN LOWER(payment_method) = 'cash' THEN amount ELSE 0 END), 0.0) AS khata_cash, "
        "COALESCE(SUM(CASE WHEN LOWER(payment_method) != 'cash' THEN amount ELSE 0 END), 0.0) AS khata_bank "
        "FROM payment_transactions "
        "WHERE transaction_type IN ('customer_payment', 'contact_payment') "
        "AND LOWER(COALESCE(cheque_status, '')) NOT IN ('pending', 'bounced', 'cancelled') "
        "${hasRange ? 'AND substr(transaction_date, 1, 10) >= ? AND substr(transaction_date, 1, 10) <= ? ' : ''}"
        "GROUP BY LOWER(COALESCE(NULLIF(TRIM(created_by), ''), 'Cashier'))",
        rangeArgs,
      );
      for (final r in khataRows) {
        final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
        b['khataCashCollected'] = (b['khataCashCollected'] as double) +
            ((r['khata_cash'] as num?)?.toDouble() ?? 0.0);
        b['khataBankCollected'] = (b['khataBankCollected'] as double) +
            ((r['khata_bank'] as num?)?.toDouble() ?? 0.0);
      }
    } catch (_) {}

    // 3. Sale Returns / Refunds per cashier
    try {
      final retRows = await db.rawQuery(
        "SELECT COALESCE(NULLIF(TRIM(created_by), ''), 'Cashier') AS cashier, "
        "COALESCE(SUM(CASE WHEN LOWER(refund_method) = 'cash' THEN refund_amount ELSE 0 END), 0.0) AS cash_ref, "
        "COALESCE(SUM(CASE WHEN LOWER(refund_method) NOT IN ('cash', 'cheque') THEN refund_amount ELSE 0 END), 0.0) AS other_ref "
        "FROM sale_returns "
        "${hasRange ? 'WHERE substr(date, 1, 10) >= ? AND substr(date, 1, 10) <= ? ' : ''}"
        "GROUP BY LOWER(COALESCE(NULLIF(TRIM(created_by), ''), 'Cashier'))",
        rangeArgs,
      );
      for (final r in retRows) {
        final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
        b['cashRefunds'] = (b['cashRefunds'] as double) +
            ((r['cash_ref'] as num?)?.toDouble() ?? 0.0);
        b['otherRefunds'] = (b['otherRefunds'] as double) +
            ((r['other_ref'] as num?)?.toDouble() ?? 0.0);
      }
    } catch (_) {}

    // 4. Cash Expenses per cashier (attribute to active register cashier -> operator created_by -> expense_for_user)
    try {
      final expTxnRows = await db.rawQuery(
        "SELECT COALESCE(NULLIF(TRIM(cr.cashier_name), ''), NULLIF(TRIM(pt.created_by), ''), NULLIF(TRIM(e.expense_for_user), ''), 'Cashier') AS cashier, "
        "COALESCE(SUM(CASE WHEN pt.transaction_type = 'expense_refund' THEN -pt.amount ELSE pt.amount END), 0.0) AS cash_exp "
        "FROM payment_transactions pt "
        "LEFT JOIN expenses e ON pt.parent_id = e.id "
        "LEFT JOIN cash_registers cr ON cr.id = COALESCE(pt.cash_register_id, e.cash_register_id) "
        "WHERE pt.transaction_type IN ('expense', 'expense_refund') "
        "AND LOWER(pt.payment_method) = 'cash' "
        "AND (e.id IS NULL OR e.deleted_at IS NULL) "
        "AND LOWER(COALESCE(pt.cheque_status, '')) NOT IN ('pending', 'bounced', 'cancelled') "
        "${hasRange ? 'AND substr(pt.transaction_date, 1, 10) >= ? AND substr(pt.transaction_date, 1, 10) <= ? ' : ''}"
        "GROUP BY LOWER(COALESCE(NULLIF(TRIM(cr.cashier_name), ''), NULLIF(TRIM(pt.created_by), ''), NULLIF(TRIM(e.expense_for_user), ''), 'Cashier'))",
        rangeArgs,
      );
      for (final r in expTxnRows) {
        final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
        b['cashExpenses'] = (b['cashExpenses'] as double) +
            ((r['cash_exp'] as num?)?.toDouble() ?? 0.0);
      }
      final legacyExpRows = await db.rawQuery(
        "SELECT COALESCE(NULLIF(TRIM(cr.cashier_name), ''), NULLIF(TRIM(e.expense_for_user), ''), 'Cashier') AS cashier, "
        "COALESCE(SUM(CASE WHEN COALESCE(e.is_refund, 0) = 1 THEN -COALESCE(e.paid_amount, e.amount) ELSE COALESCE(e.paid_amount, e.amount) END), 0.0) AS cash_exp "
        "FROM expenses e "
        "LEFT JOIN cash_registers cr ON cr.id = e.cash_register_id "
        "WHERE e.deleted_at IS NULL AND LOWER(e.payment_method) = 'cash' "
        "AND NOT EXISTS (SELECT 1 FROM payment_transactions pt WHERE pt.transaction_type IN ('expense', 'expense_refund') AND pt.parent_id = e.id) "
        "${hasRange ? 'AND substr(e.date, 1, 10) >= ? AND substr(e.date, 1, 10) <= ? ' : ''}"
        "GROUP BY LOWER(COALESCE(NULLIF(TRIM(cr.cashier_name), ''), NULLIF(TRIM(e.expense_for_user), ''), 'Cashier'))",
        rangeArgs,
      );
      for (final r in legacyExpRows) {
        final b = bucketFor((r['cashier'] as String?) ?? 'Cashier');
        b['cashExpenses'] = (b['cashExpenses'] as double) +
            ((r['cash_exp'] as num?)?.toDouble() ?? 0.0);
      }
    } catch (_) {}

    final sortedEntries = byCashier.entries.toList()
      ..sort((a, b) => (a.value['cashierName'] as String)
          .toLowerCase()
          .compareTo((b.value['cashierName'] as String).toLowerCase()));
    final allNames =
        sortedEntries.map((e) => e.value['cashierName'] as String).toList();

    final filterClean = cashierName?.trim().toLowerCase() ?? '';
    final aliasSet = (cashierAliases ?? const <String>[])
        .map((a) => a.trim().toLowerCase())
        .where((a) => a.isNotEmpty)
        .toSet();

    bool matchesCashierName(String candidate) {
      final norm = candidate.trim().toLowerCase();
      if (aliasSet.isNotEmpty) return aliasSet.contains(norm);
      if (filterClean.isNotEmpty && filterClean != 'all') {
        return norm == filterClean;
      }
      return true;
    }

    final rows = <Map<String, dynamic>>[];
    int sumInvoices = 0;
    double sumGross = 0.0, sumDue = 0.0, sumCashSales = 0.0, sumCardBank = 0.0;
    double sumKhataCash = 0.0,
        sumKhataBank = 0.0,
        sumCashRef = 0.0,
        sumCashExp = 0.0;
    double sumTotalCollection = 0.0, sumNetCashHandover = 0.0;

    for (final entry in sortedEntries) {
      final b = entry.value;
      final displayName = b['cashierName'] as String;
      if (!matchesCashierName(displayName)) {
        continue;
      }
      final cashSales = b['cashSales'] as double;
      final cardSales = b['cardSales'] as double;
      final bankOther = b['bankOtherSales'] as double;
      final khataCash = b['khataCashCollected'] as double;
      final khataBank = b['khataBankCollected'] as double;
      final cashRef = b['cashRefunds'] as double;
      final cashExp = b['cashExpenses'] as double;

      final totalCol = double.parse(
        (cashSales + cardSales + bankOther + khataCash + khataBank)
            .toStringAsFixed(2),
      );
      final netCash = double.parse(
        (cashSales + khataCash - cashRef - cashExp).toStringAsFixed(2),
      );
      b['totalCollection'] = totalCol;
      b['netCashHandover'] = netCash;
      rows.add(b);

      sumInvoices += b['invoiceCount'] as int;
      sumGross += b['grossSales'] as double;
      sumDue += b['creditDue'] as double;
      sumCashSales += cashSales;
      sumCardBank += cardSales + bankOther;
      sumKhataCash += khataCash;
      sumKhataBank += khataBank;
      sumCashRef += cashRef;
      sumCashExp += cashExp;
      sumTotalCollection += totalCol;
      sumNetCashHandover += netCash;
    }

    // 5. Itemized Finalized Invoices for the selected period & cashier(s)
    final invoices = <Map<String, dynamic>>[];
    try {
      final rawInvoices = await db.rawQuery(
        "SELECT id, invoice_no, customer_name, total_amount, paid_amount, payment_method, created_at, "
        "COALESCE(NULLIF(TRIM(user_name), ''), 'Cashier') AS cashier_name "
        "FROM sales "
        "WHERE deleted_at IS NULL AND sale_status = 'final' "
        "${hasRange ? 'AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ? ' : ''}"
        "ORDER BY id DESC LIMIT 500",
        rangeArgs,
      );
      for (final inv in rawInvoices) {
        final cName = (inv['cashier_name'] as String?) ?? 'Cashier';
        if (!matchesCashierName(cName)) continue;
        final totalAmt = (inv['total_amount'] as num?)?.toDouble() ?? 0.0;
        final paidAmt = (inv['paid_amount'] as num?)?.toDouble() ?? 0.0;
        final dueAmt = (totalAmt - paidAmt) > 0 ? (totalAmt - paidAmt) : 0.0;
        invoices.add({
          'id': inv['id'],
          'invoice_no': inv['invoice_no'] ?? '',
          'customer_name': inv['customer_name'] ?? 'Walk-in Customer',
          'cashier_name': cName,
          'payment_method': inv['payment_method'] ?? 'cash',
          'total_amount': totalAmt,
          'paid_amount': paidAmt,
          'due_amount': dueAmt,
          'created_at': inv['created_at'] ?? '',
        });
      }
    } catch (_) {}

    return {
      'cashiers': rows,
      'cashierNames': allNames,
      'invoices': invoices,
      'summary': {
        'invoiceCount': sumInvoices,
        'grossSales': double.parse(sumGross.toStringAsFixed(2)),
        'creditDue': double.parse(sumDue.toStringAsFixed(2)),
        'cashSales': double.parse(sumCashSales.toStringAsFixed(2)),
        'cardBankSales': double.parse(sumCardBank.toStringAsFixed(2)),
        'khataCashCollected': double.parse(sumKhataCash.toStringAsFixed(2)),
        'khataBankCollected': double.parse(sumKhataBank.toStringAsFixed(2)),
        'cashRefunds': double.parse(sumCashRef.toStringAsFixed(2)),
        'cashExpenses': double.parse(sumCashExp.toStringAsFixed(2)),
        'totalCollection': double.parse(sumTotalCollection.toStringAsFixed(2)),
        'netCashHandover': double.parse(sumNetCashHandover.toStringAsFixed(2)),
      },
    };
  }

  /// Self-service daily sales & cash handover report strictly scoped to a single
  /// cashier (safe for users without company-wide `report.view` permission).
  Future<Map<String, dynamic>> getMyDailySalesReport({
    required List<String> cashierAliases,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final cleanAliases =
        cashierAliases.map((a) => a.trim()).where((a) => a.isNotEmpty).toList();
    if (cleanAliases.isEmpty) {
      return {
        'cashiers': const <Map<String, dynamic>>[],
        'cashierNames': const <String>[],
        'invoices': const <Map<String, dynamic>>[],
        'summary': const {
          'invoiceCount': 0,
          'grossSales': 0.0,
          'creditDue': 0.0,
          'cashSales': 0.0,
          'cardBankSales': 0.0,
          'khataCashCollected': 0.0,
          'khataBankCollected': 0.0,
          'cashRefunds': 0.0,
          'cashExpenses': 0.0,
          'totalCollection': 0.0,
          'netCashHandover': 0.0,
        },
      };
    }
    return getCashierDailyCollectionReport(
      startDate: startDate,
      endDate: endDate,
      cashierAliases: cleanAliases,
    );
  }
}
