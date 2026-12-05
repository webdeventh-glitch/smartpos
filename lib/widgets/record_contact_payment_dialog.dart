import 'package:flutter/material.dart';
import '../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import '../models/models.dart';
import '../services/database_service.dart';
import '../services/localization_service.dart';
import '../services/number_to_words_service.dart';
import '../services/regional_data_service.dart';
import 'cheque_attachment_picker.dart';
import 'smart_menu_dropdown.dart';
import '../utils/currency_formatter.dart';
import '../utils/input_validators.dart';
import 'amount_in_words_preview.dart';

/// Enterprise Add / Record Payment Modal
/// Supports real-time Amount in Words, Financial Overview Cards,
/// Date-Time Picker, Document Attachment, and Bilingual Labels.
class RecordContactPaymentDialog extends StatefulWidget {
  final Contact contact;
  final String contactType; // 'customer' or 'supplier'
  final BusinessSettings settings;
  final double? initialAmount;
  final double? totalDebit;
  final double? totalCredit;
  final double? openingBalance;
  final double? closingBalance;
  final VoidCallback? onPaymentRecorded;

  const RecordContactPaymentDialog({
    super.key,
    required this.contact,
    required this.contactType,
    required this.settings,
    this.initialAmount,
    this.totalDebit,
    this.totalCredit,
    this.openingBalance,
    this.closingBalance,
    this.onPaymentRecorded,
  });

  /// Static helper to display this dialog with clean backdrop and responsive constraints
  static Future<bool?> show(
    BuildContext context, {
    required Contact contact,
    required String contactType,
    required BusinessSettings settings,
    double? initialAmount,
    double? totalDebit,
    double? totalCredit,
    double? openingBalance,
    double? closingBalance,
    VoidCallback? onPaymentRecorded,
  }) async {
    if (contactType.toLowerCase() == 'customer' && contact.isWalkIn) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
            'Walk-in customers do not have a Khata due payment account.',
            settings: settings,
          )),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      return false;
    }
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => RecordContactPaymentDialog(
        contact: contact,
        contactType: contactType,
        settings: settings,
        initialAmount: initialAmount,
        totalDebit: totalDebit,
        totalCredit: totalCredit,
        openingBalance: openingBalance,
        closingBalance: closingBalance,
        onPaymentRecorded: onPaymentRecorded,
      ),
    );
  }

  @override
  State<RecordContactPaymentDialog> createState() =>
      _RecordContactPaymentDialogState();
}

