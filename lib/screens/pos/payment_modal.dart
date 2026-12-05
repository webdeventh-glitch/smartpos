import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/cheque_attachment_picker.dart';
import '../../core/money.dart';
import '../../models/business_settings.dart';
import '../../services/auth_service.dart';
import '../../services/currency_rate_service.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../utils/currency_formatter.dart';

class PaymentModal extends StatefulWidget {
  final double grandTotal;
  final String currencySymbol;
  final String customerName;
  final bool isWalkIn;
  final double customerCreditLimit;
  final double customerCurrentBalance;
  final double customerLoyaltyPoints;
  final String currencyCode;
  final bool multiCurrencyEnabled;
  final List<CurrencyRate> availableRates;
  final BusinessSettings? settings;
  final String? customWalkInName;
  final String? representativeName;

  const PaymentModal({
    super.key,
    required this.grandTotal,
    required this.currencySymbol,
    required this.customerName,
    this.isWalkIn = true,
    this.customerCreditLimit = 0.0,
    this.customerCurrentBalance = 0.0,
    this.customerLoyaltyPoints = 0.0,
    this.currencyCode = 'PKR',
    this.multiCurrencyEnabled = false,
    this.availableRates = const [],
    this.settings,
    this.customWalkInName,
    this.representativeName,
  });

  @override
  State<PaymentModal> createState() => _PaymentModalState();
}

class _PaymentModalState extends State<PaymentModal> {
  late TextEditingController _tenderedController;
  final TextEditingController _noteController = TextEditingController();
  late TextEditingController _walkInNameCtrl;
  late TextEditingController _representativeCtrl;

  // Multi-Currency Tender State
  CurrencyRate? _selectedRate;
  late TextEditingController _foreignTenderedCtrl;

  // Split tender controllers
  final TextEditingController _splitCashController = TextEditingController();
  final TextEditingController _splitCardController = TextEditingController();
  final TextEditingController _splitBankController = TextEditingController();

  // Cheque tracking controllers (Step 6.3)
  final TextEditingController _chequeNoController = TextEditingController();
  final TextEditingController _chequeBankController = TextEditingController();
  final TextEditingController _chequeDueDateController =
      TextEditingController();
  String _chequeDocumentPath = '';
  String _bankReceiptPath = '';

  bool _isSplitMode = false;
  bool _isSubmittingPayment = false;
  String _selectedMethod =
      'cash'; // 'cash', 'card', 'bank_transfer', 'easypaisa', 'jazzcash', 'cheque', 'credit'
  String? _validationError;
  bool _isSupervisorApproved = false;

  static int _toCents(double v) => Money.toPaisa(v);
  static double _round2(double v) => Money.round2(v);

  // Loyalty Rewards Redemption (Strictly manual, default OFF)
  bool _redeemLoyalty = false;
  double _loyaltyDiscount = 0.0;

  double get payableTotal => Money.clampNonNegative(
      widget.grandTotal - (_redeemLoyalty ? _loyaltyDiscount : 0.0));

  void _applyFiftyFiftySplit(double total) {
    final (half1, half2) = Money.splitHalf(total);
    _splitCashController.text = half1.toStringAsFixed(2);
    _splitCardController.text = half2.toStringAsFixed(2);
    _splitBankController.clear();
  }

  @override
  void initState() {
    super.initState();
    _walkInNameCtrl =
        TextEditingController(text: widget.customWalkInName ?? '');
    _representativeCtrl =
        TextEditingController(text: widget.representativeName ?? '');
    _tenderedController = TextEditingController(
      text: widget.grandTotal.toStringAsFixed(2),
    );
    _foreignTenderedCtrl = TextEditingController();
    _applyFiftyFiftySplit(widget.grandTotal);
  }

  @override
  void dispose() {
    _walkInNameCtrl.dispose();
    _representativeCtrl.dispose();
    _tenderedController.dispose();
    _foreignTenderedCtrl.dispose();
    _noteController.dispose();
    _splitCashController.dispose();
    _splitCardController.dispose();
    _splitBankController.dispose();
    _chequeNoController.dispose();
    _chequeBankController.dispose();
    _chequeDueDateController.dispose();
    super.dispose();
  }

  bool get _isForeign => _selectedRate != null;
  double get _foreignTendered =>
      InputValidators.parseAmount(_foreignTenderedCtrl.text);
  double get _effectiveRate => _selectedRate?.effectiveRate ?? 1.0;
  double get _foreignTotal => _selectedRate != null && _effectiveRate > 0
      ? double.parse((payableTotal / _effectiveRate).toStringAsFixed(2))
      : payableTotal;

  double get _tendered {
    if (_isForeign) {
      return double.parse(
          (_foreignTendered * _effectiveRate).toStringAsFixed(2));
    }
    return InputValidators.parseAmount(_tenderedController.text);
  }

  double get _changeReturn => Money.gt(_tendered, payableTotal)
      ? Money.round2(_tendered - payableTotal)
      : 0.0;
  double get _foreignChangeReturn => (_isForeign && _effectiveRate > 0)
      ? Money.round2(_changeReturn / _effectiveRate)
      : 0.0;
  double get _balanceDue => Money.lt(_tendered, payableTotal)
      ? Money.round2(payableTotal - _tendered)
      : 0.0;

  // Split calculation getters
  double get _splitCash =>
      InputValidators.parseAmount(_splitCashController.text);
  double get _splitCard =>
      InputValidators.parseAmount(_splitCardController.text);
  double get _splitBank =>
      InputValidators.parseAmount(_splitBankController.text);
  double get _splitTotalPaid => Money.fromPaisa(
      _toCents(_splitCash) + _toCents(_splitCard) + _toCents(_splitBank));
  double get _splitBalanceDue => Money.lt(_splitTotalPaid, payableTotal)
      ? Money.round2(payableTotal - _splitTotalPaid)
      : 0.0;
  double get _splitChangeReturn => Money.gt(_splitTotalPaid, payableTotal)
      ? Money.round2(_splitTotalPaid - payableTotal)
      : 0.0;

