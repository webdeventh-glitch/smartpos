import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';

class AnnualClosingScreen extends StatefulWidget {
  final BusinessSettings settings;

  const AnnualClosingScreen({super.key, required this.settings});

  @override
  State<AnnualClosingScreen> createState() => _AnnualClosingScreenState();
}

class _AnnualClosingScreenState extends State<AnnualClosingScreen> {
  final ScrollController _hScrollController = ScrollController();
  List<FinancialYear> _closedYears = [];
  bool _loading = true;

  // Current Year Audit Preview
  double _currSales = 0.0;
  double _currPurchases = 0.0;
  double _currExpenses = 0.0;
  double _currNetProfit = 0.0;
  double _currStockVal = 0.0;
  double _currReceivables = 0.0;
  double _currPayables = 0.0;
  int _ordersCount = 0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _hScrollController.dispose();
    super.dispose();
  }

  DateTime _resolveFiscalStartDate(String raw) {
    final clean = raw.trim();
    final iso = DateTime.tryParse(clean);
    if (iso != null) return DateTime(iso.year, iso.month, iso.day);
    final slashParts = clean.split('/');
    if (slashParts.length == 3) {
      final d = int.tryParse(slashParts[0]);
      final m = int.tryParse(slashParts[1]);
      final y = int.tryParse(slashParts[2]);
      if (d != null && m != null && y != null && y >= 1970) {
        return DateTime(y, m, d);
      }
    }
    return widget.settings.fiscalYearStartDate();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final db = await DatabaseService.initialize();
    final years = await db.getFinancialYears();
    final fyStartDate = _resolveFiscalStartDate(widget.settings.startDate);
    final fyStartDay = DateFormat('yyyy-MM-dd').format(fyStartDate);

    // Calculate date-scoped fiscal year metrics using COGS-based P&L engine
    final pnl = await db.getProfitAndLossReport(
      startDate: fyStartDate,
      endDate: DateTime.now(),
    );
    final sales = await db.getSales();
    final purchases = await db.getPurchases();
    final products = await db.getProducts();
    final customers = await db.getContacts(type: 'customer');
    final suppliers = await db.getContacts(type: 'supplier');

    int finalOrderCount = 0;
    for (final s in sales) {
      final day = s.createdAt.length >= 10 ? s.createdAt.substring(0, 10) : '';
      if (s.saleStatus == 'final' &&
          (day.isEmpty || day.compareTo(fyStartDay) >= 0)) {
        finalOrderCount++;
      }
    }

    double pTotal = 0.0;
    for (final p in purchases) {
      final day = p.createdAt.length >= 10 ? p.createdAt.substring(0, 10) : '';
      final st = p.status.toLowerCase();
      if (!p.isPurchaseOrder &&
          (st == 'received' || st == 'partial') &&
          (day.isEmpty || day.compareTo(fyStartDay) >= 0)) {
        pTotal += p.finalTotal;
      }
    }

    double stockVal = 0.0;
    for (final prd in products) {
      if (prd.manageStock && prd.stockQuantity > 0) {
        stockVal += (prd.stockQuantity * prd.purchasePrice);
      }
    }

    double recv = 0.0;
    for (final c in customers) {
      if (c.balance > 0) recv += c.balance;
    }

    double pay = 0.0;
    for (final sup in suppliers) {
      if (sup.balance > 0) pay += sup.balance;
    }

    if (mounted) {
      setState(() {
        _closedYears = years;
        _currSales = (pnl['netSalesExTax'] as num?)?.toDouble() ?? 0.0;
        _currPurchases = pTotal;
        _currExpenses = (pnl['totalExpenses'] as num?)?.toDouble() ?? 0.0;
        _currNetProfit = (pnl['netProfit'] as num?)?.toDouble() ?? 0.0;
        _currStockVal = stockVal;
        _currReceivables = recv;
        _currPayables = pay;
        _ordersCount = finalOrderCount;
        _loading = false;
      });
    }
  }

  bool _isClosingYear = false;

  Future<void> _performAnnualClosing() async {
    if (_isClosingYear) return;
    final netProfit = _currNetProfit;
    final currency = widget.settings.currencySymbol;
    final fyStartDate = _resolveFiscalStartDate(widget.settings.startDate);
    final currentYear = DateTime.now().year;
    final yearTitle = fyStartDate.year < currentYear
        ? 'Fiscal Year ${fyStartDate.year}-$currentYear'
        : 'Fiscal Year ${fyStartDate.year}';

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF78350F).withValues(alpha: 0.4)
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.warning_amber_rounded,
                  color: Color(0xFFD97706), size: 24),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(PosLocalization.tr('Confirm Annual Year Closing'),
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                      color: isDark ? Colors.white : const Color(0xFF0F172A))),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                'Are you sure you want to execute Annual Fiscal Closing for $yearTitle?'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8)),
              child: Column(
                children: [
                  _confirmRow(
                      'Annual Revenue:',
                      CurrencyFormatter.exact((_currSales).toDouble(),
                          currency: currency)),
                  _confirmRow(
                      'Operating Profit:',
                      CurrencyFormatter.exact((netProfit).toDouble(),
                          currency: currency)),
                  _confirmRow(
                      'Closing Stock Valuation:',
                      CurrencyFormatter.exact((_currStockVal).toDouble(),
                          currency: currency)),
                  _confirmRow(
                      'Receivables Carried Forward:',
                      CurrencyFormatter.exact((_currReceivables).toDouble(),
                          currency: currency)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              PosLocalization.tr(
                  '• All ending balances will be locked and carried forward as opening balances for the new fiscal year.\n• A permanent audit certificate will be recorded in the system database.'),
              style: TextStyle(
                  fontSize: 12,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                  height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(PosLocalization.tr('Cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(PosLocalization.tr('Execute Closing'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true || _isClosingYear) return;
    setState(() => _isClosingYear = true);
    try {
      final db = await DatabaseService.initialize();
      final currentUser =
          AuthService.currentUser?.name ?? 'System Administrator';

      final fyStartIso = DateFormat('yyyy-MM-dd')
          .format(_resolveFiscalStartDate(widget.settings.startDate));
      final fy = FinancialYear(
        yearTitle: yearTitle,
        startDate: fyStartIso,
        endDate: DateFormat('yyyy-MM-dd').format(DateTime.now()),
        closingDate: DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
        totalSales: _currSales,
        totalPurchases: _currPurchases,
        totalExpenses: _currExpenses,
        netProfit: netProfit,
        stockValuation: _currStockVal,
        receivables: _currReceivables,
        payables: _currPayables,
        closedBy: currentUser,
        status: 'closed',
        notes:
            'Formally closed by $currentUser. Balances successfully carried forward to FY ${currentYear + 1}.',
      );

      await db.closeFinancialYear(fy);
      _loadData();

      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Annual fiscal year closing for $yearTitle completed successfully!'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Annual closing failed: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isClosingYear = false);
    }
  }

  Widget _confirmRow(String label, String val) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF475569))),
          ),
          const SizedBox(width: 8),
          Text(val,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;
    final netProfit = _currNetProfit;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      PosLocalization.tr(
                          'Annual Financial Closing & Fiscal Year Audit'),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      PosLocalization.tr(
                          'Close fiscal years, snapshot balance sheets, carry forward ledgers, and audit agency books'),
                      style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.lock_clock_rounded, size: 18),
                  label: Text(PosLocalization.tr('Execute Annual Closing'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: _performAnnualClosing,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Active Fiscal Year Card
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? const [Color(0xFF1E1B4B), Color(0xFF1E293B)]
                      : const [Color(0xFFEEF2FF), Color(0xFFF8FAFC)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFC7D2FE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                                color: const Color(0xFF4F46E5),
                                borderRadius: BorderRadius.circular(8)),
                            child: const Icon(Icons.account_balance_rounded,
                                color: Colors.white, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Active Fiscal Year: ${DateTime.now().year} (Open)',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                'Fiscal Cycle: ${widget.settings.startDate} to ${DateFormat("dd/MM/yyyy").format(DateTime.now())} • Accounting Method: ${widget.settings.stockAccountingMethod}',
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF4F46E5),
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                            color: const Color(0xFFD1FAE5),
                            borderRadius: BorderRadius.circular(20)),
                        child: Text(PosLocalization.tr('● LIVE LEDGER AUDIT'),
                            style: const TextStyle(
                                color: Color(0xFF059669),
                                fontWeight: FontWeight.bold,
                                fontSize: 11)),
                      ),
                    ],
                  ),
                  const Divider(height: 32),

                  // 6 Core Metrics Grid
                  Row(
                    children: [
                      _gridBox(
                          'ANNUAL REVENUE',
                          CurrencyFormatter.exact((_currSales).toDouble(),
                              currency: currency),
                          const Color(0xFF059669),
                          isDark),
                      const SizedBox(width: 12),
                      _gridBox(
                          'PURCHASES & COGS',
                          CurrencyFormatter.exact((_currPurchases).toDouble(),
                              currency: currency),
                          const Color(0xFF2563EB),
                          isDark),
                      const SizedBox(width: 12),
                      _gridBox(
                          'OVERHEAD EXPENSES',
                          CurrencyFormatter.exact((_currExpenses).toDouble(),
                              currency: currency),
                          const Color(0xFFDC2626),
                          isDark),
                      const SizedBox(width: 12),
                      _gridBox(
                          'NET OPERATING PROFIT',
                          CurrencyFormatter.exact((netProfit).toDouble(),
                              currency: currency),
                          netProfit >= 0
                              ? const Color(0xFF059669)
                              : const Color(0xFFDC2626),
                          isDark),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _gridBox(
                          'CLOSING INVENTORY VALUATION',
                          CurrencyFormatter.exact((_currStockVal).toDouble(),
                              currency: currency),
                          const Color(0xFF7C3AED),
                          isDark),
                      const SizedBox(width: 12),
                      _gridBox(
                          'CUSTOMER RECEIVABLES',
                          CurrencyFormatter.exact((_currReceivables).toDouble(),
                              currency: currency),
                          const Color(0xFFD97706),
                          isDark),
                      const SizedBox(width: 12),
                      _gridBox(
                          'SUPPLIER PAYABLES',
                          CurrencyFormatter.exact((_currPayables).toDouble(),
                              currency: currency),
                          const Color(0xFFEA580C),
                          isDark),
                      const SizedBox(width: 12),
                      _gridBox('PROCESSED INVOICES', '$_ordersCount Invoices',
                          const Color(0xFF475569), isDark),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Historical Closed Years Table
            Text(
              PosLocalization.tr('Historical Closed Fiscal Years & Audit Log'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 12),

            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()))
                  : _closedYears.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(40),
                          child: Center(
                            child: Text(
                              PosLocalization.tr(
                                  'No previous financial years closed yet. Execute Annual Closing above to lock your first audit record.'),
                              style: const TextStyle(color: Colors.grey),
                            ),
                          ),
                        )
                      : Scrollbar(
                          controller: _hScrollController,
                          thumbVisibility: true,
                          trackVisibility: true,
                          child: SingleChildScrollView(
                            controller: _hScrollController,
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columnSpacing: 22,
                              horizontalMargin: 16,
                              headingRowColor: WidgetStateProperty.all(isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC)),
                              columns: [
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('FISCAL YEAR'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('START DATE'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('CLOSING DATE'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('FINAL SALES'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('NET PROFIT'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('STOCK VALUE'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('RECEIVABLES C/F'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('CLOSED BY'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('STATUS'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                              ],
                              rows: _closedYears.map((fy) {
                                return DataRow(cells: [
                                  DataCell(Text(fy.yearTitle,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F46E5)))),
                                  DataCell(Text(fy.startDate)),
                                  DataCell(Text(fy.endDate)),
                                  DataCell(Text(
                                      CurrencyFormatter.exact(
                                          (fy.totalSales).toDouble(),
                                          currency: currency),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold))),
                                  DataCell(Text(
                                    CurrencyFormatter.exact(
                                        (fy.netProfit).toDouble(),
                                        currency: currency),
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: fy.netProfit >= 0
                                            ? const Color(0xFF059669)
                                            : const Color(0xFFDC2626)),
                                  )),
                                  DataCell(Text(CurrencyFormatter.exact(
                                      (fy.stockValuation).toDouble(),
                                      currency: currency))),
                                  DataCell(Text(CurrencyFormatter.exact(
                                      (fy.receivables).toDouble(),
                                      currency: currency))),
                                  DataCell(Text(fy.closedBy)),
                                  DataCell(
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                          color: const Color(0xFFDCFCE7),
                                          borderRadius:
                                              BorderRadius.circular(4)),
                                      child: Text(
                                          PosLocalization.tr('LOCKED & CLOSED'),
                                          style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF16A34A))),
                                    ),
                                  ),
                                ]);
                              }).toList(),
                            ),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gridBox(String label, String value, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B))),
            const SizedBox(height: 4),
            Text(value,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }
}