class _RecordContactPaymentDialogState
    extends State<RecordContactPaymentDialog> {
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _representativeCtrl;
  final TextEditingController _chequeNoCtrl = TextEditingController();
  final TextEditingController _chequeBankCtrl = TextEditingController();
  final TextEditingController _chequeDueDateCtrl = TextEditingController();
  String _paymentMethod = 'cash';
  DateTime _selectedDate = DateTime.now();
  String? _attachedDocumentPath;
  bool _isSaving = false;
  String _nextRefNo = '';

  // Financial statistics
  double? _totalDebit;
  double? _totalCredit;
  double? _openingBalance;
  double? _closingBalance;
  bool _loadingStats = false;

  @override
  void initState() {
    super.initState();
    final defaultAmt = widget.initialAmount ??
        (widget.contact.balance > 0 ? widget.contact.balance : 0.0);
    _amountCtrl = TextEditingController(
        text: defaultAmt > 0
            ? InputValidators.formatEditableAmount(defaultAmt)
            : '');
    _noteCtrl = TextEditingController();
    _representativeCtrl = TextEditingController();

    _totalDebit = widget.totalDebit;
    _totalCredit = widget.totalCredit;
    _openingBalance = widget.openingBalance;
    _closingBalance = widget.closingBalance ?? widget.contact.balance;

    _initRefAndStats();
  }

  Future<void> _initRefAndStats() async {
    final db = await DatabaseService.initialize();
    final ref = await db.generateNextPaymentRef();
    if (mounted) {
      setState(() => _nextRefNo = ref);
    }

    if (_totalDebit == null ||
        _totalCredit == null ||
        _openingBalance == null) {
      setState(() => _loadingStats = true);
      try {
        final res = await db.getContactLedger(
          contactId: widget.contact.id!,
          contactType: widget.contactType,
        );
        if (mounted) {
          setState(() {
            _totalDebit = (res['totalDebit'] as num?)?.toDouble() ?? 0.0;
            _totalCredit = (res['totalCredit'] as num?)?.toDouble() ?? 0.0;
            _openingBalance =
                (res['openingBalance'] as num?)?.toDouble() ?? 0.0;
            _closingBalance = (res['closingBalance'] as num?)?.toDouble() ??
                widget.contact.balance;
            _loadingStats = false;
          });
        }
      } catch (e) {
        if (mounted) setState(() => _loadingStats = false);
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _representativeCtrl.dispose();
    _chequeNoCtrl.dispose();
    _chequeBankCtrl.dispose();
    _chequeDueDateCtrl.dispose();
    super.dispose();
  }

  bool get _isCustomer => widget.contactType.toLowerCase() == 'customer';
  bool get _hasSecondary => widget.settings.hasEffectiveSecondaryLanguage;
  String get _secLang => widget.settings.secondaryLanguage;

  Future<void> _pickDateTime() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_selectedDate),
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _selectedDate = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  Future<void> _chooseDocument() async {
    final picked = await NativeFileHelper.pickPaymentDocument();
    if (picked != null && mounted) {
      setState(() {
        _attachedDocumentPath = picked;
      });
    }
  }

  void _setAmount(double val) {
    setState(() {
      _amountCtrl.text =
          val > 0 ? InputValidators.formatEditableAmount(val) : '';
    });
  }

  Future<void> _savePayment() async {
    final rawAmt = InputValidators.parseAmount(_amountCtrl.text);
    if (rawAmt <= 0) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Please enter a valid payment amount greater than zero.',
              settings: widget.settings)),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final isCheque = _paymentMethod == 'cheque';
    final chequeNo = _chequeNoCtrl.text.trim();
    final chequeBank = _chequeBankCtrl.text.trim();
    final chequeDue = _chequeDueDateCtrl.text.trim();
    if (isCheque) {
      if (chequeNo.isEmpty || chequeBank.isEmpty || chequeDue.isEmpty) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.tr(
                'Please enter Cheque Number, Bank Name, and Due Date (YYYY-MM-DD).',
                settings: widget.settings)),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
      if (DateTime.tryParse(chequeDue) == null) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.tr(
                'Invalid Cheque Due Date. Please use YYYY-MM-DD format.',
                settings: widget.settings)),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
    }

    setState(() => _isSaving = true);
    try {
      final db = await DatabaseService.initialize();
      final ref = _nextRefNo.isNotEmpty
          ? _nextRefNo
          : await db.generateNextPaymentRef();

      final payment = ContactPayment(
        contactId: widget.contact.id!,
        contactName: widget.contact.name,
        paymentType: _isCustomer ? 'receive' : 'pay',
        amount: rawAmt,
        paymentMethod: _paymentMethod,
        date: DateFormat('yyyy-MM-dd HH:mm:ss').format(_selectedDate),
        refNo: ref,
        note: _noteCtrl.text.trim(),
        representativeName: _representativeCtrl.text.trim(),
        documentPath: _attachedDocumentPath,
        chequeNumber: isCheque ? chequeNo : '',
        bankName: isCheque ? chequeBank : '',
        chequeDueDate: isCheque ? chequeDue : '',
      );

      await db.addContactPayment(payment);

      if (mounted) {
        Navigator.pop(context, true);
        widget.onPaymentRecorded?.call();

        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    PosLocalization.trParams(
                      _isCustomer
                          ? 'Received {currency} {amount} for {name} successfully!'
                          : 'Paid {currency} {amount} for {name} successfully!',
                      {
                        'currency': widget.settings.currencySymbol,
                        'amount': rawAmt.toStringAsFixed(2),
                        'name': widget.contact.name,
                      },
                      settings: widget.settings,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF059669),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.trParams(
              'Failed to save payment: {error}',
              {'error': '$e'},
              settings: widget.settings,
            )),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cur = widget.settings.currencySymbol;
    final curCode = widget.settings.currencyCode;
    final wordsLang = widget.settings.activePrimaryLanguage;

    final parsedAmount = InputValidators.parseAmount(_amountCtrl.text);
    final amountWords = NumberToWordsService.convert(
      parsedAmount,
      language: wordsLang,
      currencySymbol: cur,
      currencyCode: curCode,
    );

    String? secondaryAmountWords;
    if (_hasSecondary && _secLang != wordsLang) {
      secondaryAmountWords = NumberToWordsService.convert(
        parsedAmount,
        language: _secLang,
        currencySymbol: cur,
        currencyCode: curCode,
      );
    }

    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final totalDebitVal =
        _totalDebit ?? (_isCustomer ? widget.contact.balance : 0.0);
    final totalCreditVal = _totalCredit ?? 0.0;
    final totalDueVal = _closingBalance ?? widget.contact.balance;
    final openingBalVal = _openingBalance ?? 0.0;
    final openingBalDueVal = openingBalVal > 0 ? openingBalVal : 0.0;

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 860),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Header Bar
            _buildHeader(isDark, textPrimary, textSecondary),
            const Divider(height: 1, thickness: 1),

            // 2. Scrollable Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Info Row (Customer Info + Financial Summary Cards)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 580;
                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: _buildCustomerCard(cardBg, borderColor,
                                    textPrimary, textSecondary),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                flex: 6,
                                child: _buildFinancialOverviewCard(
                                  cur: cur,
                                  totalDebit: totalDebitVal,
                                  totalCredit: totalCreditVal,
                                  totalDue: totalDueVal,
                                  openingBalance: openingBalVal,
                                  openingBalanceDue: openingBalDueVal,
                                  cardBg: cardBg,
                                  borderColor: borderColor,
                                  textPrimary: textPrimary,
                                  textSecondary: textSecondary,
                                ),
                              ),
                            ],
                          );
                        } else {
                          return Column(
                            children: [
                              _buildCustomerCard(cardBg, borderColor,
                                  textPrimary, textSecondary),
                              const SizedBox(height: 12),
                              _buildFinancialOverviewCard(
                                cur: cur,
                                totalDebit: totalDebitVal,
                                totalCredit: totalCreditVal,
                                totalDue: totalDueVal,
                                openingBalance: openingBalVal,
                                openingBalanceDue: openingBalDueVal,
                                cardBg: cardBg,
                                borderColor: borderColor,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                              ),
                            ],
                          );
                        }
                      },
                    ),

                    const SizedBox(height: 20),

                    // 3-Column Form Fields (Payment Method, Paid on, Amount)
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isThreeCol = constraints.maxWidth > 650;
                        if (isThreeCol) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                  child: _buildPaymentMethodField(isDark,
                                      textPrimary, textSecondary, borderColor)),
                              const SizedBox(width: 14),
                              Expanded(
                                  child: _buildPaidOnField(isDark, textPrimary,
                                      textSecondary, borderColor)),
                              const SizedBox(width: 14),
                              Expanded(
                                  child: _buildAmountField(
                                      cur,
                                      totalDueVal,
                                      isDark,
                                      textPrimary,
                                      textSecondary,
                                      borderColor)),
                            ],
                          );
                        } else {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildPaymentMethodField(isDark, textPrimary,
                                  textSecondary, borderColor),
                              const SizedBox(height: 14),
                              _buildPaidOnField(isDark, textPrimary,
                                  textSecondary, borderColor),
                              const SizedBox(height: 14),
                              _buildAmountField(cur, totalDueVal, isDark,
                                  textPrimary, textSecondary, borderColor),
                            ],
                          );
                        }
                      },
                    ),

                    const SizedBox(height: 16),

                    if (_paymentMethod == 'cheque') ...[
                      Text(
                        PosLocalization.tr(
                            'CHEQUE DETAILS (REQUIRED FOR CLEARING)',
                            settings: widget.settings),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _chequeNoCtrl,
                              decoration: InputDecoration(
                                hintText: PosLocalization.tr('Cheque No.',
                                    settings: widget.settings),
                                isDense: true,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(6)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _chequeBankCtrl,
                              decoration: InputDecoration(
                                hintText: PosLocalization.tr('Bank Name',
                                    settings: widget.settings),
                                isDense: true,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(6)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _chequeDueDateCtrl,
                              decoration: InputDecoration(
                                hintText: 'YYYY-MM-DD',
                                isDense: true,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(6)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Live Amount in Words Showcase Banner
                    _buildAmountInWordsBanner(
                      parsedAmount: parsedAmount,
                      primaryWords: amountWords,
                      secondaryWords: secondaryAmountWords,
                      cur: cur,
                      isDark: isDark,
                      textPrimary: textPrimary,
                      textSecondary: textSecondary,
                    ),

                    const SizedBox(height: 20),

                    // Attach Document Section
                    _buildAttachDocumentSection(
                        isDark, textPrimary, textSecondary, borderColor),

                    const SizedBox(height: 20),

                    // Party Salesman / Cashier / Representative (for audit trail)
                    _buildRepresentativeField(
                        isDark, textPrimary, textSecondary, borderColor),

                    const SizedBox(height: 16),

                    // Payment Note Multi-line Text Area
                    _buildPaymentNoteField(
                        isDark, textPrimary, textSecondary, borderColor),
                  ],
                ),
              ),
            ),

            const Divider(height: 1, thickness: 1),

            // 3. Footer Action Buttons
            _buildFooter(isDark, textSecondary),
          ],
        ),
      ),
    );
  }

  /// 1. Top Header
  Widget _buildHeader(bool isDark, Color textPrimary, Color textSecondary) {
    final titleKey = _isCustomer ? 'Add Payment' : 'Pay Supplier';
    final primaryTitle =
        PosLocalization.trPrimary(titleKey, settings: widget.settings);
    final secondarySubtitle =
        PosLocalization.trSecondary(titleKey, settings: widget.settings);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF059669).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.payments_rounded,
                    color: Color(0xFF059669), size: 22),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    primaryTitle,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  if (secondarySubtitle != null)
                    Text(
                      secondarySubtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ],
          ),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: Icon(Icons.close_rounded, color: textSecondary, size: 22),
            tooltip: PosLocalization.tr('Close', settings: widget.settings),
            hoverColor: isDark ? Colors.white10 : Colors.black12,
            splashRadius: 20,
          ),
        ],
      ),
    );
  }

  /// Customer Info Card
  Widget _buildCustomerCard(
      Color cardBg, Color borderColor, Color textPrimary, Color textSecondary) {
    final partyLabel = PosLocalization.tr(
        _isCustomer ? 'Customer name' : 'Supplier name',
        settings: widget.settings);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '$partyLabel: ',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: textPrimary),
              ),
              Expanded(
                child: Text(
                  widget.contact.name,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: textPrimary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (widget.contact.businessName != null &&
              widget.contact.businessName!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  '${PosLocalization.tr('Business:', settings: widget.settings)} ',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: textSecondary),
                ),
                Expanded(
                  child: Text(
                    widget.contact.businessName!,
                    style: TextStyle(fontSize: 12, color: textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          if (widget.contact.phone.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  '${PosLocalization.tr('Phone:', settings: widget.settings)} ',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: textSecondary),
                ),
                Expanded(
                  child: Text(
                    widget.contact.phone,
                    style: TextStyle(fontSize: 12, color: textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '${PosLocalization.tr('Khata Code:', settings: widget.settings)} ',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: textSecondary),
              ),
              Text(
                '#${_isCustomer ? "CUST" : "SUPP"}-${widget.contact.id}',
                style: const TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0284C7)),
              ),
            ],
          ),
          if (widget.contact.address.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${PosLocalization.tr('Address:', settings: widget.settings)} ',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: textSecondary),
                ),
                Expanded(
                  child: Text(
                    widget.contact.address,
                    style: TextStyle(fontSize: 12, color: textSecondary),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Financial Overview Metrics Card
  Widget _buildFinancialOverviewCard({
    required String cur,
    required double totalDebit,
    required double totalCredit,
    required double totalDue,
    required double openingBalance,
    required double openingBalanceDue,
    required Color cardBg,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    // Customer ledger: Debit = Sales (billed), Credit = Payments (settled)
    // Supplier ledger: Credit = Purchases (billed), Debit = Payments (settled)
    final totalBilled = _isCustomer ? totalDebit : totalCredit;
    final totalSettled = _isCustomer ? totalCredit : totalDebit;
    final saleDue =
        totalBilled > totalSettled ? (totalBilled - totalSettled) : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: _loadingStats
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(16.0),
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Color(0xFF059669)),
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _financeRow(
                  label: PosLocalization.tr(
                      _isCustomer ? 'Total Sale:' : 'Total Purchase:',
                      settings: widget.settings),
                  value: '$cur ${NumberFormat('#,##0.00').format(totalBilled)}',
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(height: 4),
                _financeRow(
                  label: PosLocalization.tr('Total Paid:',
                      settings: widget.settings),
                  value:
                      '$cur ${NumberFormat('#,##0.00').format(totalSettled)}',
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  valueColor: const Color(0xFF059669),
                ),
                const SizedBox(height: 4),
                _financeRow(
                  label: PosLocalization.tr(
                      _isCustomer ? 'Total Sale Due:' : 'Total Purchase Due:',
                      settings: widget.settings),
                  value:
                      '$cur ${NumberFormat('#,##0.00').format(saleDue > 0 ? saleDue : totalDue)}',
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  valueColor: (saleDue > 0 || totalDue > 0)
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF059669),
                  isBold: true,
                ),
                const SizedBox(height: 4),
                _financeRow(
                  label: PosLocalization.tr('Opening Balance:',
                      settings: widget.settings),
                  value:
                      '$cur ${NumberFormat('#,##0.00').format(openingBalance)}',
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(height: 4),
                _financeRow(
                  label: PosLocalization.tr('Opening Balance Due:',
                      settings: widget.settings),
                  value:
                      '$cur ${NumberFormat('#,##0.00').format(openingBalanceDue)}',
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              ],
            ),
    );
  }

  Widget _financeRow({
    required String label,
    required String value,
    required Color textPrimary,
    required Color textSecondary,
    Color? valueColor,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: textPrimary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: valueColor ?? textPrimary,
          ),
        ),
      ],
    );
  }

  /// Field 1: Payment Method Dropdown
  Widget _buildPaymentMethodField(
      bool isDark, Color textPrimary, Color textSecondary, Color borderColor) {
    final label =
        '${PosLocalization.tr('Payment Method', settings: widget.settings)}:*';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
        const SizedBox(height: 6),
        SmartMenuDropdown<String>(
          value: _paymentMethod,
          items: const ['cash', 'bank_transfer', 'card', 'cheque'],
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: borderColor),
            ),
          ),
          labelBuilder: (val) => PosLocalization.tr(
            switch (val) {
              'bank_transfer' => 'Bank',
              'card' => 'Card',
              'cheque' => 'Cheque',
              _ => 'Cash',
            },
            settings: widget.settings,
          ),
          selectedBuilder: (context, val) => _buildMethodOptionRow(val),
          itemBuilder: (context, val, _) => _buildMethodOptionRow(val),
          onChanged: (val) => setState(() => _paymentMethod = val),
        ),
      ],
    );
  }

  Widget _buildMethodOptionRow(String value) {
    final (icon, titleKey) = switch (value) {
      'bank_transfer' => (Icons.account_balance_rounded, 'Bank'),
      'card' => (Icons.credit_card_rounded, 'Card'),
      'cheque' => (Icons.receipt_long_rounded, 'Cheque'),
      _ => (Icons.money_rounded, 'Cash'),
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFF059669)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            PosLocalization.tr(titleKey, settings: widget.settings),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  /// Field 2: Paid On Interactive Date & Time Picker
  Widget _buildPaidOnField(
      bool isDark, Color textPrimary, Color textSecondary, Color borderColor) {
    final label =
        '${PosLocalization.tr('Paid on', settings: widget.settings)}:*';

    final formatted = DateFormat('dd/MM/yyyy HH:mm').format(_selectedDate);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
        const SizedBox(height: 6),
        InkWell(
          onTap: _pickDateTime,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              border: Border.all(color: borderColor),
              borderRadius: BorderRadius.circular(6),
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 44,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                    border: Border(right: BorderSide(color: borderColor)),
                  ),
                  child: const Icon(Icons.calendar_month_outlined,
                      size: 18, color: Color(0xFF0284C7)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    formatted,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.edit_calendar_rounded,
                      size: 16, color: textSecondary),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Field 3: Amount Field with Quick Fill Chips
  Widget _buildAmountField(String cur, double totalDue, bool isDark,
      Color textPrimary, Color textSecondary, Color borderColor) {
    final label =
        '${PosLocalization.tr('Amount', settings: widget.settings)}:*';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
        const SizedBox(height: 6),
        Container(
          height: 44,
          decoration: BoxDecoration(
            border: Border.all(color: borderColor),
            borderRadius: BorderRadius.circular(6),
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 44,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                  border: Border(right: BorderSide(color: borderColor)),
                ),
                child: Center(
                  child: Text(
                    cur,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF059669)),
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: InputValidators.currencyInputFormatters,
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: textPrimary),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    hintText: '0.00',
                  ),
                  onChanged: (val) {
                    setState(() {}); // Triggers live Amount in Words update
                  },
                ),
              ),
            ],
          ),
        ),
        AmountInWordsPreview(
          amount: InputValidators.parseAmount(_amountCtrl.text),
          maxAmount: totalDue > 0 ? totalDue : null,
          settings: widget.settings,
        ),
        if (totalDue > 0) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _buildQuickChip(
                label:
                    '${PosLocalization.tr('Full Due', settings: widget.settings)} ($cur ${CurrencyFormatter.count((totalDue).round())})',
                onTap: () => _setAmount(totalDue),
                isDark: isDark,
              ),
              _buildQuickChip(
                label: '50%',
                onTap: () => _setAmount(totalDue / 2),
                isDark: isDark,
              ),
              _buildQuickChip(
                label: PosLocalization.tr('Clear', settings: widget.settings),
                onTap: () => _setAmount(0.0),
                isDark: isDark,
                color: Colors.redAccent.withValues(alpha: 0.15),
                textColor: Colors.redAccent,
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildQuickChip({
    required String label,
    required VoidCallback onTap,
    required bool isDark,
    Color? color,
    Color? textColor,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color ?? (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: textColor ??
                (isDark ? Colors.white70 : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  /// Live Amount In Words Banner
  Widget _buildAmountInWordsBanner({
    required double parsedAmount,
    required String primaryWords,
    required String? secondaryWords,
    required String cur,
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final hasVal = parsedAmount > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: hasVal
            ? (isDark
                ? const Color(0xFF064E3B).withValues(alpha: 0.35)
                : const Color(0xFFF0FDF4))
            : (isDark ? Colors.white10 : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: hasVal
              ? const Color(0xFF10B981).withValues(alpha: 0.5)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: hasVal
                  ? const Color(0xFF10B981).withValues(alpha: 0.2)
                  : Colors.grey.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.record_voice_over_outlined,
              size: 16,
              color: hasVal ? const Color(0xFF059669) : textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${PosLocalization.tr('Amount in Words:', settings: widget.settings)} ',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: hasVal ? const Color(0xFF059669) : textSecondary,
                      ),
                    ),
                    if (hasVal)
                      Text(
                        '(${CurrencyFormatter.exact((parsedAmount).toDouble(), currency: cur)})',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: textSecondary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  hasVal
                      ? primaryWords
                      : PosLocalization.tr(
                          'Enter payment amount above to view in words...',
                          settings: widget.settings),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: hasVal ? FontWeight.bold : FontWeight.normal,
                    color: hasVal ? textPrimary : textSecondary,
                    fontStyle: hasVal ? FontStyle.normal : FontStyle.italic,
                  ),
                ),
                if (hasVal &&
                    secondaryWords != null &&
                    secondaryWords.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    secondaryWords,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: hasVal ? const Color(0xFF059669) : textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Attach Document
  Widget _buildAttachDocumentSection(
      bool isDark, Color textPrimary, Color textSecondary, Color borderColor) {
    final label =
        '${PosLocalization.tr('Attach Document', settings: widget.settings)}:';

    final hasFile =
        _attachedDocumentPath != null && _attachedDocumentPath!.isNotEmpty;
    final filename = hasFile
        ? p.basename(_attachedDocumentPath!)
        : PosLocalization.tr('No file chosen', settings: widget.settings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
        const SizedBox(height: 8),
        Row(
          children: [
            ElevatedButton.icon(
              onPressed: _chooseDocument,
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isDark ? const Color(0xFF334155) : const Color(0xFF475569),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6)),
                elevation: 0,
              ),
              icon: const Icon(Icons.attach_file_rounded, size: 16),
              label: Text(
                  PosLocalization.tr('Choose File', settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: hasFile
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF059669).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline,
                              size: 16, color: Color(0xFF059669)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              filename,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF065F46),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          InkWell(
                            onTap: () => showChequeAttachmentPreviewDialog(
                              context,
                              documentPath: _attachedDocumentPath!,
                              settings: widget.settings,
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(4.0),
                              child: Icon(Icons.visibility_outlined,
                                  size: 16, color: Color(0xFF0038B8)),
                            ),
                          ),
                          InkWell(
                            onTap: () =>
                                setState(() => _attachedDocumentPath = null),
                            child: const Padding(
                              padding: EdgeInsets.all(2.0),
                              child: Icon(Icons.close_rounded,
                                  size: 16, color: Colors.redAccent),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Text(
                      PosLocalization.tr('No file chosen',
                          settings: widget.settings),
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          PosLocalization.tr(
              'Allowed File: .pdf, .csv, .zip, .doc, .docx, .jpeg, .jpg, .png',
              settings: widget.settings),
          style: TextStyle(fontSize: 11, color: textSecondary),
        ),
      ],
    );
  }

  /// Party Representative / Salesman / Cashier Field (Audit)
  Widget _buildRepresentativeField(
      bool isDark, Color textPrimary, Color textSecondary, Color borderColor) {
    final labelText = PosLocalization.tr(
      _isCustomer
          ? 'Received From / Brought By (Salesman / Cashier Name)'
          : 'Paid To / Collected By (Salesman / Cashier Name)',
      settings: widget.settings,
    );
    final hint = PosLocalization.tr(
      _isCustomer
          ? 'Optional: Party salesman/cashier who brought the cash or payment...'
          : 'Optional: Supplier salesman/cashier who received the payment...',
      settings: widget.settings,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$labelText:',
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
        const SizedBox(height: 6),
        TextField(
          controller: _representativeCtrl,
          inputFormatters: InputValidators.titleCaseFormatters,
          style: TextStyle(fontSize: 13, color: textPrimary),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.assignment_ind_outlined,
                size: 18, color: Color(0xFF0D9488)),
            hintText: hint,
            hintStyle: TextStyle(
                fontSize: 12, color: textSecondary.withValues(alpha: 0.7)),
            filled: true,
            fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide:
                  const BorderSide(color: Color(0xFF059669), width: 1.5),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
        ),
      ],
    );
  }

  /// Payment Note
  Widget _buildPaymentNoteField(
      bool isDark, Color textPrimary, Color textSecondary, Color borderColor) {
    final label =
        '${PosLocalization.tr('Payment Note', settings: widget.settings)}:';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
        const SizedBox(height: 6),
        TextField(
          controller: _noteCtrl,
          inputFormatters: InputValidators.urduPhoneticFormatters,
          maxLines: 3,
          minLines: 3,
          style: TextStyle(fontSize: 13, color: textPrimary),
          decoration: InputDecoration(
            hintText: PosLocalization.tr(
                'Enter payment reference, bank slip number, cheque number, or transaction notes...',
                settings: widget.settings),
            hintStyle: TextStyle(
                fontSize: 12, color: textSecondary.withValues(alpha: 0.7)),
            filled: true,
            fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide:
                  const BorderSide(color: Color(0xFF059669), width: 1.5),
            ),
            contentPadding: const EdgeInsets.all(12),
          ),
        ),
      ],
    );
  }

  /// 3. Footer
  Widget _buildFooter(bool isDark, Color textSecondary) {
    final cancelLabel = PosLocalization.tr('Cancel', settings: widget.settings);
    final saveLabel = PosLocalization.tr('Save Payment & Update Khata',
        settings: widget.settings);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          OutlinedButton(
            onPressed: _isSaving ? null : () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: textSecondary,
              side: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1)),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(cancelLabel,
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ),
          const SizedBox(width: 14),
          ElevatedButton.icon(
            onPressed: _isSaving ? null : _savePayment,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              elevation: 1,
            ),
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.check_circle_rounded, size: 18),
            label: Text(
              _isSaving
                  ? PosLocalization.tr('Processing...',
                      settings: widget.settings)
                  : saveLabel,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