  void _selectTenderCurrency(CurrencyRate? rate) {
    setState(() {
      _selectedRate = rate;
      _validationError = null;
      if (rate == null) {
        _tenderedController.text = payableTotal.toStringAsFixed(2);
      } else {
        final fDue = CurrencyRateService.calculateForeignAmount(
          baseAmount: payableTotal,
          effectiveRate: rate.effectiveRate,
        );
        _foreignTenderedCtrl.text = fDue.toStringAsFixed(2);
        _tenderedController.text =
            (fDue * rate.effectiveRate).toStringAsFixed(2);
      }
    });
  }

  void _setForeignTendered(double amount) {
    if (_selectedRate == null) return;
    setState(() {
      _foreignTenderedCtrl.text = amount.toStringAsFixed(2);
      final baseEquiv = amount * _selectedRate!.effectiveRate;
      _tenderedController.text = baseEquiv.toStringAsFixed(2);
      _validationError = null;
    });
  }

  void _setTendered(double amount) {
    setState(() {
      _tenderedController.text = amount.toStringAsFixed(2);
      _validationError = null;
    });
  }

  void _addTendered(double increment) {
    final current = _tendered;
    setState(() {
      _tenderedController.text = (current + increment).toStringAsFixed(2);
      _validationError = null;
    });
  }

