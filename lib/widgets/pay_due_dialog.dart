import 'package:flutter/material.dart';
import '../widgets/app_toast.dart';
import '../models/models.dart';
import '../services/database_service.dart';
import '../services/localization_service.dart';
import 'cheque_attachment_picker.dart';
import 'smart_menu_dropdown.dart';
import 'amount_in_words_preview.dart';
import '../utils/currency_formatter.dart';
import '../utils/input_validators.dart';

enum DuePaymentType {
  sale,
  purchase,
  contactCustomer,
  contactSupplier,
}

class PayDueDialog extends StatefulWidget {
  final BusinessSettings settings;
  final DuePaymentType type;
  final int entityId;
  final String reference;
  final String contactName;
  final int? contactId;
  final int? locationId;
  final double totalAmount;
  final double paidAmount;
  final double dueAmount;
  final VoidCallback? onPaymentSuccess;

  const PayDueDialog({
    super.key,
    required this.settings,
    required this.type,
    required this.entityId,
    required this.reference,
    required this.contactName,
    this.contactId,
    this.locationId,
    required this.totalAmount,
    required this.paidAmount,
    required this.dueAmount,
    this.onPaymentSuccess,
  });

  @override
  State<PayDueDialog> createState() => _PayDueDialogState();
}

class _PayDueDialogState extends State<PayDueDialog> {
  late TextEditingController _amountController;
  final TextEditingController _refController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _chequeNoController = TextEditingController();
  final TextEditingController _chequeBankController = TextEditingController();
  final TextEditingController _chequeDueDateController =
      TextEditingController();
  String _chequeDocumentPath = '';
  String _bankReceiptPath = '';

