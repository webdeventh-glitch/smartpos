import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/app_logger.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../widgets/responsive_layout_primitives.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

class AccountingCrmScreen extends StatefulWidget {
  final BusinessSettings settings;

  const AccountingCrmScreen({super.key, required this.settings});

  @override
  State<AccountingCrmScreen> createState() => _AccountingCrmScreenState();
}

class _AccountingCrmScreenState extends State<AccountingCrmScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  bool _loading = true;

  Map<String, dynamic> _trialBalance = {};
  List<Map<String, dynamic>> _chartOfAccounts = [];
  List<Map<String, dynamic>> _journalEntries = [];
  List<PaymentAccount> _paymentAccounts = [];
  List<PaymentTransaction> _cheques = [];
  Map<String, num> _chequeSummary = {};
  String _chequeStatusFilter = 'all';

  final List<String> _commonDebitAccounts = [
    'Cash in Hand (Main Drawer)',
    'Accounts Receivable (Customers Khata)',
    'Inventory Asset',
    'Shop Rent & Utilities',
    'Salaries & Wages',
    'Office Supplies & Maintenance',
    'Advertising & Marketing',
    'Bank Charges & Fees',
  ];

  final List<String> _commonCreditAccounts = [
    'Cash in Hand (Main Drawer)',
    'Accounts Payable (Suppliers Khata)',
    'Sales Revenue (Gross)',
    'Owner Equity / Capital',
    'Short Term Loans',
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final db = await DatabaseService.initialize();
      final tb = await db.getFinancialTrialBalance();
      final jvs = await db.getJournalVouchers();
      final pAccounts = await db.getPaymentAccounts();
      final chqs = await db.getCheques(
          status: _chequeStatusFilter == 'all' ? null : _chequeStatusFilter);
      final chqSum = await db.getChequeSummary();

      final List<Map<String, dynamic>> coa = [];

      // 1001: Cash in Hand
      coa.add({
        'code': '1001',
        'name': 'Cash in Hand (Active Drawers)',
        'type': 'Asset',
        'balance': tb['cashInHand'] as double? ?? 0.0,
      });

      // 1002+: Payment accounts / banks
      int bankCode = 1002;
      for (final acc in pAccounts) {
        if (acc.accountType != 'cash') {
          coa.add({
            'code': '$bankCode',
            'name':
                '${acc.name} (${acc.accountNumber.isNotEmpty ? acc.accountNumber : "Bank"})',
            'type': 'Asset',
            'balance': acc.currentBalance,
          });
          bankCode++;
        }
      }

      // 1010: Accounts Receivable
      coa.add({
        'code': '1010',
        'name': 'Accounts Receivable (Customers Khata)',
        'type': 'Asset',
        'balance': tb['accountsReceivable'] as double? ?? 0.0,
      });

      // 1020: Inventory Asset
      coa.add({
        'code': '1020',
        'name': 'Merchandise Inventory Valuation',
        'type': 'Asset',
        'balance': tb['inventoryValuation'] as double? ?? 0.0,
      });

      // 1025: Supplier Advances (if > 0)
      final supAdv = tb['supplierAdvances'] as double? ?? 0.0;
      if (supAdv > 0.005) {
        coa.add({
          'code': '1025',
          'name': 'Supplier Prepayments / Advances',
          'type': 'Asset',
          'balance': supAdv,
        });
      }

      // 2001: Accounts Payable
      coa.add({
        'code': '2001',
        'name': 'Accounts Payable (Suppliers Khata)',
        'type': 'Liability',
        'balance': tb['accountsPayable'] as double? ?? 0.0,
      });

      // 2002: Tax Payable (Net Output Tax)
      coa.add({
        'code': '2002',
        'name': 'Tax Payable (Net Output Tax)',
        'type': 'Liability',
        'balance': tb['netOutputTax'] as double? ?? 0.0,
      });

      // 2003+: Customer Advances & Accrued Expenses (if non-zero)
      final custAdv = tb['customerAdvances'] as double? ?? 0.0;
      if (custAdv > 0.005) {
        coa.add({
          'code': '2003',
          'name': 'Customer Advances / Credits',
          'type': 'Liability',
          'balance': custAdv,
        });
      }
      final accExp = tb['accruedExpenses'] as double? ?? 0.0;
      if (accExp > 0.005) {
        coa.add({
          'code': '2004',
          'name': 'Accrued / Unpaid Expenses',
          'type': 'Liability',
          'balance': accExp,
        });
      }

      // 3001: Owner Equity
      coa.add({
        'code': '3001',
        'name': 'Owner Equity / Retained Earnings',
        'type': 'Equity',
        'balance': tb['ownerEquity'] as double? ?? 0.0,
      });

      // 4001: Sales Revenue
      coa.add({
        'code': '4001',
        'name': 'Sales Revenue (Gross)',
        'type': 'Revenue',
        'balance': tb['salesRevenue'] as double? ?? 0.0,
      });

      // 5001: Cost of Goods Sold
      coa.add({
        'code': '5001',
        'name': 'Cost of Goods Sold (Purchases)',
        'type': 'Expense',
        'balance': tb['costOfGoods'] as double? ?? 0.0,
      });

      // 5002: Operating & Store Expenses
      coa.add({
        'code': '5002',
        'name': 'Store Operating & General Expenses',
        'type': 'Expense',
        'balance': tb['operatingExpenses'] as double? ?? 0.0,
      });

      // 6001+: Nominal JV Accounts
      final nomList = (tb['nominalJournalAccounts'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const <Map<String, dynamic>>[];
      int nomCode = 6001;
      for (final nom in nomList) {
        coa.add({
          'code': '$nomCode',
          'name': '${nom['name']} (JV Ledger)',
          'type': 'Journal',
          'balance': (nom['balance'] as num?)?.toDouble() ?? 0.0,
        });
        nomCode++;
      }

      if (mounted) {
        setState(() {
          _trialBalance = tb;
          _chartOfAccounts = coa;
          _journalEntries = jvs;
          _paymentAccounts = pAccounts;
          _cheques = chqs;
          _chequeSummary = chqSum;
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.warning(
          'AccountingCrmScreen', 'Failed loading accounting data', e, st);
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _updateCheque(PaymentTransaction txn, String newStatus) async {
    if (txn.id == null) return;
    final db = await DatabaseService.initialize();
    await db.updateChequeStatus(transactionId: txn.id!, newStatus: newStatus);
    if (mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Cheque #${txn.chequeNumber.isNotEmpty ? txn.chequeNumber : txn.refNo} marked as ${newStatus.toUpperCase()}'),
          backgroundColor: newStatus == 'cleared'
              ? const Color(0xFF10B981)
              : (newStatus == 'bounced'
                  ? const Color(0xFFDC2626)
                  : Colors.orange),
        ),
      );
    }
    await _loadData();
  }

  void _showAddJournalModal() {
    final narrCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController(
        text: 'JV-${DateTime.now().millisecondsSinceEpoch % 100000}');

    // Build deduplicated selectable lists including live payment accounts
    final debitOptions = <String>{
      ..._commonDebitAccounts,
      ..._paymentAccounts.map((a) => a.name).where((n) => n.trim().isNotEmpty),
    }.toList();
    final creditOptions = <String>{
      ..._commonCreditAccounts,
      ..._paymentAccounts.map((a) => a.name).where((n) => n.trim().isNotEmpty),
    }.toList();

    String debitAcc = debitOptions.contains('Shop Rent & Utilities')
        ? 'Shop Rent & Utilities'
        : debitOptions.first;
    String creditAcc = creditOptions.contains('Cash in Hand (Main Drawer)')
        ? 'Cash in Hand (Main Drawer)'
        : creditOptions.first;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF4338CA).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.receipt_long_rounded,
                    color: Color(0xFF4338CA), size: 22),
              ),
              const SizedBox(width: 12),
              Text(
                'Post Journal Voucher (Double-Entry)',
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Voucher Reference #',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: refCtrl,
                    style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Debit Account (Increase in Asset / Expense)*',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 4),
                  SmartMenuDropdown<String>(
                    value: debitAcc,
                    items: debitOptions.toSet().toList(),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    labelBuilder: (acc) => acc,
                    onChanged: (val) => setDlgState(() => debitAcc = val),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Credit Account (Decrease in Asset / Increase in Liability / Equity)*',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 4),
                  SmartMenuDropdown<String>(
                    value: creditAcc,
                    items: creditOptions.toSet().toList(),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    labelBuilder: (acc) => acc,
                    onChanged: (val) => setDlgState(() => creditAcc = val),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Amount ($currency)*',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: amountCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      prefixText: '$currency ',
                      isDense: true,
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Narration / Description*',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: narrCtrl,
                    style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A)),
                    decoration: InputDecoration(
                      hintText: 'e.g. Paid shop rent via cash drawer',
                      isDense: true,
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: TextStyle(
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B))),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4338CA),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              icon: const Icon(Icons.check_rounded, size: 16),
              label: const Text('Post Journal Voucher',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () async {
                final narration = narrCtrl.text.trim();
                final amt = InputValidators.parseAmount(amountCtrl.text);
                final refNo = refCtrl.text.trim();

                if (narration.isEmpty || amt <= 0 || !amt.isFinite) {
                  AppToast.of(context).showSnackBar(
                    const SnackBar(
                        content:
                            Text('Please enter valid narration and amount!'),
                        backgroundColor: Colors.red),
                  );
                  return;
                }

                if (debitAcc == creditAcc) {
                  AppToast.of(context).showSnackBar(
                    const SnackBar(
                        content: Text(
                            'Debit and Credit accounts must be different!'),
                        backgroundColor: Colors.red),
                  );
                  return;
                }

                try {
                  final db = await DatabaseService.initialize();
                  await db.addJournalVoucher(
                    narration: narration,
                    debitAccount: debitAcc,
                    creditAccount: creditAcc,
                    amount: amt,
                    refNo: refNo.isNotEmpty ? refNo : null,
                  );

                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                  }
                  _loadData();

                  if (mounted) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                            'Voucher $refNo posted successfully! Dr $debitAcc / Cr $creditAcc'),
                        backgroundColor: const Color(0xFF10B981),
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Failed to post journal voucher: $e'),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;

    final totalAssets = _trialBalance['totalAssets'] as double? ?? 0.0;
    final totalLiabilities =
        _trialBalance['totalLiabilities'] as double? ?? 0.0;
    final ownerEquity = _trialBalance['ownerEquity'] as double? ?? 0.0;
    final netProfit = _trialBalance['netProfit'] as double? ?? 0.0;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        elevation: 1,
        title: Row(
          children: [
            const Icon(Icons.account_balance_rounded,
                color: Color(0xFF4338CA), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                PosLocalization.tr('Accounting & Double-Entry Financial Ledger',
                    settings: widget.settings),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          labelColor: const Color(0xFF4338CA),
          indicatorColor: const Color(0xFF4338CA),
          indicatorWeight: 3,
          unselectedLabelColor:
              isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          tabs: [
            Tab(
                icon: const Icon(Icons.account_tree_rounded, size: 18),
                text: PosLocalization.tr('Live Chart of Accounts',
                    settings: widget.settings)),
            Tab(
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                text: PosLocalization.tr('Journal Vouchers Register',
                    settings: widget.settings)),
            Tab(
                icon:
                    const Icon(Icons.account_balance_wallet_outlined, size: 18),
                text: PosLocalization.tr('Cheque Management',
                    settings: widget.settings)),
          ],
        ),
        actions: [
          IconButton(
            tooltip:
                PosLocalization.tr('Refresh Ledger', settings: widget.settings),
            icon: const Icon(Icons.refresh_rounded),
            color: const Color(0xFF4338CA),
            onPressed: _loadData,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16, left: 6),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4338CA),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: _showAddJournalModal,
              icon: const Icon(Icons.add, size: 16),
              label: Text(
                  PosLocalization.tr('New Journal Voucher',
                      settings: widget.settings),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Top Trial Balance & Accounting Equation Bar
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF131D31) : Colors.white,
                    border: Border(
                        bottom: BorderSide(
                            color: isDark
                                ? const Color(0xFF243247)
                                : const Color(0xFFE2E8F0))),
                  ),
                  child: Row(
                    children: [
                      _kpiEquationCard(
                          PosLocalization.tr('TOTAL ASSETS',
                              settings: widget.settings),
                          CurrencyFormatter.exact((totalAssets).toDouble(),
                              currency: currency),
                          const Color(0xFF10B981),
                          isDark),
                      const SizedBox(width: 12),
                      _kpiEquationCard(
                          PosLocalization.tr('TOTAL LIABILITIES',
                              settings: widget.settings),
                          CurrencyFormatter.exact((totalLiabilities).toDouble(),
                              currency: currency),
                          const Color(0xFFEF4444),
                          isDark),
                      const SizedBox(width: 12),
                      _kpiEquationCard(
                          PosLocalization.tr('OWNER EQUITY',
                              settings: widget.settings),
                          CurrencyFormatter.exact((ownerEquity).toDouble(),
                              currency: currency),
                          const Color(0xFF3B82F6),
                          isDark),
                      const SizedBox(width: 12),
                      _kpiEquationCard(
                          PosLocalization.tr('NET PROFIT / LOSS',
                              settings: widget.settings),
                          CurrencyFormatter.exact((netProfit).toDouble(),
                              currency: currency),
                          netProfit >= 0 ? const Color(0xFF059669) : Colors.red,
                          isDark),
                      const SizedBox(width: 14),
                      Builder(
                        builder: (context) {
                          final eqDiff =
                              totalAssets - (totalLiabilities + ownerEquity);
                          final isBalanced = eqDiff.abs() < 0.01;
                          final badgeColor = isBalanced
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B);
                          final textColor = isBalanced
                              ? const Color(0xFF059669)
                              : const Color(0xFFB45309);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: badgeColor.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                    isBalanced
                                        ? Icons.verified_rounded
                                        : Icons.warning_amber_rounded,
                                    size: 16,
                                    color: badgeColor),
                                const SizedBox(width: 6),
                                Text(
                                  isBalanced
                                      ? PosLocalization.tr('A = L + E Verified',
                                          settings: widget.settings)
                                      : '${PosLocalization.tr('Out of Balance', settings: widget.settings)}: ${CurrencyFormatter.exact(eqDiff, currency: currency)}',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: textColor),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    children: [
                      // Tab 1: Live Chart of Accounts
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Container(
                          decoration: BoxDecoration(
                            color:
                                isDark ? const Color(0xFF1E293B) : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                          ),
                          child: AppResponsiveTable(
                            child: DataTable(
                              headingRowColor: WidgetStateProperty.all(isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC)),
                              columns: [
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('CODE',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('ACCOUNT HEAD',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF475569)))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('CLASSIFICATION',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF475569)))),
                                DataColumn(
                                    numeric: true,
                                    label: Text(
                                        PosLocalization.tr('NET BALANCE',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF475569)))),
                              ],
                              rows: _chartOfAccounts.map((a) {
                                final type = a['type'] as String;
                                Color typeColor = const Color(0xFF3B82F6);
                                if (type == 'Asset') {
                                  typeColor = const Color(0xFF10B981);
                                }
                                if (type == 'Liability') {
                                  typeColor = const Color(0xFFEF4444);
                                }
                                if (type == 'Revenue') {
                                  typeColor = const Color(0xFF8B5CF6);
                                }
                                if (type == 'Expense') {
                                  typeColor = const Color(0xFFF97316);
                                }

                                return DataRow(
                                  cells: [
                                    DataCell(Text(a['code'] as String,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontFamily: 'monospace'))),
                                    DataCell(Text(a['name'] as String,
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF0F172A)))),
                                    DataCell(
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color:
                                              typeColor.withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                            PosLocalization.tr(type,
                                                settings: widget.settings),
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: typeColor)),
                                      ),
                                    ),
                                    DataCell(Text(
                                      CurrencyFormatter.exact(
                                          ((a['balance'] as double)).toDouble(),
                                          currency: currency),
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F172A)),
                                    )),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),

                      // Tab 2: Journal Vouchers Register
                      _journalEntries.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.menu_book_rounded,
                                      size: 48,
                                      color: isDark
                                          ? const Color(0xFF475569)
                                          : const Color(0xFFCBD5E1)),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No journal vouchers posted yet',
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B)),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Click "New Journal Voucher" above to post double-entry vouchers.',
                                    style: TextStyle(
                                        fontSize: 12, color: Color(0xFF94A3B8)),
                                  ),
                                ],
                              ),
                            )
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(24),
                              child: ListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _journalEntries.length,
                                itemBuilder: (context, idx) {
                                  final jv = _journalEntries[idx];
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF1E293B)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color: isDark
                                              ? const Color(0xFF334155)
                                              : const Color(0xFFE2E8F0)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 8,
                                                      vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF4338CA)
                                                            .withValues(
                                                                alpha: 0.15),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: Text(
                                                    jv['voucherNo'] as String,
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            Color(0xFF4338CA)),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Text(jv['date'] as String,
                                                    style: const TextStyle(
                                                        fontSize: 12,
                                                        color:
                                                            Color(0xFF94A3B8))),
                                              ],
                                            ),
                                            Text(
                                              CurrencyFormatter.exact(
                                                  ((jv['amount'] as double))
                                                      .toDouble(),
                                                  currency: currency),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w900,
                                                  fontSize: 15,
                                                  color: Color(0xFF10B981)),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          jv['narration'] as String,
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A)),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Debit (Dr): ${jv['debitAcc']}  •  Credit (Cr): ${jv['creditAcc']}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF64748B)),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),

                      // Tab 3: Cheque Management & Clearance
                      _buildChequeManagementTab(isDark, currency),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildChequeManagementTab(bool isDark, String currency) {
    final pendingCount = _chequeSummary['pendingCount'] ?? 0;
    final pendingAmt = _chequeSummary['pendingAmount'] ?? 0.0;
    final overdueCount = _chequeSummary['overdueCount'] ?? 0;
    final clearedCount = _chequeSummary['clearedCount'] ?? 0;
    final bouncedCount = _chequeSummary['bouncedCount'] ?? 0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // KPI strip
          Row(
            children: [
              _kpiEquationCard(
                  'PENDING CHEQUES',
                  '$pendingCount ($currency ${CurrencyFormatter.count((pendingAmt).round())})',
                  const Color(0xFFF59E0B),
                  isDark),
              const SizedBox(width: 12),
              _kpiEquationCard('OVERDUE CHEQUES', '$overdueCount alerts',
                  const Color(0xFFEF4444), isDark),
              const SizedBox(width: 12),
              _kpiEquationCard('CLEARED CHEQUES', '$clearedCount cheques',
                  const Color(0xFF10B981), isDark),
              const SizedBox(width: 12),
              _kpiEquationCard('BOUNCED CHEQUES', '$bouncedCount cheques',
                  const Color(0xFFDC2626), isDark),
            ],
          ),
          const SizedBox(height: 16),

          // Filter bar
          Row(
            children: [
              Text(
                'Status Filter:',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white70 : const Color(0xFF64748B)),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 8,
                children: ['all', 'pending', 'overdue', 'cleared', 'bounced']
                    .map((status) {
                  final isSelected = _chequeStatusFilter == status;
                  return ChoiceChip(
                    label: Text(
                      status.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isSelected
                            ? Colors.white
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: const Color(0xFF4338CA),
                    onSelected: (val) {
                      if (val) {
                        setState(() => _chequeStatusFilter = status);
                        _loadData();
                      }
                    },
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Cheques list container
          Material(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            clipBehavior: Clip.antiAlias,
            child: _cheques.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(40),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(Icons.check_circle_outline,
                              size: 48,
                              color:
                                  isDark ? Colors.white24 : Colors.grey[300]),
                          const SizedBox(height: 12),
                          Text(
                            'No cheques found for status "$_chequeStatusFilter"',
                            style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _cheques.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFF1F5F9),
                    ),
                    itemBuilder: (ctx, idx) {
                      final c = _cheques[idx];
                      final status = c.chequeStatus.toLowerCase();
                      final isOverdue = c.isOverdueCheque;
                      final statusColor = status == 'cleared'
                          ? const Color(0xFF10B981)
                          : (status == 'bounced' || isOverdue
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFF59E0B));

                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: statusColor.withValues(alpha: 0.15),
                          child: Icon(
                            status == 'cleared'
                                ? Icons.check_circle
                                : (status == 'bounced'
                                    ? Icons.cancel
                                    : Icons.receipt_long),
                            color: statusColor,
                            size: 20,
                          ),
                        ),
                        title: Row(
                          children: [
                            Text(
                              c.contactName.isNotEmpty
                                  ? c.contactName
                                  : 'Walk-in Customer',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: statusColor),
                              ),
                              child: Text(
                                isOverdue
                                    ? 'OVERDUE'
                                    : (c.chequeStatus.isNotEmpty
                                        ? c.chequeStatus.toUpperCase()
                                        : 'PENDING'),
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          'Cheque #${c.chequeNumber.isNotEmpty ? c.chequeNumber : (c.refNo.isNotEmpty ? c.refNo : "N/A")} • Bank: ${c.bankName.isNotEmpty ? c.bankName : "General"} • Due: ${c.chequeDueDate.isNotEmpty ? c.chequeDueDate : "Immediate"}',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              CurrencyFormatter.exact((c.amount).toDouble(),
                                  currency: currency),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (status == 'pending' || status == '') ...[
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () => _updateCheque(c, 'cleared'),
                                child: const Text('Clear',
                                    style: TextStyle(fontSize: 11)),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFDC2626),
                                  side: const BorderSide(
                                      color: Color(0xFFDC2626)),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: () => _updateCheque(c, 'bounced'),
                                child: const Text('Bounce',
                                    style: TextStyle(fontSize: 11)),
                              ),
                            ] else if (status == 'bounced') ...[
                              TextButton(
                                onPressed: () => _updateCheque(c, 'cleared'),
                                child: const Text('Re-Clear',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF10B981))),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kpiEquationCard(String title, String val, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B))),
            const SizedBox(height: 2),
            Text(val,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w900, color: color),
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}
