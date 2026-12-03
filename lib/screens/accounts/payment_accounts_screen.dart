import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import 'account_statement_dialog.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../utils/currency_formatter.dart';

class PaymentAccountsScreen extends StatefulWidget {
  final BusinessSettings settings;

  const PaymentAccountsScreen({super.key, required this.settings});

  @override
  State<PaymentAccountsScreen> createState() => _PaymentAccountsScreenState();
}

class _PaymentAccountsScreenState extends State<PaymentAccountsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<PaymentAccount> _accounts = [];
  List<AccountTransfer> _transfers = [];
  Map<int, Map<String, double>> _accountFlows = {};
  double _totalReceived = 0.0;
  double _totalPurchaseOut = 0.0;
  double _totalExpenseOut = 0.0;
  bool _loading = true;
  bool _reconciling = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await DatabaseService.initialize();
    final accs = await db.getPaymentAccounts();
    final trfs = await db.getAccountTransfers();
    final flows = <int, Map<String, double>>{};
    double grandReceived = 0.0;
    double grandPurchaseOut = 0.0;
    double grandExpenseOut = 0.0;

    for (final a in accs) {
      if (a.id == null) continue;
      try {
        final stmt = await db.getPaymentAccountStatement(
          accountId: a.id!,
          accountName: a.name,
        );
        final rows = (stmt['entries'] as List<dynamic>?) ?? const [];
        double rec = 0.0;
        double paid = 0.0;
        double pur = 0.0;
        double exp = 0.0;
        for (final r in rows) {
          String type = '';
          double debit = 0.0;
          double credit = 0.0;
          if (r is LedgerEntry) {
            type = r.transactionType.toLowerCase();
            debit = r.debit;
            credit = r.credit;
          } else if (r is Map) {
            type = (r['type'] ?? '').toString().toLowerCase();
            debit = (r['debit'] as num?)?.toDouble() ?? 0.0;
            credit = (r['credit'] as num?)?.toDouble() ?? 0.0;
          } else {
            continue;
          }
          if (debit > 0) {
            rec += debit;
            if (type != 'transfer_in') grandReceived += debit;
          }
          if (credit > 0) {
            paid += credit;
            if (type == 'expense') {
              exp += credit;
              grandExpenseOut += credit;
            } else if (type == 'purchase' || type == 'supplier_payment') {
              pur += credit;
              grandPurchaseOut += credit;
            }
          }
        }
        flows[a.id!] = {
          'received': rec,
          'paidOut': paid,
          'purchaseOut': pur,
          'expenseOut': exp,
        };
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _accounts = accs;
        _transfers = trfs;
        _accountFlows = flows;
        _totalReceived = grandReceived;
        _totalPurchaseOut = grandPurchaseOut;
        _totalExpenseOut = grandExpenseOut;
        _loading = false;
      });
    }
  }

  Widget _fieldLabel(String text, {bool isRequired = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Text(
            text,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color:
                    isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
          ),
          if (isRequired)
            const Text(
              ' *',
              style: TextStyle(
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.bold,
                  fontSize: 12),
            ),
        ],
      ),
    );
  }

  Future<void> _showAddAccountDialog() async {
    final nameCtrl = TextEditingController();
    final numCtrl = TextEditingController();
    final balCtrl = TextEditingController(text: '0.00');
    final noteCtrl = TextEditingController();
    String type = 'bank';
    bool isSubmitting = false;
    final currency = widget.settings.currencySymbol;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dlgBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final inputBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Container(
            width: 480,
            constraints:
                BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.9),
            decoration: BoxDecoration(
              color: dlgBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderCol),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 24,
                    offset: Offset(0, 8))
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
                    decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: borderCol))),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF312E81)
                                  : const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.account_balance_rounded,
                              color: Color(0xFF4F46E5), size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Add Payment Account'),
                                  style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                  PosLocalization.tr(
                                      'Register a bank account, cash drawer or merchant terminal'),
                                  style: TextStyle(
                                      fontSize: 12, color: textSecondary)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded,
                              size: 20, color: textSecondary),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),

                  // Form
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _fieldLabel('Account Name', isRequired: true),
                        TextField(
                          controller: nameCtrl,
                          inputFormatters: InputValidators.titleCaseFormatters,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: textPrimary),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'e.g. Meezan Main Operating, Cash Drawer'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Account Number / IBAN'),
                        TextField(
                          controller: numCtrl,
                          style: TextStyle(fontSize: 13, color: textPrimary),
                          decoration: InputDecoration(
                            hintText:
                                PosLocalization.tr('e.g. PK36MEZN000123456789'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Account Type', isRequired: true),
                        SmartMenuDropdown<String>(
                          value: type,
                          items: const ['cash', 'bank', 'pos_terminal'],
                          textStyle: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                          labelBuilder: (val) =>
                              PosLocalization.tr(switch (val) {
                            'bank' => 'Bank Operating Account',
                            'pos_terminal' => 'POS Merchant Terminal / Gateway',
                            _ => 'Cash Drawer / Register',
                          }),
                          onChanged: (val) => setDlgState(() => type = val),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Opening Balance ($currency)',
                            isRequired: true),
                        TextField(
                          controller: balCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters:
                              InputValidators.currencyInputFormatters,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixText: '$currency ',
                            prefixStyle: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: textSecondary),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Description / Note'),
                        TextField(
                          controller: noteCtrl,
                          style: TextStyle(fontSize: 13, color: textPrimary),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'Additional account details...'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Footer
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    decoration: BoxDecoration(
                      color: inputBg,
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(16)),
                      border: Border(top: BorderSide(color: borderCol)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: dlgBg,
                            foregroundColor: textSecondary,
                            side: BorderSide(color: borderCol),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(PosLocalization.tr('Cancel'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: Text(PosLocalization.tr('Save Account'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: isSubmitting
                              ? null
                              : () async {
                                  final name = InputValidators.toTitleCase(
                                      nameCtrl.text);
                                  final nameErr =
                                      InputValidators.personOrTitleName(
                                    name,
                                    label: 'Account Name',
                                  );
                                  final bal =
                                      InputValidators.parseAmount(balCtrl.text);
                                  final balErr = bal < 0
                                      ? 'Opening Balance cannot be negative'
                                      : null;
                                  final firstErr = nameErr ?? balErr;
                                  if (firstErr != null) {
                                    AppToast.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(firstErr),
                                        backgroundColor: Colors.red,
                                      ),
                                    );
                                    return;
                                  }
                                  setDlgState(() => isSubmitting = true);
                                  try {
                                    final db =
                                        await DatabaseService.initialize();
                                    await db.addPaymentAccount(PaymentAccount(
                                      name: name,
                                      accountNumber: numCtrl.text.trim(),
                                      accountType: type,
                                      openingBalance: bal,
                                      currentBalance: bal,
                                      note: noteCtrl.text.trim(),
                                    ));

                                    if (ctx.mounted) Navigator.pop(ctx);
                                    _load();

                                    if (mounted) {
                                      AppToast.of(context).showSnackBar(
                                        SnackBar(
                                            content: Text(
                                                'Payment account "$name" created successfully!'),
                                            backgroundColor:
                                                const Color(0xFF10B981)),
                                      );
                                    }
                                  } finally {
                                    if (ctx.mounted) {
                                      setDlgState(() => isSubmitting = false);
                                    }
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showTransferFundsDialog(
      {PaymentAccount? initialFromAccount}) async {
    if (_accounts.length < 2) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'At least 2 payment accounts are required to transfer funds.'))),
      );
      return;
    }

    final db = await DatabaseService.initialize();
    final nextRef = await db.generateNextAccountTransferRef();
    if (!mounted) return;

    PaymentAccount fromAcc = initialFromAccount ?? _accounts.first;
    PaymentAccount toAcc = _accounts.firstWhere((a) => a.id != fromAcc.id,
        orElse: () => _accounts.last);
    final amountCtrl = TextEditingController(text: '500.00');
    final noteCtrl = TextEditingController();
    bool isSubmitting = false;
    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dlgBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final inputBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Container(
            width: 500,
            constraints:
                BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.9),
            decoration: BoxDecoration(
              color: dlgBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderCol),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 24,
                    offset: Offset(0, 8))
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
                    decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: borderCol))),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF064E3B)
                                      .withValues(alpha: 0.45)
                                  : const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.sync_alt_rounded,
                              color: Color(0xFF059669), size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  PosLocalization.tr(
                                      'Transfer Funds Between Accounts'),
                                  style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                  PosLocalization.tr(
                                      'Double-entry bookkeeping between drawers and banks'),
                                  style: TextStyle(
                                      fontSize: 12, color: textSecondary)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded,
                              size: 20, color: textSecondary),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),

                  // Form
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _fieldLabel('From Account (Source)', isRequired: true),
                        SearchableDropdownField<PaymentAccount>(
                          selectedItem: fromAcc,
                          items: _accounts,
                          labelBuilder: (a) =>
                              '${a.name} (${CurrencyFormatter.exact((a.currentBalance).toDouble(), currency: currency)})',
                          subtitleBuilder: (a) => a.accountType.isNotEmpty
                              ? a.accountType.toUpperCase()
                              : null,
                          placeholder: 'Select Source Account...',
                          searchHint: 'Search account...',
                          prefixIcon: Icons.account_balance_outlined,
                          height: 40,
                          onChanged: (val) =>
                              setDlgState(() => fromAcc = val ?? fromAcc),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('To Account (Destination)',
                            isRequired: true),
                        SearchableDropdownField<PaymentAccount>(
                          selectedItem: toAcc,
                          items: _accounts,
                          labelBuilder: (a) =>
                              '${a.name} (${CurrencyFormatter.exact((a.currentBalance).toDouble(), currency: currency)})',
                          subtitleBuilder: (a) => a.accountType.isNotEmpty
                              ? a.accountType.toUpperCase()
                              : null,
                          placeholder: 'Select Destination Account...',
                          searchHint: 'Search account...',
                          prefixIcon: Icons.account_balance_outlined,
                          height: 40,
                          onChanged: (val) =>
                              setDlgState(() => toAcc = val ?? toAcc),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Transfer Amount ($currency)',
                            isRequired: true),
                        TextField(
                          controller: amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters:
                              InputValidators.currencyInputFormatters,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixText: '$currency ',
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Reference Note / Reason'),
                        TextField(
                          controller: noteCtrl,
                          style: TextStyle(fontSize: 13, color: textPrimary),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'e.g. Daily cash register deposit to bank...'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Footer
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    decoration: BoxDecoration(
                      color: inputBg,
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(16)),
                      border: Border(top: BorderSide(color: borderCol)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: dlgBg,
                            foregroundColor: textSecondary,
                            side: BorderSide(color: borderCol),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(PosLocalization.tr('Cancel'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.sync_alt_rounded, size: 18),
                          label: Text(PosLocalization.tr('Transfer Funds'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: isSubmitting
                              ? null
                              : () async {
                                  if (fromAcc.id == toAcc.id) {
                                    AppToast.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(PosLocalization.tr(
                                              'Source and destination accounts cannot be the same!')),
                                          backgroundColor: Colors.red),
                                    );
                                    return;
                                  }

                                  final amount = InputValidators.parseAmount(
                                      amountCtrl.text);
                                  if (amount <= 0 || !amount.isFinite) {
                                    AppToast.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Please enter a valid transfer amount greater than 0.'),
                                          backgroundColor: Colors.red),
                                    );
                                    return;
                                  }

                                  setDlgState(() => isSubmitting = true);
                                  try {
                                    final transfer = AccountTransfer(
                                      fromAccountId: fromAcc.id!,
                                      fromAccountName: fromAcc.name,
                                      toAccountId: toAcc.id!,
                                      toAccountName: toAcc.name,
                                      amount: amount,
                                      date: DateFormat('yyyy-MM-dd HH:mm:ss')
                                          .format(DateTime.now()),
                                      refNo: nextRef,
                                      note: noteCtrl.text.trim(),
                                    );

                                    await db.transferAccountFunds(transfer);
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    _load();

                                    if (mounted) {
                                      AppToast.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              'Transferred ${CurrencyFormatter.exact((amount).toDouble(), currency: currency)} from ${fromAcc.name} to ${toAcc.name}!'),
                                          backgroundColor:
                                              const Color(0xFF10B981),
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      AppToast.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Transfer failed: $e'),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                    }
                                  } finally {
                                    if (ctx.mounted) {
                                      setDlgState(() => isSubmitting = false);
                                    }
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showDepositDialog(PaymentAccount acc) async {
    final amountCtrl = TextEditingController(text: '1000.00');
    final noteCtrl = TextEditingController();
    String paymentMethod = 'cash';
    bool isSubmitting = false;
    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dlgBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final inputBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Container(
            width: 480,
            constraints:
                BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.9),
            decoration: BoxDecoration(
              color: dlgBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderCol),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 24,
                    offset: Offset(0, 8))
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
                    decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: borderCol))),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF064E3B)
                                      .withValues(alpha: 0.45)
                                  : const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.arrow_downward_rounded,
                              color: Color(0xFF059669), size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Deposit Funds into ${acc.name}',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: textPrimary)),
                              const SizedBox(height: 2),
                              Text(
                                  'Current Balance: ${CurrencyFormatter.exact((acc.currentBalance).toDouble(), currency: currency)}',
                                  style: TextStyle(
                                      fontSize: 12, color: textSecondary)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded,
                              size: 20, color: textSecondary),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _fieldLabel('Deposit Amount ($currency)',
                            isRequired: true),
                        TextField(
                          controller: amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters:
                              InputValidators.currencyInputFormatters,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixText: '$currency ',
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Payment Method', isRequired: true),
                        SmartMenuDropdown<String>(
                          value: paymentMethod,
                          items: const [
                            'cash',
                            'bank_transfer',
                            'card',
                            'other',
                          ],
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                          labelBuilder: (val) =>
                              PosLocalization.tr(switch (val) {
                            'bank_transfer' => 'Bank Transfer / Cheque',
                            'card' => 'Card / Online Terminal',
                            'other' => 'Owner Capital / Other',
                            _ => 'Cash',
                          }),
                          onChanged: (val) =>
                              setDlgState(() => paymentMethod = val),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Description / Deposit Note'),
                        TextField(
                          controller: noteCtrl,
                          style: TextStyle(fontSize: 13, color: textPrimary),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'e.g. Cash top-up, Director loan, Bank profit...'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            filled: true,
                            fillColor: inputBg,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: borderCol)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    decoration: BoxDecoration(
                      color: inputBg,
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(16)),
                      border: Border(top: BorderSide(color: borderCol)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: dlgBg,
                            foregroundColor: textSecondary,
                            side: BorderSide(color: borderCol),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(PosLocalization.tr('Cancel'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: Text(PosLocalization.tr('Deposit Funds'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: isSubmitting
                              ? null
                              : () async {
                                  final amt = InputValidators.parseAmount(
                                      amountCtrl.text);
                                  if (amt <= 0 || !amt.isFinite) {
                                    AppToast.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text(
                                              'Please enter a valid deposit amount greater than 0.'),
                                          backgroundColor: Colors.red),
                                    );
                                    return;
                                  }
                                  final noteVal = noteCtrl.text.trim();
                                  setDlgState(() => isSubmitting = true);
                                  try {
                                    final db =
                                        await DatabaseService.initialize();
                                    await db.depositToAccount(
                                      accountId: acc.id!,
                                      amount: amt,
                                      note: noteVal,
                                      paymentMethod: paymentMethod,
                                    );
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    _load();
                                    if (mounted) {
                                      AppToast.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                              'Deposited ${CurrencyFormatter.exact((amt).toDouble(), currency: currency)} into ${acc.name}!'),
                                          backgroundColor:
                                              const Color(0xFF10B981),
                                        ),
                                      );
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      AppToast.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Deposit failed: $e'),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                    }
                                  } finally {
                                    if (ctx.mounted) {
                                      setDlgState(() => isSubmitting = false);
                                    }
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deleteTransfer(AccountTransfer t) async {
    final currency = widget.settings.currencySymbol;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(PosLocalization.tr('Reverse & Delete Fund Transfer?')),
        content: Text(
          'Are you sure you want to reverse transfer ${t.refNo}?\n\n'
          'This will restore ${CurrencyFormatter.exact((t.amount).toDouble(), currency: currency)} back to "${t.fromAccountName}" and '
          'deduct ${CurrencyFormatter.exact((t.amount).toDouble(), currency: currency)} from "${t.toAccountName}".',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(PosLocalization.tr('Cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(PosLocalization.tr('Reverse Transfer')),
          ),
        ],
      ),
    );

    if (confirmed == true && t.id != null) {
      final db = await DatabaseService.initialize();
      final ok = await db.deleteAccountTransfer(t.id!);
      if (ok) {
        _load();
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text('Transfer ${t.refNo} reversed and deleted.'),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      }
    }
  }

  void _showStatementDialog(PaymentAccount acc) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AccountStatementDialog(
        account: acc,
        settings: widget.settings,
        onAccountUpdated: _load,
      ),
    );
  }

  Future<void> _reconcileFromLedger() async {
    if (_reconciling) return;
    setState(() => _reconciling = true);
    try {
      final db = await DatabaseService.initialize();
      final updated = await db.reconcilePaymentAccountsFromLedger();
      await _load();
      if (!mounted) return;
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(updated > 0
              ? 'Reconciled $updated payment account(s) from ledger entries.'
              : 'All payment account balances already match their ledger.'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text('Reconciliation failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _reconciling = false);
      }
    }
  }

  Future<void> _showAdjustBalanceDialog(PaymentAccount acc) async {
    final flow = _accountFlows[acc.id] ?? const {};
    final rec = flow['received'] ?? 0.0;
    final paid = flow['paidOut'] ?? 0.0;
    final netFlow = rec - paid;
    final openingCtrl =
        TextEditingController(text: acc.openingBalance.toStringAsFixed(2));
    final currentCtrl =
        TextEditingController(text: acc.currentBalance.toStringAsFixed(2));
    final noteCtrl = TextEditingController();
    final currency = widget.settings.currencySymbol;
    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final parsedOpen =
              double.tryParse(openingCtrl.text.trim()) ?? acc.openingBalance;
          final ledgerCurrent = parsedOpen + netFlow;

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            title: Text(
              'Adjust Account Balance - ${acc.name}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Recorded Ledger Flow: +${CurrencyFormatter.exact(rec, currency: currency)} In / -${CurrencyFormatter.exact(paid, currency: currency)} Out',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Expected Balance (Opening + Net Flow): ${CurrencyFormatter.exact(ledgerCurrent, currency: currency)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _fieldLabel('Opening Balance ($currency)',
                        isRequired: true),
                    const SizedBox(height: 6),
                    TextField(
                      controller: openingCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    const SizedBox(height: 12),
                    _fieldLabel('Current Balance ($currency)',
                        isRequired: true),
                    const SizedBox(height: 6),
                    TextField(
                      controller: currentCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.sync_rounded, size: 15),
                          label: const Text('Match Opening + Net Flow',
                              style: TextStyle(fontSize: 11)),
                          onPressed: () {
                            final o = double.tryParse(openingCtrl.text.trim());
                            if (o != null && o.isFinite) {
                              currentCtrl.text =
                                  (o + netFlow).toStringAsFixed(2);
                              setDlgState(() {});
                            }
                          },
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.restart_alt_rounded, size: 15),
                          label: const Text('Reset Both to 0.00',
                              style: TextStyle(fontSize: 11)),
                          onPressed: () {
                            openingCtrl.text = '0.00';
                            currentCtrl.text = '0.00';
                            setDlgState(() {});
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _fieldLabel('Adjustment Note (Optional)'),
                    const SizedBox(height: 6),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        hintText:
                            'e.g. Correct opening balance / bank overdraft reset',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel')),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final newOpen =
                            double.tryParse(openingCtrl.text.trim());
                        final newCurr =
                            double.tryParse(currentCtrl.text.trim());
                        if (newOpen == null ||
                            !newOpen.isFinite ||
                            newCurr == null ||
                            !newCurr.isFinite) {
                          AppToast.of(context).showSnackBar(
                            const SnackBar(
                              content:
                                  Text('Please enter valid numeric balances.'),
                              backgroundColor: Colors.red,
                            ),
                          );
                          return;
                        }
                        setDlgState(() => isSubmitting = true);
                        try {
                          final db = await DatabaseService.initialize();
                          await db.updatePaymentAccountBalances(
                            accountId: acc.id!,
                            openingBalance: newOpen,
                            currentBalance: newCurr,
                            note: noteCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _load();
                          if (mounted) {
                            AppToast.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                    'Updated ${acc.name} balance to ${CurrencyFormatter.exact(newCurr, currency: currency)}.'),
                                backgroundColor: const Color(0xFF10B981),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            AppToast.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Failed to update balance: $e'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        } finally {
                          if (ctx.mounted) {
                            setDlgState(() => isSubmitting = false);
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(PosLocalization.tr('Save Balance')),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final currency = widget.settings.currencySymbol;
    final totalFunds = _accounts.fold(0.0, (sum, a) => sum + a.currentBalance);
    final mismatchedAccounts = _accounts.where((a) {
      final flow = _accountFlows[a.id] ?? const {};
      final rec = flow['received'] ?? 0.0;
      final paid = flow['paidOut'] ?? 0.0;
      final expected = a.openingBalance + rec - paid;
      return (expected - a.currentBalance).abs() > 0.01;
    }).toList();
    final negativeAccounts =
        _accounts.where((a) => a.currentBalance < -0.01).toList();

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PosLocalization.tr('Payment Accounts & Banking'),
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                          PosLocalization.tr(
                              'Manage cash drawers, bank accounts, POS merchant terminals, and double-entry transfers.'),
                          style: TextStyle(fontSize: 13, color: textSecondary)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(PosLocalization.tr('Add Account'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _showAddAccountDialog,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.sync_alt_rounded, size: 18),
                      label: Text(PosLocalization.tr('Transfer Funds'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _showTransferFundsDialog,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                _mini(
                    'Total Cash & Bank Balance',
                    CurrencyFormatter.exact((totalFunds).toDouble(),
                        currency: currency),
                    const Color(0xFF4F46E5)),
                const SizedBox(width: 12),
                _mini(
                    'Total Received (Inflow)',
                    CurrencyFormatter.exact(_totalReceived, currency: currency),
                    const Color(0xFF10B981)),
                const SizedBox(width: 12),
                _mini(
                    'Paid for Purchases',
                    CurrencyFormatter.exact(_totalPurchaseOut,
                        currency: currency),
                    const Color(0xFFD97706)),
                const SizedBox(width: 12),
                _mini(
                    'Paid for Expenses',
                    CurrencyFormatter.exact(_totalExpenseOut,
                        currency: currency),
                    const Color(0xFFEF4444)),
              ],
            ),
            if (mismatchedAccounts.isNotEmpty ||
                negativeAccounts.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF451A03).withValues(alpha: 0.45)
                      : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFFD97706)
                        : const Color(0xFFF59E0B),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Color(0xFFD97706), size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (mismatchedAccounts.isNotEmpty)
                            Text(
                              'Ledger Mismatch (${mismatchedAccounts.length} account(s)): Stored Current Balance does not match Opening + Received - Paid Out (can happen from older purges or manual adjustments).',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF92400E),
                              ),
                            ),
                          if (negativeAccounts.isNotEmpty)
                            Padding(
                              padding: EdgeInsets.only(
                                  top: mismatchedAccounts.isNotEmpty ? 4 : 0),
                              child: Text(
                                'Negative Balance: ${negativeAccounts.map((a) => '${a.name} (${CurrencyFormatter.exact(a.currentBalance, currency: currency)})').join(', ')} — occurs when purchases/expenses are paid from an account starting at 0.00. Use Adjust or Deposit to set the real balance.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? const Color(0xFFFCA5A5)
                                      : const Color(0xFFB91C1C),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (mismatchedAccounts.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFD97706),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                        ),
                        icon: _reconciling
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.sync_rounded, size: 16),
                        label: Text(
                          _reconciling
                              ? 'Reconciling...'
                              : 'Reconcile from Ledger',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        onPressed: _reconciling ? null : _reconcileFromLedger,
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            TabBar(
              controller: _tabController,
              labelColor: const Color(0xFF4F46E5),
              unselectedLabelColor: const Color(0xFF64748B),
              indicatorColor: const Color(0xFF4F46E5),
              indicatorWeight: 3,
              tabs: const [
                Tab(
                    icon: Icon(Icons.account_balance_wallet_outlined),
                    text: 'Payment Accounts'),
                Tab(
                    icon: Icon(Icons.history_outlined),
                    text: 'Transfer History'),
              ],
            ),
            const SizedBox(height: 16),
            _loading
                ? const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()))
                : SizedBox(
                    height: 520,
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        // Tab 1: Accounts List
                        Container(
                          decoration: BoxDecoration(
                            color:
                                isDark ? const Color(0xFF1E293B) : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                          ),
                          child: _accounts.isEmpty
                              ? Center(
                                  child: Text(PosLocalization.tr(
                                      'No payment accounts configured yet.')))
                              : SingleChildScrollView(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: DataTable(
                                      columnSpacing: 20,
                                      horizontalMargin: 16,
                                      dataRowMaxHeight: 56,
                                      headingRowColor: WidgetStateProperty.all(
                                          isDark
                                              ? const Color(0xFF0F172A)
                                              : const Color(0xFFF8FAFC)),
                                      columns: [
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'ACCOUNT NAME'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        const DataColumn(
                                            label: Text('TYPE',
                                                style: TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'CURRENT BALANCE'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'OPENING BALANCE'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'RECEIVED (IN)'),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF10B981)))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'PAID OUT (EXP/PUR)'),
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFFEF4444)))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'ACCOUNT / IBAN'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr('ACTIONS'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                      ],
                                      rows: _accounts.map((a) {
                                        final isCash = a.accountType == 'cash';
                                        final flow =
                                            _accountFlows[a.id] ?? const {};
                                        final rec = flow['received'] ?? 0.0;
                                        final paid = flow['paidOut'] ?? 0.0;
                                        final expected =
                                            a.openingBalance + rec - paid;
                                        final hasMismatch =
                                            (expected - a.currentBalance)
                                                    .abs() >
                                                0.01;
                                        return DataRow(cells: [
                                          DataCell(
                                            Row(
                                              children: [
                                                Icon(
                                                  isCash
                                                      ? Icons.money
                                                      : (a.accountType ==
                                                              'pos_terminal'
                                                          ? Icons.credit_card
                                                          : Icons
                                                              .account_balance),
                                                  size: 16,
                                                  color: isCash
                                                      ? const Color(0xFF10B981)
                                                      : const Color(0xFF004EEB),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(a.name,
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold)),
                                              ],
                                            ),
                                          ),
                                          DataCell(Text(
                                              a.accountType.toUpperCase(),
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight:
                                                      FontWeight.w600))),
                                          DataCell(
                                            Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  CurrencyFormatter.exact(
                                                      (a.currentBalance)
                                                          .toDouble(),
                                                      currency: currency),
                                                  style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color:
                                                          a.currentBalance < 0
                                                              ? const Color(
                                                                  0xFFEF4444)
                                                              : textPrimary,
                                                      fontSize: 13),
                                                ),
                                                if (hasMismatch)
                                                  Text(
                                                    'Ledger: ${CurrencyFormatter.exact(expected, currency: currency)}',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Color(0xFFD97706),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          DataCell(Text(
                                              CurrencyFormatter.exact(
                                                  (a.openingBalance).toDouble(),
                                                  currency: currency),
                                              style: const TextStyle(
                                                  fontSize: 12))),
                                          DataCell(Text(
                                            CurrencyFormatter.exact(rec,
                                                currency: currency),
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF10B981)),
                                          )),
                                          DataCell(Text(
                                            CurrencyFormatter.exact(paid,
                                                currency: currency),
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFFEF4444)),
                                          )),
                                          DataCell(Text(
                                              a.accountNumber.isNotEmpty
                                                  ? a.accountNumber
                                                  : '-',
                                              style: const TextStyle(
                                                  fontSize: 12))),
                                          DataCell(
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                ElevatedButton.icon(
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFFECFDF5),
                                                    foregroundColor:
                                                        const Color(0xFF059669),
                                                    elevation: 0,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        6)),
                                                  ),
                                                  icon: const Icon(
                                                      Icons
                                                          .arrow_downward_rounded,
                                                      size: 14),
                                                  label: Text(
                                                      PosLocalization.tr(
                                                          'Deposit'),
                                                      style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  onPressed: () =>
                                                      _showDepositDialog(a),
                                                ),
                                                const SizedBox(width: 6),
                                                ElevatedButton.icon(
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFFEFF6FF),
                                                    foregroundColor:
                                                        const Color(0xFF2563EB),
                                                    elevation: 0,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        6)),
                                                  ),
                                                  icon: const Icon(
                                                      Icons.sync_alt_rounded,
                                                      size: 14),
                                                  label: Text(
                                                      PosLocalization.tr(
                                                          'Transfer'),
                                                      style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  onPressed: () =>
                                                      _showTransferFundsDialog(
                                                          initialFromAccount:
                                                              a),
                                                ),
                                                const SizedBox(width: 6),
                                                ElevatedButton.icon(
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFFEEF2FF),
                                                    foregroundColor:
                                                        const Color(0xFF4F46E5),
                                                    elevation: 0,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        6)),
                                                  ),
                                                  icon: const Icon(
                                                      Icons
                                                          .receipt_long_rounded,
                                                      size: 14),
                                                  label: Text(
                                                      PosLocalization.tr(
                                                          'Statement'),
                                                      style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  onPressed: () =>
                                                      _showStatementDialog(a),
                                                ),
                                                const SizedBox(width: 6),
                                                ElevatedButton.icon(
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(0xFFFFFBEB),
                                                    foregroundColor:
                                                        const Color(0xFFB45309),
                                                    elevation: 0,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        6)),
                                                  ),
                                                  icon: const Icon(
                                                      Icons.tune_rounded,
                                                      size: 14),
                                                  label: Text(
                                                      PosLocalization.tr(
                                                          'Adjust'),
                                                      style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  onPressed: () =>
                                                      _showAdjustBalanceDialog(
                                                          a),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ]);
                                      }).toList(),
                                    ),
                                  ),
                                ),
                        ),

                        // Tab 2: Transfers History
                        Container(
                          decoration: BoxDecoration(
                            color:
                                isDark ? const Color(0xFF1E293B) : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                          ),
                          child: _transfers.isEmpty
                              ? Center(
                                  child: Text(PosLocalization.tr(
                                      'No fund transfers recorded yet.')))
                              : SingleChildScrollView(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: DataTable(
                                      headingRowColor: WidgetStateProperty.all(
                                          isDark
                                              ? const Color(0xFF0F172A)
                                              : const Color(0xFFF8FAFC)),
                                      columns: [
                                        const DataColumn(
                                            label: Text('DATE',
                                                style: TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr('REF NO'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'FROM ACCOUNT'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'TO ACCOUNT'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr(
                                                    'AMOUNT TRANSFERRED'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        const DataColumn(
                                            label: Text('NOTE',
                                                style: TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                        DataColumn(
                                            label: Text(
                                                PosLocalization.tr('ACTIONS'),
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.bold))),
                                      ],
                                      rows: _transfers.map((t) {
                                        return DataRow(cells: [
                                          DataCell(
                                              Text(t.date.split(' ').first)),
                                          DataCell(Text(t.refNo,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF004EEB)))),
                                          DataCell(Text(t.fromAccountName,
                                              style: const TextStyle(
                                                  color: Colors.red,
                                                  fontWeight:
                                                      FontWeight.w600))),
                                          DataCell(Text(t.toAccountName,
                                              style: const TextStyle(
                                                  color: Colors.green,
                                                  fontWeight:
                                                      FontWeight.w600))),
                                          DataCell(Text(
                                              CurrencyFormatter.exact(
                                                  (t.amount).toDouble(),
                                                  currency: currency),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.w900))),
                                          DataCell(Text(
                                              t.note.isNotEmpty ? t.note : '-',
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xFF64748B)))),
                                          DataCell(
                                            IconButton(
                                              icon: const Icon(
                                                  Icons.delete_outline_rounded,
                                                  size: 18,
                                                  color: Color(0xFFEF4444)),
                                              tooltip: PosLocalization.tr(
                                                  'Reverse & Delete Transfer'),
                                              onPressed: () =>
                                                  _deleteTransfer(t),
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
          ],
        ),
      ),
    );
  }

  Widget _mini(String label, String value, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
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
                    fontSize: 11,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(value,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }
}