  String _paymentMethod =
      'cash'; // 'cash', 'card', 'bank_transfer', 'cheque', 'advance'
  String _accountName = 'Main Store Cash Drawer';
  List<PaymentAccount> _paymentAccounts = [];
  BusinessLocation? _location;
  double _supplierAdvanceBalance = 0.0;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: InputValidators.formatEditableAmount(widget.dueAmount),
    );
    _loadPaymentAccounts();
  }

  Future<void> _loadPaymentAccounts() async {
    try {
      final db = await DatabaseService.initialize();
      final accounts = await db.getPaymentAccounts(activeOnly: true);
      BusinessLocation? loc;
      if (widget.locationId != null && widget.locationId! > 0) {
        final locs = await db.getBusinessLocations();
        loc = locs.where((l) => l.id == widget.locationId).firstOrNull;
      }
      double advBal = 0.0;
      if (widget.type == DuePaymentType.purchase && widget.contactId != null) {
        final sup = await db.getContactById(widget.contactId!);
        if (sup != null && sup.balance < -0.005) {
          advBal = -sup.balance;
        }
      }
      if (mounted) {
        setState(() {
          _paymentAccounts = accounts;
          _location = loc;
          _supplierAdvanceBalance = advBal;
          _syncAccountForMethod(_paymentMethod);
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _amountController.dispose();
    _refController.dispose();
    _noteController.dispose();
    _chequeNoController.dispose();
    _chequeBankController.dispose();
    _chequeDueDateController.dispose();
    super.dispose();
  }

  double get _enteredAmount =>
      InputValidators.parseAmount(_amountController.text);
  bool get _isOverpayment => _enteredAmount > (widget.dueAmount + 0.005);
  bool get _isOutgoing =>
      widget.type == DuePaymentType.purchase ||
      widget.type == DuePaymentType.contactSupplier;

  List<PaymentAccount> get _filteredAccounts {
    if (_paymentAccounts.isEmpty) return const [];
    if (widget.type == DuePaymentType.purchase) {
      return _paymentAccounts;
    }
    final isCash = _paymentMethod == 'cash';
    final filtered = _paymentAccounts
        .where((a) => isCash
            ? a.accountType.toLowerCase() == 'cash'
            : a.accountType.toLowerCase() != 'cash')
        .toList();
    return filtered.isNotEmpty ? filtered : _paymentAccounts;
  }

  PaymentAccount? get _selectedAccount =>
      _filteredAccounts.where((a) => a.name == _accountName).firstOrNull;

  static const String _noneAccountKey = '__none__';

  bool get _isInsufficientBalance {
    if (widget.type == DuePaymentType.purchase) {
      return false;
    }
    if (!_isOutgoing ||
        _paymentMethod == 'cheque' ||
        _paymentMethod == 'advance') {
      return false;
    }
    final acc = _selectedAccount;
    if (acc == null) return false;
    return _enteredAmount > (acc.currentBalance + 0.005);
  }

  void _syncAccountForMethod(String method) {
    _paymentMethod = method;
    if (method == 'advance') return;
    final list = _filteredAccounts;
    final locDefaultId = _location?.defaultAccountIdForMethod(method);
    if (locDefaultId != null) {
      final locMatch = list.where((a) => a.id == locDefaultId).firstOrNull;
      if (locMatch != null) {
        _accountName = locMatch.name;
        return;
      }
    }
    if (widget.type == DuePaymentType.purchase) {
      _accountName = _noneAccountKey;
      return;
    }
    if (list.isEmpty) return;
    final isCash = method == 'cash';
    final typeMatch = list
        .where((a) => isCash
            ? a.accountType.toLowerCase() == 'cash'
            : a.accountType.toLowerCase() != 'cash')
        .firstOrNull;
    if (typeMatch != null) {
      _accountName = typeMatch.name;
    } else if (!list.any((a) => a.name == _accountName)) {
      _accountName = list.first.name;
    }
  }

  double get _remainingAfterPayment {
    final rem = widget.dueAmount - _enteredAmount;
    return rem > 0 ? rem : 0.0;
  }

  Future<void> _submitPayment() async {
    setState(() => _errorMessage = null);

    final amt = _enteredAmount;
    if (amt <= 0) {
      setState(() => _errorMessage = PosLocalization.tr(
          'Please enter a valid payment amount greater than zero.',
          settings: widget.settings));
      return;
    }
    if (amt > widget.dueAmount + 0.005) {
      setState(() => _errorMessage = PosLocalization.trParams(
            'Entered amount exceeds the outstanding balance ({currency}{due}).',
            {
              'currency': widget.settings.currencySymbol,
              'due': widget.dueAmount.toStringAsFixed(2),
            },
            settings: widget.settings,
          ));
      return;
    }

    final isCheque = _paymentMethod == 'cheque';
    final chequeNo = _chequeNoController.text.trim();
    final chequeBank = _chequeBankController.text.trim();
    final chequeDue = _chequeDueDateController.text.trim();
    if (isCheque) {
      if (chequeNo.isEmpty || chequeBank.isEmpty || chequeDue.isEmpty) {
        setState(() => _errorMessage = PosLocalization.tr(
            'Please enter Cheque Number, Bank Name, and Due Date (YYYY-MM-DD).',
            settings: widget.settings));
        return;
      }
      if (DateTime.tryParse(chequeDue) == null) {
        setState(() => _errorMessage = PosLocalization.tr(
            'Invalid Cheque Due Date. Please use YYYY-MM-DD format.',
            settings: widget.settings));
        return;
      }
    }

    final effectiveDocPath = isCheque
        ? _chequeDocumentPath
        : (_paymentMethod == 'bank_transfer' ? _bankReceiptPath : '');

    setState(() => _submitting = true);

    try {
      final db = await DatabaseService.initialize();

      switch (widget.type) {
        case DuePaymentType.sale:
          await db.settleSalePayment(
            saleId: widget.entityId,
            amountPaid: amt,
            paymentMethod: _paymentMethod,
            accountName: _accountName,
            refNo: _refController.text.trim(),
            note: _noteController.text.trim(),
            chequeNumber: isCheque ? chequeNo : '',
            bankName: isCheque ? chequeBank : '',
            chequeDueDate: isCheque ? chequeDue : '',
            documentPath: effectiveDocPath,
          );
          break;
        case DuePaymentType.purchase:
          final isNoneAccount = _accountName == _noneAccountKey;
          await db.settlePurchasePayment(
            purchaseId: widget.entityId,
            amountPaid: amt,
            paymentMethod: _paymentMethod,
            paymentAccountId: (_paymentMethod == 'advance' || isNoneAccount)
                ? null
                : _selectedAccount?.id,
            accountName: _paymentMethod == 'advance'
                ? 'Supplier Advance'
                : (isNoneAccount ? '' : _accountName),
            refNo: _refController.text.trim(),
            note: _noteController.text.trim(),
            chequeNumber: isCheque ? chequeNo : '',
            bankName: isCheque ? chequeBank : '',
            chequeDueDate: isCheque ? chequeDue : '',
            documentPath: effectiveDocPath,
          );
          break;
        case DuePaymentType.contactCustomer:
        case DuePaymentType.contactSupplier:
          if (widget.contactId != null) {
            await db.recordContactPayment(
              contactId: widget.contactId!,
              amount: amt,
              paymentMethod: _paymentMethod,
              transactionType: widget.type == DuePaymentType.contactCustomer
                  ? 'customer_payment'
                  : 'supplier_payment',
              accountName: _accountName,
              refNo: _refController.text.trim(),
              note: _noteController.text.trim(),
              chequeNumber: isCheque ? chequeNo : '',
              bankName: isCheque ? chequeBank : '',
              chequeDueDate: isCheque ? chequeDue : '',
              documentPath: effectiveDocPath,
            );
          }
          break;
      }

      if (mounted) {
        final toast = AppToast.of(context);
        Navigator.of(context).pop(true);
        widget.onPaymentSuccess?.call();
        toast.showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF059669),
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(PosLocalization.trParams(
                    _isOutgoing
                        ? 'Successfully paid {currency}{amount} to {name}!'
                        : 'Successfully collected {currency}{amount} for {name}!',
                    {
                      'currency': widget.settings.currencySymbol,
                      'amount': amt.toStringAsFixed(2),
                      'name': widget.contactName,
                    },
                    settings: widget.settings,
                  )),
                ),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _errorMessage = PosLocalization.trParams(
            'Error processing payment: {error}',
            {'error': '$e'},
            settings: widget.settings,
          );
        });
      }
    }
  }

  Widget _quickPctChip(String label, double ratio, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          side: BorderSide(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
        ),
        onPressed: () {
          setState(() {
            _amountController.text =
                InputValidators.formatEditableAmount(widget.dueAmount * ratio);
            _errorMessage = null;
          });
        },
        child: Text(label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 520,
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF059669).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.payments_rounded,
                              color: Color(0xFF059669), size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                PosLocalization.tr(
                                    'Settle Due / Pay Installment',
                                    settings: widget.settings),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                '${widget.contactName} • ${widget.reference}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Divider(
                  height: 24,
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),

              // Outstanding Balance Box
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF7F1D1D).withValues(alpha: 0.25)
                      : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF991B1B)
                        : const Color(0xFFFECACA),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr('TOTAL OUTSTANDING DUE',
                                settings: widget.settings),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: isDark
                                  ? const Color(0xFFFCA5A5)
                                  : const Color(0xFF991B1B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${PosLocalization.tr('Total', settings: widget.settings)}: ${CurrencyFormatter.exact((widget.totalAmount).toDouble(), currency: currency)} | ${PosLocalization.tr('Paid', settings: widget.settings)}: ${CurrencyFormatter.exact((widget.paidAmount).toDouble(), currency: currency)}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? const Color(0xFFE2E8F0)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          CurrencyFormatter.exact((widget.dueAmount).toDouble(),
                              currency: currency),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: isDark
                                ? const Color(0xFFF87171)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: Colors.red.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          color: Colors.red, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_errorMessage!,
                            style: const TextStyle(
                                color: Colors.red, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Amount to Collect / Pay Input
              Text(
                PosLocalization.tr(
                    _isOutgoing
                        ? 'AMOUNT TO PAY / SETTLE'
                        : 'AMOUNT TO COLLECT / SETTLE',
                    settings: widget.settings),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _amountController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: InputValidators.currencyInputFormatters,
                onChanged: (_) => setState(() => _errorMessage = null),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: _isOverpayment
                      ? const Color(0xFFEF4444)
                      : (isDark ? Colors.white : const Color(0xFF0F172A)),
                ),
                decoration: InputDecoration(
                  prefixText: '$currency ',
                  prefixStyle: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                        color: _isOverpayment
                            ? const Color(0xFFEF4444)
                            : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1))),
                  ),
                ),
              ),
              AmountInWordsPreview(
                amount: _enteredAmount,
                maxAmount: widget.dueAmount,
                settings: widget.settings,
              ),
              const SizedBox(height: 8),

              // Quick Percent Chips
              Row(
                children: [
                  _quickPctChip(
                      PosLocalization.tr('Full (100%)',
                          settings: widget.settings),
                      1.0,
                      isDark),
                  _quickPctChip('75%', 0.75, isDark),
                  _quickPctChip('50%', 0.5, isDark),
                  _quickPctChip('25%', 0.25, isDark),
                ],
              ),
              const SizedBox(height: 16),

              // Payment Method & Account
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr('PAYMENT METHOD',
                              settings: widget.settings),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SmartMenuDropdown<String>(
                          value: _paymentMethod,
                          items: [
                            'cash',
                            'card',
                            'bank_transfer',
                            'cheque',
                            if (widget.type == DuePaymentType.purchase &&
                                _supplierAdvanceBalance > 0.005)
                              'advance',
                          ],
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor:
                                isDark ? const Color(0xFF0F172A) : Colors.white,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          labelBuilder: (val) => switch (val) {
                            'card' => PosLocalization.tr('Card / POS',
                                settings: widget.settings),
                            'bank_transfer' => PosLocalization.tr(
                                'Bank Transfer',
                                settings: widget.settings),
                            'cheque' => PosLocalization.tr('Cheque',
                                settings: widget.settings),
                            'advance' =>
                              'Advance (${CurrencyFormatter.exact(_supplierAdvanceBalance, currency: '$currency ', settings: widget.settings)})',
                            _ => PosLocalization.tr('Cash',
                                settings: widget.settings),
                          },
                          onChanged: (val) =>
                              setState(() => _syncAccountForMethod(val)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr(
                              widget.type == DuePaymentType.purchase
                                  ? 'PAYMENT ACCOUNT'
                                  : (_isOutgoing
                                      ? (_paymentMethod == 'cash'
                                          ? 'CASH DRAWER ACCOUNT'
                                          : 'PAYING BANK ACCOUNT')
                                      : (_paymentMethod == 'cash'
                                          ? 'CASH DRAWER ACCOUNT'
                                          : 'RECEIVING BANK ACCOUNT')),
                              settings: widget.settings),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Opacity(
                          opacity: _paymentMethod == 'advance' ? 0.55 : 1.0,
                          child: IgnorePointer(
                            ignoring: _paymentMethod == 'advance',
                            child: SmartMenuDropdown<String>(
                              value: widget.type == DuePaymentType.purchase &&
                                      _accountName == _noneAccountKey
                                  ? _noneAccountKey
                                  : (_filteredAccounts
                                          .any((a) => a.name == _accountName)
                                      ? _accountName
                                      : (widget.type == DuePaymentType.purchase
                                          ? _noneAccountKey
                                          : (_filteredAccounts.isNotEmpty
                                              ? _filteredAccounts.first.name
                                              : _accountName))),
                              items: widget.type == DuePaymentType.purchase
                                  ? [
                                      _noneAccountKey,
                                      ..._filteredAccounts.map((a) => a.name),
                                    ]
                                  : (_filteredAccounts.isNotEmpty
                                      ? _filteredAccounts
                                          .map((a) => a.name)
                                          .toList()
                                      : const [
                                          'Main Store Cash Drawer',
                                          'Primary Bank Account',
                                        ]),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF0F172A)
                                    : Colors.white,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              labelBuilder: (val) {
                                if (_paymentMethod == 'advance') {
                                  return 'Supplier Advance Balance';
                                }
                                if (val == _noneAccountKey) {
                                  return 'None (No Payment Account)';
                                }
                                final acc = _paymentAccounts
                                    .where((a) => a.name == val)
                                    .firstOrNull;
                                if (acc != null) {
                                  return '${acc.name} (${CurrencyFormatter.exact(acc.currentBalance, currency: currency, settings: widget.settings)})';
                                }
                                return PosLocalization.tr(val,
                                    settings: widget.settings);
                              },
                              onChanged: (val) =>
                                  setState(() => _accountName = val),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_isInsufficientBalance && _selectedAccount != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.account_balance_wallet_outlined,
                          color: Color(0xFFEF4444), size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Insufficient balance in "${_selectedAccount!.name}"! Available: ${CurrencyFormatter.exact(_selectedAccount!.currentBalance, currency: currency, settings: widget.settings)}. Deposit funds or switch account.',
                          style: const TextStyle(
                            color: Color(0xFFEF4444),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_paymentMethod == 'cheque') ...[
                const SizedBox(height: 12),
                Text(
                  PosLocalization.tr('CHEQUE DETAILS (REQUIRED FOR CLEARING)',
                      settings: widget.settings),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _chequeNoController,
                        onChanged: (_) => setState(() => _errorMessage = null),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Cheque No.',
                              settings: widget.settings),
                          isDense: true,
                          filled: true,
                          fillColor:
                              isDark ? const Color(0xFF0F172A) : Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _chequeBankController,
                        onChanged: (_) => setState(() => _errorMessage = null),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Bank Name',
                              settings: widget.settings),
                          isDense: true,
                          filled: true,
                          fillColor:
                              isDark ? const Color(0xFF0F172A) : Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _chequeDueDateController,
                        onChanged: (_) => setState(() => _errorMessage = null),
                        decoration: InputDecoration(
                          hintText: 'YYYY-MM-DD',
                          isDense: true,
                          filled: true,
                          fillColor:
                              isDark ? const Color(0xFF0F172A) : Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ChequeAttachmentPicker(
                  documentPath: _chequeDocumentPath,
                  settings: widget.settings,
                  onChanged: (path) =>
                      setState(() => _chequeDocumentPath = path),
                ),
              ],
              if (_paymentMethod == 'bank_transfer') ...[
                const SizedBox(height: 12),
                ChequeAttachmentPicker(
                  documentPath: _bankReceiptPath,
                  settings: widget.settings,
                  buttonLabel: 'Attach Bank / Transfer Receipt (Optional)',
                  previewTooltip: 'Preview Receipt',
                  onChanged: (path) => setState(() => _bankReceiptPath = path),
                ),
              ],
              const SizedBox(height: 14),

              // Reference No & Note
              Text(
                PosLocalization.tr('TRANSACTION REFERENCE / NOTE',
                    settings: widget.settings),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _refController,
                decoration: InputDecoration(
                  hintText: PosLocalization.tr(
                      'e.g. Bank Ref #, Receipt #, or Cheque #',
                      settings: widget.settings),
                  isDense: true,
                  filled: true,
                  fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(height: 16),

              // Remaining Due Preview
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      PosLocalization.tr('Remaining Balance After Payment:',
                          settings: widget.settings),
                      style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                    ),
                    Text(
                      CurrencyFormatter.exact(
                          (_remainingAfterPayment).toDouble(),
                          currency: currency),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: _remainingAfterPayment == 0
                            ? Colors.green
                            : Colors.amber[700],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Submit & Cancel Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed:
                        _submitting ? null : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    child: Text(PosLocalization.tr('Cancel',
                        settings: widget.settings)),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(
                      _submitting
                          ? PosLocalization.tr('RECORDING...',
                              settings: widget.settings)
                          : PosLocalization.tr('RECORD PAYMENT',
                              settings: widget.settings),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: (_submitting ||
                            _enteredAmount <= 0 ||
                            _isOverpayment ||
                            _isInsufficientBalance)
                        ? null
                        : _submitPayment,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