  void _showSupervisorOverrideDialog(
      double projectedBalance, double creditLimit) {
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool isAuthenticating = false;
    String? localError;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.security_rounded,
                        color: Color(0xFFEF4444), size: 22),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Supervisor Credit Override',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: isDark ? Colors.white : const Color(0xFF0F172A)),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Projected balance of ${widget.currencySymbol}${projectedBalance.toStringAsFixed(2)} exceeds allowed customer limit (${widget.currencySymbol}${creditLimit.toStringAsFixed(2)}) by ${widget.currencySymbol}${(projectedBalance - creditLimit).toStringAsFixed(2)}.\n\nEnter Supervisor / Admin credentials to authorize this credit sale:',
                    style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF334155)),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'Supervisor Username (Optional if single admin)',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Supervisor Password / PIN*',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (localError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      localError!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isAuthenticating
                      ? null
                      : () async {
                          final cred = passCtrl.text.trim();
                          if (cred.isEmpty) {
                            setDialogState(() {
                              localError = 'Please enter password or PIN.';
                            });
                            return;
                          }
                          setDialogState(() {
                            isAuthenticating = true;
                            localError = null;
                          });

                          final res =
                              await AuthService.verifySupervisorOverride(
                            cred,
                            username: userCtrl.text.trim().isNotEmpty
                                ? userCtrl.text.trim()
                                : null,
                          );

                          if (res.authorized) {
                            if (mounted) {
                              setState(() {
                                _isSupervisorApproved = true;
                                _validationError = null;
                              });
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              AppToast.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      'Supervisor override authorized by ${res.supervisorName}: Credit limit bypassed for this sale.'),
                                  backgroundColor: const Color(0xFF10B981),
                                ),
                              );
                            }
                          } else {
                            if (ctx.mounted) {
                              setDialogState(() {
                                isAuthenticating = false;
                                localError =
                                    'Invalid credentials! Supervisor authorization denied.';
                              });
                            }
                          }
                        },
                  child: isAuthenticating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Authorize Override'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _confirmPayment() {
    if (_isSubmittingPayment) return;
    setState(() => _validationError = null);

    if (_isSplitMode) {
      final rawCash = _splitCashController.text.trim();
      final rawCard = _splitCardController.text.trim();
      final rawBank = _splitBankController.text.trim();
      if (rawCash.startsWith('-') ||
          rawCard.startsWith('-') ||
          rawBank.startsWith('-') ||
          _splitCash < 0 ||
          _splitCard < 0 ||
          _splitBank < 0) {
        setState(() {
          _validationError =
              'Invalid Tender: Negative payment amounts are not allowed.';
        });
        return;
      }

      final payableCents = _toCents(payableTotal);
      final cashCents = _toCents(_splitCash);
      final cardCents = _toCents(_splitCard);
      final bankCents = _toCents(_splitBank);
      final totalSplitCents = cashCents + cardCents + bankCents;
      final nonCashCents = cardCents + bankCents;

      if (nonCashCents > payableCents) {
        setState(() {
          _validationError =
              'Non-cash split tenders (Card + Bank) cannot exceed payable total (${widget.currencySymbol}${payableTotal.toStringAsFixed(2)}).';
        });
        return;
      }

      // Split payment mode validation
      if (widget.isWalkIn && totalSplitCents < payableCents) {
        setState(() {
          _validationError =
              'Strict Walk-in Rule: Walk-in customers must pay 100% upfront (${widget.currencySymbol}${payableTotal.toStringAsFixed(2)}). Partial split payments are disabled.';
        });
        return;
      }

      if (payableCents > 0 && totalSplitCents <= 0 && widget.isWalkIn) {
        setState(() {
          _validationError =
              'Please allocate payment amounts across Cash, Card, or Bank.';
        });
        return;
      }

      final effectivePaidCents =
          totalSplitCents > payableCents ? payableCents : totalSplitCents;
      final effectivePaid = effectivePaidCents / 100.0;
      final splitChangeCents =
          totalSplitCents > payableCents ? (totalSplitCents - payableCents) : 0;
      final splitChange = splitChangeCents / 100.0;

      String paymentStatus = 'paid';
      if (effectivePaidCents == 0 && payableCents > 0) {
        paymentStatus = 'due';
      } else if (effectivePaidCents < payableCents) {
        paymentStatus = 'partial';
      }

      final due = _round2((payableCents - effectivePaidCents) / 100.0);
      if (!widget.isWalkIn && due > 0 && widget.customerCreditLimit > 0) {
        final projectedBalance = _round2(widget.customerCurrentBalance + due);
        if (_toCents(projectedBalance) > _toCents(widget.customerCreditLimit) &&
            !_isSupervisorApproved) {
          setState(() {
            _validationError =
                'Credit Limit Exceeded: Projected balance (${widget.currencySymbol}${projectedBalance.toStringAsFixed(2)}) exceeds allowed limit of ${widget.currencySymbol}${widget.customerCreditLimit.toStringAsFixed(2)}.';
          });
          return;
        }
      }

      if (widget.isWalkIn &&
          widget.settings?.promptWalkinCustomerName == true &&
          _walkInNameCtrl.text.trim().isEmpty) {
        setState(() {
          _validationError =
              'Customer Name Required: Please enter the Customer Name on Bill for this walk-in invoice.';
        });
        return;
      }

      // Net cash change out of the cash tender so SUM(splitTenders) == effectivePaid
      final netCashCents = cashCents - splitChangeCents;
      final splitTenders = <Map<String, dynamic>>[];
      if (netCashCents > 0) {
        splitTenders.add({'method': 'cash', 'amount': netCashCents / 100.0});
      }
      if (cardCents > 0) {
        splitTenders.add({'method': 'card', 'amount': cardCents / 100.0});
      }
      if (bankCents > 0) {
        splitTenders.add({
          'method': 'bank_transfer',
          'amount': bankCents / 100.0,
          if (_bankReceiptPath.isNotEmpty) 'documentPath': _bankReceiptPath,
        });
      }

      _isSubmittingPayment = true;
      Navigator.of(context).pop({
        'isSplit': true,
        'method': 'split',
        'tendered': totalSplitCents / 100.0,
        'change': splitChange,
        'paidAmount': effectivePaid,
        'paymentStatus': paymentStatus,
        'splitTenders': splitTenders,
        'paymentDocumentPath': _bankReceiptPath,
        'supervisorApproved': _isSupervisorApproved,
        'redeemedLoyaltyPoints': _redeemLoyalty ? _loyaltyDiscount : 0.0,
        'loyaltyDiscount': _redeemLoyalty ? _loyaltyDiscount : 0.0,
        'customWalkInName': _walkInNameCtrl.text.trim(),
        'representativeName': _representativeCtrl.text.trim(),
        'note': _noteController.text.trim(),
      });
      return;
    }

    final rawTenderedText = _isForeign
        ? _foreignTenderedCtrl.text.trim()
        : _tenderedController.text.trim();
    if (rawTenderedText.startsWith('-') ||
        _tendered < 0 ||
        (_isForeign && _foreignTendered < 0)) {
      setState(() {
        _validationError =
            'Invalid Tender: Negative payment amounts are not allowed.';
      });
      return;
    }

    final payableCents = _toCents(payableTotal);
    final tenderedCents = _toCents(_tendered);

    if (_selectedMethod != 'cash' &&
        _selectedMethod != 'credit' &&
        tenderedCents > payableCents) {
      setState(() {
        _validationError =
            'Overpayment is only allowed for Cash tenders. Non-cash payment cannot exceed ${widget.currencySymbol}${payableTotal.toStringAsFixed(2)}.';
      });
      return;
    }

    // Standard mode validation
    if (widget.isWalkIn) {
      if (widget.settings?.promptWalkinCustomerName == true &&
          _walkInNameCtrl.text.trim().isEmpty) {
        setState(() {
          _validationError =
              'Customer Name Required: Please enter the Customer Name on Bill for this walk-in invoice.';
        });
        return;
      }

      if (_selectedMethod == 'credit') {
        setState(() {
          _validationError =
              'Strict Walk-in Rule: Walk-in customers cannot buy on credit. Please select a registered customer account.';
        });
        return;
      }

      if (_selectedMethod == 'cheque') {
        setState(() {
          _validationError =
              'Strict Walk-in Rule: Walk-in customers cannot pay by cheque. Please select a registered customer account.';
        });
        return;
      }

      if (tenderedCents < payableCents) {
        setState(() {
          _validationError =
              'Strict Walk-in Rule: Walk-in customers must pay 100% upfront (${widget.currencySymbol}${payableTotal.toStringAsFixed(2)}). Partial balance due is strictly restricted.';
        });
        return;
      }
    }

    if (_selectedMethod == 'cheque') {
      final chqNo = _chequeNoController.text.trim();
      final chqBank = _chequeBankController.text.trim();
      final chqDue = _chequeDueDateController.text.trim();
      if (chqNo.isEmpty || chqBank.isEmpty || chqDue.isEmpty) {
        setState(() {
          _validationError =
              'Cheque Details Required: Please enter Cheque Number, Bank Name, and Due Date (YYYY-MM-DD).';
        });
        return;
      }
      if (DateTime.tryParse(chqDue) == null) {
        setState(() {
          _validationError =
              'Invalid Cheque Due Date: Please use YYYY-MM-DD format (e.g. 2026-12-31).';
        });
        return;
      }
    }

    int paidCents = tenderedCents;
    if (_selectedMethod == 'credit') {
      paidCents = 0;
    } else if (paidCents > payableCents) {
      paidCents = payableCents;
    }
    final paid = paidCents / 100.0;

    String paymentStatus = 'paid';
    if (paidCents == 0 && payableCents > 0) {
      paymentStatus = 'due';
    } else if (paidCents < payableCents) {
      paymentStatus = 'partial';
    }

    // Credit limit enforcement for registered customers
    final due = _round2((payableCents - paidCents) / 100.0);
    if (!widget.isWalkIn && due > 0 && widget.customerCreditLimit > 0) {
      final projectedBalance = _round2(widget.customerCurrentBalance + due);
      if (_toCents(projectedBalance) > _toCents(widget.customerCreditLimit) &&
          !_isSupervisorApproved) {
        setState(() {
          _validationError =
              'Credit Limit Exceeded: Projected balance (${widget.currencySymbol}${projectedBalance.toStringAsFixed(2)}) exceeds allowed limit of ${widget.currencySymbol}${widget.customerCreditLimit.toStringAsFixed(2)}. Collect at least ${widget.currencySymbol}${(projectedBalance - widget.customerCreditLimit).toStringAsFixed(2)} upfront.';
        });
        return;
      }
    }

    final isForeign = _isForeign;
    final rate = _effectiveRate;
    final foreignTenderedVal = isForeign ? _foreignTendered : 0.0;
    final foreignChangeVal = isForeign ? _foreignChangeReturn : 0.0;
    final tenderCode = isForeign ? _selectedRate!.code : widget.currencyCode;

    final isCreditSale = _selectedMethod == 'credit';
    final returnedTendered = isCreditSale ? 0.0 : _tendered;
    final returnedChange = isCreditSale ? 0.0 : _changeReturn;

    final isBankOrWallet = _selectedMethod == 'bank_transfer' ||
        _selectedMethod == 'easypaisa' ||
        _selectedMethod == 'jazzcash';
    final activeDocPath = _selectedMethod == 'cheque'
        ? _chequeDocumentPath
        : (isBankOrWallet ? _bankReceiptPath : '');

    _isSubmittingPayment = true;
    Navigator.of(context).pop({
      'isSplit': false,
      'method': _selectedMethod,
      'tendered': returnedTendered,
      'change': returnedChange,
      'paidAmount': paid,
      'paymentStatus': paymentStatus,
      'tenderCurrency': tenderCode,
      'foreignTendered': foreignTenderedVal,
      'foreignChange': foreignChangeVal,
      'exchangeRate': rate,
      'redeemedLoyaltyPoints': _redeemLoyalty ? _loyaltyDiscount : 0.0,
      'loyaltyDiscount': _redeemLoyalty ? _loyaltyDiscount : 0.0,
      'supervisorApproved': _isSupervisorApproved,
      'splitTenders': [
        if (paid > 0)
          {
            'method': _selectedMethod,
            'amount': paid,
            if (activeDocPath.isNotEmpty) 'documentPath': activeDocPath,
            if (_selectedMethod == 'cheque') ...{
              'chequeNumber': _chequeNoController.text.trim(),
              'bankName': _chequeBankController.text.trim(),
              'chequeDueDate': _chequeDueDateController.text.trim(),
              if (_chequeDocumentPath.isNotEmpty)
                'chequeDocumentPath': _chequeDocumentPath,
            },
          },
      ],
      'chequeNumber':
          _selectedMethod == 'cheque' ? _chequeNoController.text.trim() : '',
      'bankName':
          _selectedMethod == 'cheque' ? _chequeBankController.text.trim() : '',
      'chequeDueDate': _selectedMethod == 'cheque'
          ? _chequeDueDateController.text.trim()
          : '',
      'chequeDocumentPath':
          _selectedMethod == 'cheque' ? _chequeDocumentPath : '',
      'paymentDocumentPath': activeDocPath,
      'customWalkInName': _walkInNameCtrl.text.trim(),
      'representativeName': _representativeCtrl.text.trim(),
      'note': isForeign
          ? 'Foreign Currency Tender: $tenderCode (${_selectedRate!.symbol}$foreignTenderedVal @ ${rate.toStringAsFixed(2)} = ${widget.currencySymbol}${_tendered.toStringAsFixed(2)}). Change: ${widget.currencySymbol}${_changeReturn.toStringAsFixed(2)} (${_selectedRate!.symbol}${foreignChangeVal.toStringAsFixed(2)})'
          : _noteController.text.trim(),
    });
  }

  Widget _methodTile(String id, String label, IconData icon, bool isDark) {
    final isSelected = _selectedMethod == id;
    final isCreditDisabled =
        (id == 'credit' || id == 'cheque') && widget.isWalkIn;

    return Tooltip(
      message: isCreditDisabled
          ? (id == 'cheque'
              ? 'Cheque disabled for Walk-in customers'
              : 'Credit disabled for Walk-in customers')
          : '',
      child: InkWell(
        onTap: isCreditDisabled
            ? () {
                setState(() {
                  _validationError = id == 'cheque'
                      ? 'Cheque payments are strictly reserved for registered account holders.'
                      : 'Credit/Due sales are strictly reserved for registered account holders.';
                });
              }
            : () => setState(() {
                  _selectedMethod = id;
                  _validationError = null;
                }),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 92,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            color: isCreditDisabled
                ? (isDark
                    ? const Color(0xFF1E293B).withValues(alpha: 0.5)
                    : const Color(0xFFF1F5F9))
                : (isSelected
                    ? const Color(0xFF4F46E5)
                    : (isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC))),
            border: Border.all(
              color: isCreditDisabled
                  ? (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1))
                  : (isSelected
                      ? const Color(0xFF4F46E5)
                      : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0))),
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.topRight,
                children: [
                  Icon(
                    icon,
                    color: isCreditDisabled
                        ? (isDark
                            ? const Color(0xFF64748B)
                            : const Color(0xFF94A3B8))
                        : (isSelected
                            ? Colors.white
                            : (isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF475569))),
                    size: 20,
                  ),
                  if (isCreditDisabled)
                    const Icon(Icons.lock, size: 12, color: Colors.amber),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: isCreditDisabled
                      ? (isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8))
                      : (isSelected
                          ? Colors.white
                          : (isDark
                              ? const Color(0xFFCBD5E1)
                              : const Color(0xFF1E293B))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildPaymentMethodTiles(bool isDark) {
    final s = widget.settings;
    final enableCard = s?.enableCardPayment ?? false;
    final enableEasyPaisa = s?.enableEasyPaisa ?? true;
    final enableJazzCash = s?.enableJazzCash ?? true;
    final enableBank = s?.enableBankTransfer ?? true;
    final enableCheque = s?.enableChequePayment ?? true;
    final enableCredit = s?.enableCreditSale ?? true;

    final tiles = <Widget>[];

    // Cash is always enabled
    tiles.add(_methodTile('cash', 'Cash', Icons.payments_outlined, isDark));

    if (enableEasyPaisa) {
      tiles.add(_methodTile(
          'easypaisa', 'EasyPaisa', Icons.phone_android_rounded, isDark));
    }

    if (enableJazzCash) {
      tiles.add(_methodTile('jazzcash', 'JazzCash',
          Icons.account_balance_wallet_rounded, isDark));
    }

    if (enableBank) {
      tiles.add(_methodTile(
          'bank_transfer', 'Bank', Icons.account_balance_outlined, isDark));
    }

    if (enableCard) {
      tiles
          .add(_methodTile('card', 'Card', Icons.credit_card_outlined, isDark));
    }

    if (enableCheque) {
      tiles
          .add(_methodTile('cheque', 'Cheque', Icons.article_outlined, isDark));
    }

    if (!widget.isWalkIn && enableCredit) {
      tiles.add(_methodTile(
          'credit', 'Due/Credit', Icons.pending_actions_outlined, isDark));
    }

    return tiles;
  }

  Widget _quickCashBtn(String text, VoidCallback onTap, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 6),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: BorderSide(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
          backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
          foregroundColor: isDark ? Colors.white : const Color(0xFF1E293B),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: onTap,
        child: Text(text,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 740),
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header with Customer Badge & Split Tender Mode Toggle
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Text(
                                'Payment & Checkout',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: widget.isWalkIn
                                      ? Colors.amber.withValues(alpha: 0.15)
                                      : Colors.blue.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: widget.isWalkIn
                                        ? Colors.amber.withValues(alpha: 0.5)
                                        : Colors.blue.withValues(alpha: 0.5),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      widget.isWalkIn
                                          ? Icons.person_outline
                                          : Icons.verified_user_outlined,
                                      size: 13,
                                      color: widget.isWalkIn
                                          ? Colors.amber[700]
                                          : Colors.blue[600],
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      widget.isWalkIn
                                          ? 'Walk-in (100% Upfront)'
                                          : 'Registered Account',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: widget.isWalkIn
                                            ? Colors.amber[700]
                                            : Colors.blue[600],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Customer: ${widget.customerName}${!widget.isWalkIn && widget.customerCreditLimit > 0 ? ' • Credit Limit: $currency ${CurrencyFormatter.count((widget.customerCreditLimit).round())} • Current Due: $currency ${CurrencyFormatter.count((widget.customerCurrentBalance).round())}' : ''}${!widget.isWalkIn && widget.customerLoyaltyPoints > 0 ? ' • Loyalty: ${widget.customerLoyaltyPoints.toInt()} pts' : ''}',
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
                  height: 20,
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),

              if (widget.isWalkIn &&
                  (widget.settings?.promptWalkinCustomerName ?? false)) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.person_pin_outlined,
                          size: 20, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _walkInNameCtrl,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            labelText: PosLocalization.tr(
                                'Customer Name on Bill / Invoice',
                                settings: widget.settings),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                            hintText: 'e.g. Tariq Solar / 0300-1234567',
                            hintStyle: TextStyle(
                              fontSize: 11.5,
                              color: isDark
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Amount Payable Display Box
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? [
                            const Color(0xFF1E3A8A).withValues(alpha: 0.4),
                            const Color(0xFF1E293B)
                          ]
                        : [const Color(0xFFEFF6FF), const Color(0xFFDBEAFE)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF1E40AF)
                          : const Color(0xFFBFDBFE)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TOTAL PAYABLE AMOUNT',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? const Color(0xFF93C5FD)
                                  : const Color(0xFF1E40AF),
                              fontSize: 12,
                              letterSpacing: 0.5,
                            ),
                          ),
                          if (_redeemLoyalty)
                            Text(
                              'Includes Loyalty Discount: ${_loyaltyDiscount.round()} pts (-${CurrencyFormatter.exact((_loyaltyDiscount).toDouble(), currency: currency)})',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD97706),
                              ),
                            )
                          else if (widget.isWalkIn)
                            Text(
                              'Must be paid in full (No credit)',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFFCBD5E1)
                                    : const Color(0xFF475569),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (_redeemLoyalty)
                          Text(
                            CurrencyFormatter.exact(
                                (widget.grandTotal).toDouble(),
                                currency: currency),
                            style: TextStyle(
                              fontSize: 12,
                              decoration: TextDecoration.lineThrough,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        Text(
                          CurrencyFormatter.exact((payableTotal).toDouble(),
                              currency: currency),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 26,
                            color: isDark
                                ? const Color(0xFF60A5FA)
                                : const Color(0xFF1E3A8A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (!widget.isWalkIn && widget.customerLoyaltyPoints > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF451A03).withValues(alpha: 0.6)
                        : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF78350F)
                            : const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.stars_rounded,
                          color: Color(0xFFD97706), size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Customer Rewards: ${widget.customerLoyaltyPoints.round()} Points',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF92400E),
                              ),
                            ),
                            Text(
                              _redeemLoyalty
                                  ? 'Redeeming ${_loyaltyDiscount.round()} points (-${CurrencyFormatter.exact((_loyaltyDiscount).toDouble(), currency: currency)})'
                                  : 'Redeemable value: ${CurrencyFormatter.exact(((widget.customerLoyaltyPoints.roundToDouble() > widget.grandTotal ? widget.grandTotal.floorToDouble() : widget.customerLoyaltyPoints.roundToDouble().clamp(0.0, widget.grandTotal))).toDouble(), currency: currency)} (Manual redeem only)',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFFFCD34D)
                                    : const Color(0xFFB45309),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Redeem',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Switch(
                            value: _redeemLoyalty,
                            activeThumbColor: const Color(0xFFD97706),
                            onChanged: (val) {
                              setState(() {
                                _redeemLoyalty = val;
                                if (val) {
                                  final pts = widget.customerLoyaltyPoints
                                      .roundToDouble();
                                  final maxCash =
                                      widget.grandTotal.floorToDouble();
                                  _loyaltyDiscount =
                                      (pts > widget.grandTotal ? maxCash : pts)
                                          .clamp(0.0, widget.grandTotal);
                                } else {
                                  _loyaltyDiscount = 0.0;
                                }
                                if (_selectedRate != null) {
                                  final fDue = CurrencyRateService
                                      .calculateForeignAmount(
                                    baseAmount: payableTotal,
                                    effectiveRate: _selectedRate!.effectiveRate,
                                  );
                                  _foreignTenderedCtrl.text =
                                      fDue.toStringAsFixed(2);
                                  _tenderedController.text =
                                      (fDue * _selectedRate!.effectiveRate)
                                          .toStringAsFixed(2);
                                } else {
                                  _tenderedController.text =
                                      payableTotal.toStringAsFixed(2);
                                }
                                if (_isSplitMode) {
                                  final nonCash = _splitCard + _splitBank;
                                  final remCash = (payableTotal - nonCash)
                                      .clamp(0.0, payableTotal);
                                  _splitCashController.text =
                                      remCash.toStringAsFixed(2);
                                }
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // Mode Tabs: Single Tender vs Split Payment
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
                ),
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() => _isSplitMode = false),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: !_isSplitMode
                                ? (isDark
                                    ? const Color(0xFF4F46E5)
                                    : Colors.white)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: !_isSplitMode && !isDark
                                ? [
                                    const BoxShadow(
                                        color: Colors.black12, blurRadius: 4)
                                  ]
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              'Single Tender',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: !_isSplitMode
                                    ? (isDark
                                        ? Colors.white
                                        : const Color(0xFF1E293B))
                                    : (isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (widget.isWalkIn) {
                            setState(() {
                              _validationError =
                                  'Multiple / split payments are not permitted for walk-in cash customers.';
                            });
                            return;
                          }
                          setState(() => _isSplitMode = true);
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _isSplitMode
                                ? (isDark
                                    ? const Color(0xFF4F46E5)
                                    : Colors.white)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: _isSplitMode && !isDark
                                ? [
                                    const BoxShadow(
                                        color: Colors.black12, blurRadius: 4)
                                  ]
                                : null,
                          ),
                          child: Center(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  widget.isWalkIn
                                      ? Icons.lock_outline_rounded
                                      : Icons.call_split_rounded,
                                  size: 16,
                                  color: widget.isWalkIn ? Colors.grey : null,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    widget.isWalkIn
                                        ? 'Split Tender (Account Only)'
                                        : 'Split Tender (Cash + Card/Bank)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: widget.isWalkIn
                                          ? Colors.grey
                                          : (_isSplitMode
                                              ? (isDark
                                                  ? Colors.white
                                                  : const Color(0xFF1E293B))
                                              : (isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF64748B))),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_validationError != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: Colors.red.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          color: Colors.red, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _validationError!,
                          style: const TextStyle(
                              color: Colors.red,
                              fontSize: 12,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (_validationError!
                          .contains('Credit Limit Exceeded')) ...[
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEF4444),
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.security_rounded, size: 14),
                          label: const Text('Supervisor PIN',
                              style: TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () {
                            final effectivePaid = _isSplitMode
                                ? _splitTotalPaid
                                : (_selectedMethod == 'credit'
                                    ? 0.0
                                    : (_tendered > payableTotal
                                        ? payableTotal
                                        : _tendered));
                            final due = payableTotal - effectivePaid;
                            final proj = widget.customerCurrentBalance + due;
                            _showSupervisorOverrideDialog(
                                proj, widget.customerCreditLimit);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              if (_isSupervisorApproved) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.verified_user_rounded,
                          color: Color(0xFF10B981), size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Supervisor Override Active: Customer credit limit bypass authorized by supervisor PIN.',
                          style: TextStyle(
                              color: Color(0xFF047857),
                              fontSize: 12,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // ================= Single Tender Mode UI =================
              if (!_isSplitMode) ...[
                Text(
                  'SELECT PAYMENT METHOD',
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
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _buildPaymentMethodTiles(isDark),
                ),
                const SizedBox(height: 16),
                if (_selectedMethod != 'credit') ...[
                  // Multi-Currency Tender Selector (If enabled)
                  if (widget.multiCurrencyEnabled &&
                      widget.availableRates.isNotEmpty) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.currency_exchange_rounded,
                                  size: 14, color: Color(0xFF16A34A)),
                              const SizedBox(width: 6),
                              Text(
                                PosLocalization.tr('PAYMENT CURRENCY'),
                                style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.5),
                              ),
                            ],
                          ),
                          if (_selectedRate != null) ...[
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF16A34A)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Rate: 1 ${_selectedRate!.code} = ${widget.currencySymbol}${_effectiveRate.toStringAsFixed(2)}',
                                style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF16A34A)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            avatar: const Icon(Icons.home_outlined, size: 13),
                            label: Text(
                              '${widget.currencyCode} (${widget.currencySymbol})',
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                            selected: _selectedRate == null,
                            selectedColor:
                                const Color(0xFF4F46E5).withValues(alpha: 0.2),
                            onSelected: (_) => _selectTenderCurrency(null),
                          ),
                          const SizedBox(width: 6),
                          ...widget.availableRates
                              .where((r) => r.isEnabled)
                              .map((rate) {
                            final isSel = _selectedRate?.code == rate.code;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  '${rate.symbol} ${rate.code} (@ ${rate.effectiveRate.toStringAsFixed(1)})',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        isSel ? const Color(0xFF047857) : null,
                                  ),
                                ),
                                selected: isSel,
                                selectedColor: const Color(0xFF10B981)
                                    .withValues(alpha: 0.2),
                                onSelected: (_) => _selectTenderCurrency(rate),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_isForeign) ...[
                    // Foreign Currency Tender Input Panel
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF064E3B).withValues(alpha: 0.2)
                            : const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF065F46)
                                : const Color(0xFF86EFAC)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'TOTAL IN ${_selectedRate!.code}:',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? const Color(0xFF86EFAC)
                                      : const Color(0xFF166534),
                                ),
                              ),
                              Text(
                                '${_selectedRate!.symbol}${_foreignTotal.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? const Color(0xFF86EFAC)
                                      : const Color(0xFF166534),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'FOREIGN CASH TENDERED (${_selectedRate!.name})',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _foreignTenderedCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters:
                                InputValidators.currencyInputFormatters,
                            onChanged: (val) {
                              final f = InputValidators.parseAmount(val);
                              setState(() {
                                _tenderedController.text =
                                    (f * _effectiveRate).toStringAsFixed(2);
                                _validationError = null;
                              });
                            },
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                            decoration: InputDecoration(
                              prefixText: '${_selectedRate!.symbol} ',
                              prefixStyle: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                              filled: true,
                              fillColor: isDark
                                  ? const Color(0xFF0F172A)
                                  : Colors.white,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(
                                    color: isDark
                                        ? const Color(0xFF065F46)
                                        : const Color(0xFF86EFAC)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _quickCashBtn(
                                  'Exact (${_selectedRate!.symbol}${_foreignTotal.toStringAsFixed(2)})',
                                  () => _setForeignTendered(_foreignTotal),
                                  isDark),
                              _quickCashBtn('${_selectedRate!.symbol} 10',
                                  () => _setForeignTendered(10), isDark),
                              _quickCashBtn('${_selectedRate!.symbol} 20',
                                  () => _setForeignTendered(20), isDark),
                              _quickCashBtn('${_selectedRate!.symbol} 50',
                                  () => _setForeignTendered(50), isDark),
                              _quickCashBtn('${_selectedRate!.symbol} 100',
                                  () => _setForeignTendered(100), isDark),
                              _quickCashBtn('${_selectedRate!.symbol} 500',
                                  () => _setForeignTendered(500), isDark),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Base Currency Equivalent:',
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B)),
                                ),
                                Text(
                                  '${widget.currencySymbol}${_tendered.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // Standard Base Currency Input
                    Text(
                      'AMOUNT TENDERED / RECEIVED',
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
                      controller: _tenderedController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: InputValidators.currencyInputFormatters,
                      onChanged: (_) => setState(() => _validationError = null),
                      onSubmitted: (_) => _confirmPayment(),
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      decoration: InputDecoration(
                        prefixText: '$currency ',
                        prefixStyle: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                        filled: true,
                        fillColor:
                            isDark ? const Color(0xFF0F172A) : Colors.white,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    Wrap(
                      children: [
                        _quickCashBtn(
                            'Exact', () => _setTendered(payableTotal), isDark),
                        _quickCashBtn(
                            '$currency 50', () => _setTendered(50), isDark),
                        _quickCashBtn(
                            '$currency 100', () => _setTendered(100), isDark),
                        _quickCashBtn(
                            '$currency 200', () => _setTendered(200), isDark),
                        _quickCashBtn(
                            '$currency 500', () => _setTendered(500), isDark),
                        _quickCashBtn('$currency 1,000',
                            () => _setTendered(1000), isDark),
                        _quickCashBtn('$currency 5,000',
                            () => _setTendered(5000), isDark),
                        if (payableTotal > 100 && (payableTotal % 100) != 0)
                          _quickCashBtn(
                            'Round ${(((payableTotal / 100).ceil()) * 100)}',
                            () => _setTendered(
                                (((payableTotal / 100).ceil()) * 100)
                                    .toDouble()),
                            isDark,
                          ),
                        _quickCashBtn(
                            '+ $currency 500', () => _addTendered(500), isDark),
                        _quickCashBtn('+ $currency 1,000',
                            () => _addTendered(1000), isDark),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF064E3B).withValues(alpha: 0.4)
                                : const Color(0xFFDEF7EC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFFBCF0DA),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'CHANGE RETURN',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? const Color(0xFF6EE7B7)
                                      : const Color(0xFF03543F),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                CurrencyFormatter.exact(
                                    (_changeReturn).toDouble(),
                                    currency: currency),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? const Color(0xFF6EE7B7)
                                      : const Color(0xFF03543F),
                                ),
                              ),
                              if (_isForeign && _changeReturn > 0)
                                Text(
                                  'or ${_selectedRate!.symbol}${_foreignChangeReturn.toStringAsFixed(2)} ${_selectedRate!.code}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFF047857),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: _balanceDue > 0
                                ? (isDark
                                    ? const Color(0xFF450A0A)
                                        .withValues(alpha: 0.5)
                                    : const Color(0xFFFDE8E8))
                                : (isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _balanceDue > 0
                                  ? (isDark
                                      ? const Color(0xFF7F1D1D)
                                      : const Color(0xFFF87171)
                                          .withValues(alpha: 0.3))
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'BALANCE DUE / CREDIT',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: _balanceDue > 0
                                      ? (isDark
                                          ? const Color(0xFFFCA5A5)
                                          : const Color(0xFF9B1C1C))
                                      : (isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B)),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                CurrencyFormatter.exact(
                                    (_balanceDue).toDouble(),
                                    currency: currency),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: _balanceDue > 0
                                      ? (isDark
                                          ? const Color(0xFFF87171)
                                          : const Color(0xFF9B1C1C))
                                      : (isDark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF334155)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ] else ...[
                // ================= Split Tender Mode UI =================
                Text(
                  'MULTI-TENDER SPLIT ALLOCATION',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 10),

                // Cash Input
                Row(
                  children: [
                    SizedBox(
                      width: 130,
                      child: Row(
                        children: [
                          const Icon(Icons.payments_outlined,
                              size: 18, color: Colors.green),
                          const SizedBox(width: 8),
                          Text(
                              PosLocalization.tr('Cash:',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _splitCashController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters:
                            InputValidators.currencyInputFormatters,
                        onChanged: (_) =>
                            setState(() => _validationError = null),
                        decoration: InputDecoration(
                          prefixText: '$currency ',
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

                // Card Input
                Row(
                  children: [
                    SizedBox(
                      width: 130,
                      child: Row(
                        children: [
                          const Icon(Icons.credit_card_outlined,
                              size: 18, color: Colors.indigo),
                          const SizedBox(width: 8),
                          Text(
                              PosLocalization.tr('Card / POS:',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _splitCardController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters:
                            InputValidators.currencyInputFormatters,
                        onChanged: (_) =>
                            setState(() => _validationError = null),
                        decoration: InputDecoration(
                          prefixText: '$currency ',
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

                // Bank Transfer Input
                Row(
                  children: [
                    SizedBox(
                      width: 130,
                      child: Row(
                        children: [
                          const Icon(Icons.account_balance_outlined,
                              size: 18, color: Colors.teal),
                          const SizedBox(width: 8),
                          Text(
                              PosLocalization.tr('Bank / Online:',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _splitBankController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters:
                            InputValidators.currencyInputFormatters,
                        onChanged: (_) =>
                            setState(() => _validationError = null),
                        decoration: InputDecoration(
                          prefixText: '$currency ',
                          hintText: '0.00',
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
                if (_splitBank > 0) ...[
                  const SizedBox(height: 10),
                  ChequeAttachmentPicker(
                    documentPath: _bankReceiptPath,
                    settings: widget.settings,
                    buttonLabel: 'Attach Bank / Transfer Receipt (Optional)',
                    previewTooltip: 'Preview Receipt',
                    onChanged: (path) =>
                        setState(() => _bankReceiptPath = path),
                  ),
                ],
                const SizedBox(height: 14),

                // Split Summary Box
                Container(
                  padding: const EdgeInsets.all(12),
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Total Allocated: ${CurrencyFormatter.exact((_splitTotalPaid).toDouble(), currency: currency)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          if (_splitBalanceDue > 0)
                            Text(
                                'Remaining Due: ${CurrencyFormatter.exact((_splitBalanceDue).toDouble(), currency: currency)}',
                                style: const TextStyle(
                                    color: Colors.red,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                          if (_splitChangeReturn > 0)
                            Text(
                                'Change Return: ${CurrencyFormatter.exact((_splitChangeReturn).toDouble(), currency: currency)}',
                                style: const TextStyle(
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                              foregroundColor: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            onPressed: () {
                              setState(() {
                                _validationError = null;
                                _applyFiftyFiftySplit(payableTotal);
                              });
                            },
                            child: Text(
                                PosLocalization.tr('Split 50/50',
                                    settings: widget.settings),
                                style: const TextStyle(fontSize: 11)),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            onPressed: () {
                              final rem =
                                  (payableTotal - _splitCash - _splitBank)
                                      .clamp(0.0, double.infinity);
                              setState(() {
                                _splitCardController.text =
                                    rem.toStringAsFixed(2);
                              });
                            },
                            child: Text(
                                PosLocalization.tr('Card = Remaining',
                                    settings: widget.settings),
                                style: const TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              if (!_isSplitMode &&
                  (_selectedMethod == 'easypaisa' ||
                      _selectedMethod == 'jazzcash' ||
                      _selectedMethod == 'bank_transfer')) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (_selectedMethod == 'easypaisa'
                            ? const Color(0xFF10B981)
                            : (_selectedMethod == 'jazzcash'
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF0284C7)))
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (_selectedMethod == 'easypaisa'
                              ? const Color(0xFF10B981)
                              : (_selectedMethod == 'jazzcash'
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF0284C7)))
                          .withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _selectedMethod == 'easypaisa'
                            ? Icons.phone_android_rounded
                            : (_selectedMethod == 'jazzcash'
                                ? Icons.account_balance_wallet_rounded
                                : Icons.account_balance_outlined),
                        size: 18,
                        color: _selectedMethod == 'easypaisa'
                            ? const Color(0xFF10B981)
                            : (_selectedMethod == 'jazzcash'
                                ? const Color(0xFFD97706)
                                : const Color(0xFF0284C7)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedMethod == 'easypaisa'
                              ? 'EasyPaisa Wallet: Ask customer to send ${widget.currencySymbol}${payableTotal.toStringAsFixed(2)} to store EasyPaisa account. Note down the Txn ID in payment notes.'
                              : (_selectedMethod == 'jazzcash'
                                  ? 'JazzCash Wallet: Ask customer to send ${widget.currencySymbol}${payableTotal.toStringAsFixed(2)} to store JazzCash account. Note down the Txn ID in payment notes.'
                                  : 'Direct Bank Transfer / Raast: Verify IBFT / Raast payment. Note down reference in payment notes.'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF334155),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ChequeAttachmentPicker(
                  documentPath: _bankReceiptPath,
                  settings: widget.settings,
                  buttonLabel: 'Attach Bank / Transfer Receipt (Optional)',
                  previewTooltip: 'Preview Receipt',
                  onChanged: (path) => setState(() => _bankReceiptPath = path),
                ),
              ],

              if (!_isSplitMode && _selectedMethod == 'cheque') ...[
                const SizedBox(height: 12),
                Text(
                  'CHEQUE DETAILS (FOR CHEQUE CLEARING)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _chequeNoController,
                        style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A)),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Cheque No.',
                              settings: widget.settings),
                          isDense: true,
                          filled: true,
                          fillColor:
                              isDark ? const Color(0xFF0F172A) : Colors.white,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFCBD5E1)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _chequeBankController,
                        style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A)),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Bank Name',
                              settings: widget.settings),
                          isDense: true,
                          filled: true,
                          fillColor:
                              isDark ? const Color(0xFF0F172A) : Colors.white,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFCBD5E1)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _chequeDueDateController,
                        style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A)),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Due YYYY-MM-DD',
                              settings: widget.settings),
                          isDense: true,
                          filled: true,
                          fillColor:
                              isDark ? const Color(0xFF0F172A) : Colors.white,
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFCBD5E1)),
                          ),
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

              const SizedBox(height: 16),
              Text(
                PosLocalization.tr(
                    'PARTY SALESMAN / HANDOVER TO (AUDIT — OPTIONAL)',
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
              const SizedBox(height: 6),
              TextField(
                controller: _representativeCtrl,
                style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white : const Color(0xFF0F172A)),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.assignment_ind_outlined,
                      size: 18, color: Color(0xFF0D9488)),
                  hintText: PosLocalization.tr(
                      'e.g. Bilal (Party Salesman / Receiver collecting bill)',
                      settings: widget.settings),
                  hintStyle: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8)),
                  isDense: true,
                  filled: true,
                  fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1)),
                  ),
                ),
              ),

              const SizedBox(height: 14),
              Text(
                PosLocalization.tr('PAYMENT REFERENCE / NOTE (OPTIONAL)',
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
              const SizedBox(height: 6),
              TextField(
                controller: _noteController,
                style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white : const Color(0xFF0F172A)),
                decoration: InputDecoration(
                  hintText: PosLocalization.tr(
                      'e.g. Card Auth #98124, Bank Ref PK9921, or Cheque #00452',
                      settings: widget.settings),
                  hintStyle: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8)),
                  isDense: true,
                  filled: true,
                  fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1)),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Action Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                      side: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFCBD5E1)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                        PosLocalization.tr('Cancel', settings: widget.settings),
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(
                      _isSplitMode
                          ? 'FINALIZE SPLIT PAYMENT'
                          : 'FINALIZE PAYMENT',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    onPressed: _confirmPayment,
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
