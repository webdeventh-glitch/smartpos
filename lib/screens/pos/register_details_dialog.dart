import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../widgets/app_toast.dart';
import '../../services/app_logger.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import 'pos_power_dialogs.dart';
import 'open_register_dialog.dart';
import 'my_daily_sales_dialog.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

class RegisterDetailsDialog extends StatefulWidget {
  final BusinessSettings settings;

  const RegisterDetailsDialog({super.key, required this.settings});

  @override
  State<RegisterDetailsDialog> createState() => _RegisterDetailsDialogState();
}

class _RegisterDetailsDialogState extends State<RegisterDetailsDialog> {
  CashRegister? _register;
  double _cashExpenses = 0.0;
  double _cashRefunds = 0.0;
  bool _loading = true;
  bool _isClosing = false;
  bool _supervisorRevealed = false;
  final TextEditingController _closingCashController = TextEditingController();
  final TextEditingController _closeNoteController = TextEditingController();

  bool _showDenominations = false;
  final Map<int, TextEditingController> _denomControllers = {
    5000: TextEditingController(),
    1000: TextEditingController(),
    500: TextEditingController(),
    100: TextEditingController(),
    50: TextEditingController(),
    20: TextEditingController(),
    10: TextEditingController(),
  };
  final TextEditingController _coinsController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _closingCashController.dispose();
    _closeNoteController.dispose();
    for (final c in _denomControllers.values) {
      c.dispose();
    }
    _coinsController.dispose();
    super.dispose();
  }

  void _recalculateFromDenominations() {
    double total = 0.0;
    _denomControllers.forEach((val, ctrl) {
      final parsed = int.tryParse(ctrl.text.trim()) ?? 0;
      if (parsed > 0) {
        total += val * parsed;
      }
    });
    final coins = InputValidators.parseAmount(_coinsController.text);
    if (coins > 0 && coins.isFinite) {
      total += coins;
    }
    setState(() {
      _closingCashController.text = total.toStringAsFixed(2);
    });
  }

  Future<void> _load() async {
    final db = await DatabaseService.initialize();
    final reg = await db.getActiveRegister();
    double exp = 0.0;
    double ret = 0.0;
    if (reg != null) {
      try {
        final expRes = await db.db.rawQuery(
          "SELECT COALESCE(SUM(CASE WHEN COALESCE(is_refund, 0) = 1 THEN -COALESCE(paid_amount, amount) ELSE COALESCE(paid_amount, amount) END), 0) as total "
          "FROM expenses WHERE deleted_at IS NULL AND LOWER(payment_method) = 'cash' "
          "AND (cash_register_id = ? OR (cash_register_id IS NULL AND ((LENGTH(TRIM(date)) <= 10 AND TRIM(date) >= SUBSTR(REPLACE(?, 'T', ' '), 1, 10)) OR (LENGTH(TRIM(date)) > 10 AND REPLACE(date, 'T', ' ') >= REPLACE(?, 'T', ' ')))))",
          [reg.id ?? -1, reg.openedAt, reg.openedAt],
        );
        exp = (expRes.first['total'] as num?)?.toDouble() ?? 0.0;
      } catch (e, st) {
        AppLogger.warning(
            'RegisterDetails', 'Failed querying cash expenses', e, st);
      }

      try {
        final retRes = await db.db.rawQuery(
          "SELECT COALESCE(SUM(refund_amount), 0) as total "
          "FROM sale_returns WHERE LOWER(refund_method) = 'cash' "
          "AND (cash_register_id = ? OR (cash_register_id IS NULL AND ((LENGTH(TRIM(date)) <= 10 AND TRIM(date) >= SUBSTR(REPLACE(?, 'T', ' '), 1, 10)) OR (LENGTH(TRIM(date)) > 10 AND REPLACE(date, 'T', ' ') >= REPLACE(?, 'T', ' ')))))",
          [reg.id ?? -1, reg.openedAt, reg.openedAt],
        );
        ret = (retRes.first['total'] as num?)?.toDouble() ?? 0.0;
      } catch (e, st) {
        AppLogger.warning(
            'RegisterDetails', 'Failed querying cash sale returns', e, st);
      }
    }
    if (mounted) {
      setState(() {
        _register = reg;
        _cashExpenses = exp;
        _cashRefunds = ret;
        _loading = false;
        if (reg != null) {
          if (widget.settings.blindRegisterClosing && !_supervisorRevealed) {
            _closingCashController.text = '';
          } else {
            _closingCashController.text =
                reg.totalCashInRegister.toStringAsFixed(2);
          }
        }
      });
    }
  }

  Future<void> _openCashMovementDialog(String type) async {
    if (_register?.id == null) return;
    final isCashIn = type == 'cash_in';
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final currency = widget.settings.currencySymbol;
    bool isSubmitting = false;
    String? amtError;
    String? reasonError;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text(
              isCashIn
                  ? 'Cash In (Float Top-up / Pay-In)'
                  : 'Cash Out (Safe Drop / Petty Payout)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: amtCtrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: InputValidators.currencyInputFormatters,
                    onChanged: (_) {
                      if (amtError != null) {
                        setDlgState(() => amtError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Amount ($currency) *',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                      isDense: true,
                      errorText: amtError,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtrl,
                    onChanged: (_) {
                      if (reasonError != null) {
                        setDlgState(() => reasonError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: isCashIn
                          ? 'Source / Note (e.g. Change float)'
                          : 'Reason / Safe Drop Ref *',
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                      isDense: true,
                      errorText: reasonError,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed:
                    isSubmitting ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isCashIn
                      ? const Color(0xFF10B981)
                      : const Color(0xFFF59E0B),
                  foregroundColor: Colors.white,
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final amt = InputValidators.parseAmount(amtCtrl.text);
                        final reason = reasonCtrl.text.trim();
                        final badAmt = amt <= 0 || !amt.isFinite;
                        final badReason = !isCashIn && reason.isEmpty;
                        if (badAmt || badReason) {
                          setDlgState(() {
                            amtError =
                                badAmt ? 'Amount must be greater than 0' : null;
                            reasonError = badReason
                                ? 'Reason / Safe Drop reference is required'
                                : null;
                          });
                          return;
                        }
                        setDlgState(() => isSubmitting = true);
                        try {
                          final db = await DatabaseService.initialize();
                          await db.recordRegisterCashMovement(
                            registerId: _register!.id,
                            type: type,
                            amount: amt,
                            reason: reason,
                            createdBy: AuthService.currentUser?.name ??
                                _register!.cashierName,
                          );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          final cleanErr = e.toString().replaceFirst(
                              RegExp(r'^(Bad state|Invalid argument\(s\)):\s*'),
                              '');
                          if (ctx.mounted) {
                            AppToast.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                    'Failed to record cash movement: $cleanErr'),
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
                child: Text(isCashIn ? 'Record Cash In' : 'Record Safe Drop'),
              ),
            ],
          );
        },
      ),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _closeRegister() async {
    if (_register == null || _isClosing) return;
    final rawClosing = _closingCashController.text.trim();
    final parsedClosing = double.tryParse(rawClosing.replaceAll(',', ''));
    if (rawClosing.isEmpty ||
        parsedClosing == null ||
        !parsedClosing.isFinite ||
        parsedClosing < 0) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Please enter a valid counted cash amount (>= 0) before closing the register.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    for (final entry in _denomControllers.entries) {
      final raw = entry.value.text.trim();
      if (raw.isEmpty) continue;
      final count = int.tryParse(raw);
      if (count == null || count < 0) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Invalid denomination count for ${entry.key}. Must be 0 or greater.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }
    final rawCoins = _coinsController.text.trim();
    final parsedCoins =
        rawCoins.isEmpty ? 0.0 : double.tryParse(rawCoins.replaceAll(',', ''));
    if (parsedCoins == null || !parsedCoins.isFinite || parsedCoins < 0) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Coins / loose change amount must be 0 or greater.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    setState(() => _isClosing = true);
    try {
      final closingAmount = parsedClosing;
      final closeNote = _closeNoteController.text.trim();
      final denomCounts = <int, int>{};
      for (final entry in _denomControllers.entries) {
        final count = int.tryParse(entry.value.text.trim()) ?? 0;
        if (count > 0) denomCounts[entry.key] = count;
      }
      final coinsAmt = parsedCoins;
      final db = await DatabaseService.initialize();
      await db.closeRegister(
        _register!.id!,
        closingAmount,
        closeNote,
        denominations: denomCounts,
        coinsAmount: coinsAmt,
      );
      final closedReg =
          (await db.registerRepo.getRegisterById(_register!.id!)) ??
              _register!.copyWith(
                closingAmount: closingAmount,
                status: 'closed',
                closedAt: DateTime.now().toIso8601String(),
                note: closeNote,
              );
      if (mounted) {
        final nav = Navigator.of(context);
        final parentContext = nav.context;
        nav.pop(true);
        if (parentContext.mounted) {
          showDialog(
            context: parentContext,
            builder: (_) => RegisterReportDialog(
              isZReport: true,
              register: closedReg,
              settings: widget.settings,
              actualCash: closingAmount,
              closeNote: closeNote,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to close register: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isClosing = false);
    }
  }

  Widget _fieldLabel(String label, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 8,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Container(
        width: 520,
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        padding: const EdgeInsets.all(24),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _register == null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(Icons.point_of_sale_rounded,
                            size: 40, color: Color(0xFF10B981)),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No Active Cash Register Session',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'You need to open an active cash register shift with opening cash float before taking sales.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                            fontSize: 13),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.lock_open_rounded, size: 18),
                        label: Text(
                            PosLocalization.tr('Open Register Shift Now',
                                settings: widget.settings),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final opened = await showDialog<bool>(
                            context: context,
                            builder: (_) => OpenRegisterDialog(
                                settings: widget.settings, isDismissible: true),
                          );
                          if (opened == true) {
                            _load();
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          side: const BorderSide(color: Color(0xFF4F46E5)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.summarize_outlined, size: 17),
                        label: Text(
                            PosLocalization.tr('My Daily Sales (Print)',
                                settings: widget.settings),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (_) =>
                                MyDailySalesDialog(settings: widget.settings),
                          );
                        },
                      ),
                    ],
                  )
                : Builder(
                    builder: (context) {
                      // ExpenseRepository, PurchaseRepository & SalesRepository already deduct cash payouts from totalSalesCash
                      final expectedCash = _register!.totalCashInRegister;
                      final isBlindMode =
                          widget.settings.blindRegisterClosing &&
                              !_supervisorRevealed;
                      return SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF064E3B)
                                                  .withValues(alpha: 0.5)
                                              : const Color(0xFFD1FAE5),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                            Icons.point_of_sale_rounded,
                                            color: Color(0xFF10B981),
                                            size: 20),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Cash Register Shift',
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.bold,
                                                color: isDark
                                                    ? Colors.white
                                                    : const Color(0xFF0F172A),
                                              ),
                                            ),
                                            Text(
                                              'Active register session balance & reconciliation',
                                              maxLines: 1,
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
                                      size: 20,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B)),
                                  onPressed: () => Navigator.of(context).pop(),
                                  splashRadius: 18,
                                ),
                              ],
                            ),
                            Divider(
                                height: 24,
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),

                            // Cash In / Safe Drop quick buttons
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFF10B981),
                                      side: const BorderSide(
                                          color: Color(0xFF10B981)),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                    icon: const Icon(
                                        Icons.add_circle_outline_rounded,
                                        size: 16),
                                    label: Text(
                                        PosLocalization.tr('Cash In (Float)',
                                            settings: widget.settings),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12)),
                                    onPressed: () =>
                                        _openCashMovementDialog('cash_in'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFD97706),
                                      side: const BorderSide(
                                          color: Color(0xFFD97706)),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8)),
                                    ),
                                    icon: const Icon(
                                        Icons.remove_circle_outline_rounded,
                                        size: 16),
                                    label: Text(
                                        PosLocalization.tr(
                                            'Cash Out (Safe Drop)',
                                            settings: widget.settings),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12)),
                                    onPressed: () =>
                                        _openCashMovementDialog('cash_out'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            if (isBlindMode) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7)
                                      .withValues(alpha: isDark ? 0.15 : 0.7),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: const Color(0xFFF59E0B)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.visibility_off_rounded,
                                        color: Color(0xFFD97706), size: 20),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        PosLocalization.tr(
                                            'Blind Shift Closing Active: Expected drawer cash is hidden until you submit physical counts and close the shift.',
                                            settings: widget.settings),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? const Color(0xFFFDE68A)
                                              : const Color(0xFF92400E),
                                        ),
                                      ),
                                    ),
                                    if (AuthService.currentUser?.isSuperAdmin ==
                                            true ||
                                        AuthService.currentUser?.hasPermission(
                                                'report.view') ==
                                            true)
                                      TextButton(
                                        onPressed: () => setState(() {
                                          _supervisorRevealed = true;
                                          _closingCashController.text =
                                              expectedCash.toStringAsFixed(2);
                                        }),
                                        child: Text(
                                            PosLocalization.tr('Reveal',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                            ] else ...[
                              // Info card
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0)),
                                ),
                                child: Column(
                                  children: [
                                    _row('Cashier:', _register!.cashierName,
                                        isDark),
                                    _row('Opened At:', _register!.openedAt,
                                        isDark),
                                    _row(
                                        'Opening Cash Float:',
                                        CurrencyFormatter.exact(
                                            (_register!.openingAmount)
                                                .toDouble(),
                                            currency: currency),
                                        isDark),
                                    _row(
                                        'Gross Cash Sales:',
                                        '+${CurrencyFormatter.exact(((_register!.totalSalesCash + _cashRefunds + _cashExpenses)).toDouble(), currency: currency)}',
                                        isDark),
                                    _row(
                                        'Card Sales:',
                                        CurrencyFormatter.exact(
                                            (_register!.totalSalesCard)
                                                .toDouble(),
                                            currency: currency),
                                        isDark),
                                    _row(
                                        'Other / Bank Sales:',
                                        CurrencyFormatter.exact(
                                            (_register!.totalSalesOther)
                                                .toDouble(),
                                            currency: currency),
                                        isDark),
                                    if (_register!.totalCashIn > 0)
                                      _row(
                                          'Cash In (Float Top-up):',
                                          '+${CurrencyFormatter.exact((_register!.totalCashIn).toDouble(), currency: currency)}',
                                          isDark),
                                    if (_register!.totalCashOut > 0)
                                      _row(
                                          'Cash Out (Safe Drop):',
                                          '-${CurrencyFormatter.exact((_register!.totalCashOut).toDouble(), currency: currency)}',
                                          isDark,
                                          isDeduct: true),
                                    if (_cashRefunds > 0)
                                      _row(
                                          'Cash Returns / Refunds:',
                                          '-${CurrencyFormatter.exact((_cashRefunds).toDouble(), currency: currency)}',
                                          isDark,
                                          isDeduct: true),
                                    if (_cashExpenses > 0)
                                      _row(
                                          'Cash Expenses Out of Drawer:',
                                          '-${CurrencyFormatter.exact((_cashExpenses).toDouble(), currency: currency)}',
                                          isDark,
                                          isDeduct: true),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),

                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF064E3B)
                                          .withValues(alpha: 0.4)
                                      : const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFFA7F3D0)),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'TOTAL EXPECTED CASH IN DRAWER:',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: isDark
                                              ? const Color(0xFF6EE7B7)
                                              : const Color(0xFF065F46),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          CurrencyFormatter.exact(
                                              (expectedCash).toDouble(),
                                              currency: currency),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: isDark
                                                ? const Color(0xFF6EE7B7)
                                                : const Color(0xFF065F46),
                                            fontSize: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                            ],

                            Text(
                              'Close Register Form',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 10),

                            // Denomination Counter Toggle Button
                            InkWell(
                              onTap: () => setState(() =>
                                  _showDenominations = !_showDenominations),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: const Color(0xFF4F46E5)
                                          .withValues(alpha: 0.4)),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.calculate_outlined,
                                            size: 18, color: Color(0xFF4F46E5)),
                                        const SizedBox(width: 8),
                                        Text(
                                          PosLocalization.tr(
                                              'Physical Note Counter',
                                              settings: widget.settings),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? const Color(0xFF93C5FD)
                                                : const Color(0xFF4F46E5),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Icon(
                                      _showDenominations
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      size: 18,
                                      color: const Color(0xFF4F46E5),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            if (_showDenominations) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                margin: const EdgeInsets.only(bottom: 14),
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
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        _denomInput(5000, isDark),
                                        const SizedBox(width: 8),
                                        _denomInput(1000, isDark),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        _denomInput(500, isDark),
                                        const SizedBox(width: 8),
                                        _denomInput(100, isDark),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        _denomInput(50, isDark),
                                        const SizedBox(width: 8),
                                        _denomInput(20, isDark),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        _denomInput(10, isDark),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 55,
                                                child: Text('Coins:',
                                                    style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: isDark
                                                            ? const Color(
                                                                0xFFCBD5E1)
                                                            : const Color(
                                                                0xFF475569))),
                                              ),
                                              Expanded(
                                                child: SizedBox(
                                                  height: 32,
                                                  child: TextField(
                                                    controller:
                                                        _coinsController,
                                                    keyboardType:
                                                        const TextInputType
                                                            .numberWithOptions(
                                                            decimal: true),
                                                    inputFormatters: InputValidators
                                                        .currencyInputFormatters,
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color: isDark
                                                            ? Colors.white
                                                            : const Color(
                                                                0xFF0F172A)),
                                                    onChanged: (_) =>
                                                        _recalculateFromDenominations(),
                                                    decoration: InputDecoration(
                                                      hintText: '0.00',
                                                      isDense: true,
                                                      contentPadding:
                                                          const EdgeInsets
                                                              .symmetric(
                                                              horizontal: 8,
                                                              vertical: 7),
                                                      filled: true,
                                                      fillColor: isDark
                                                          ? const Color(
                                                              0xFF1E293B)
                                                          : Colors.white,
                                                      border:
                                                          OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          6)),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            _fieldLabel(
                                'Actual Closing Cash Counted *', isDark),
                            TextField(
                              controller: _closingCashController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters:
                                  InputValidators.currencyInputFormatters,
                              onChanged: (_) => setState(() {}),
                              style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                prefixText: '$currency ',
                                prefixStyle: TextStyle(
                                    fontSize: 13,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                    fontWeight: FontWeight.bold),
                                isDense: true,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF0F172A)
                                    : Colors.white,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFCBD5E1)),
                                ),
                              ),
                            ),

                            // Discrepancy Live Status Banner (hidden in Blind Mode!)
                            if (!isBlindMode)
                              Builder(builder: (context) {
                                final entered = InputValidators.parseAmount(
                                    _closingCashController.text);
                                final expected = expectedCash;
                                final diff = entered - expected;
                                final isMatch = diff.abs() < 0.01;
                                final isShort = diff < -0.01;

                                return Container(
                                  margin: const EdgeInsets.only(top: 8),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isMatch
                                        ? const Color(0xFF10B981)
                                            .withValues(alpha: 0.12)
                                        : isShort
                                            ? const Color(0xFFEF4444)
                                                .withValues(alpha: 0.12)
                                            : const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isMatch
                                          ? const Color(0xFF10B981)
                                          : isShort
                                              ? const Color(0xFFEF4444)
                                              : const Color(0xFFF59E0B),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        isMatch
                                            ? Icons.check_circle_rounded
                                            : (isShort
                                                ? Icons.error_outline_rounded
                                                : Icons.info_outline_rounded),
                                        size: 15,
                                        color: isMatch
                                            ? const Color(0xFF059669)
                                            : isShort
                                                ? const Color(0xFFDC2626)
                                                : const Color(0xFFD97706),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          isMatch
                                              ? 'Balanced: Count matches expected cash exactly ($currency 0.00)'
                                              : isShort
                                                  ? 'CASH SHORT: Drawer is short by ${CurrencyFormatter.exact((diff.abs()).toDouble(), currency: currency)}'
                                                  : 'CASH OVER: Drawer has surplus of ${CurrencyFormatter.exact((diff).toDouble(), currency: currency)}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                            color: isMatch
                                                ? const Color(0xFF059669)
                                                : isShort
                                                    ? const Color(0xFFDC2626)
                                                    : const Color(0xFFD97706),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            const SizedBox(height: 12),

                            _fieldLabel('Closing Note (Optional)', isDark),
                            TextField(
                              controller: _closeNoteController,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A)),
                              decoration: InputDecoration(
                                hintText:
                                    'e.g. End of shift, cash balanced with drawer physical count',
                                hintStyle: TextStyle(
                                    fontSize: 13,
                                    color: isDark
                                        ? const Color(0xFF64748B)
                                        : const Color(0xFF94A3B8)),
                                isDense: true,
                                filled: true,
                                fillColor: isDark
                                    ? const Color(0xFF0F172A)
                                    : Colors.white,
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFCBD5E1)),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (!isBlindMode)
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                const Color(0xFF004EEB),
                                            side: const BorderSide(
                                                color: Color(0xFF004EEB)),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 14, vertical: 12),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8)),
                                          ),
                                          icon: const Icon(
                                              Icons.receipt_long_rounded,
                                              size: 16),
                                          label: Text(
                                              PosLocalization.tr(
                                                  'View X-Report',
                                                  settings: widget.settings),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                          onPressed: () {
                                            showDialog(
                                              context: context,
                                              builder: (_) =>
                                                  RegisterReportDialog(
                                                isZReport: false,
                                                register: _register!,
                                                settings: widget.settings,
                                              ),
                                            );
                                          },
                                        ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFF4F46E5),
                                          side: const BorderSide(
                                              color: Color(0xFF4F46E5)),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 12),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        icon: const Icon(
                                            Icons.summarize_outlined,
                                            size: 16),
                                        label: Text(
                                            PosLocalization.tr('My Daily Sales',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13)),
                                        onPressed: () {
                                          showDialog(
                                            context: context,
                                            builder: (_) => MyDailySalesDialog(
                                                settings: widget.settings),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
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
                                              horizontal: 16, vertical: 12),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        onPressed: () =>
                                            Navigator.of(context).pop(),
                                        child: Text(
                                            PosLocalization.tr('Cancel',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13)),
                                      ),
                                      const SizedBox(width: 10),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFFEF4444),
                                          foregroundColor: Colors.white,
                                          elevation: 0,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 18, vertical: 12),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                        icon: const Icon(Icons.lock_rounded,
                                            size: 16),
                                        label: const Text(
                                            'Close Shift (Z-Report)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13)),
                                        onPressed: _closeRegister,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
      ),
    );
  }

  Widget _denomInput(int value, bool isDark) {
    return Expanded(
      child: Row(
        children: [
          SizedBox(
            width: 50,
            child: Text(
              '$value x',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color:
                    isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
              ),
            ),
          ),
          Expanded(
            child: SizedBox(
              height: 32,
              child: TextField(
                controller: _denomControllers[value],
                keyboardType: TextInputType.number,
                inputFormatters: InputValidators.integerFormatters,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                onChanged: (_) => _recalculateFromDenominations(),
                decoration: InputDecoration(
                  hintText: '0',
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, bool isDark,
      {bool isDeduct = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B))),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDeduct
                  ? const Color(0xFFEF4444)
                  : (isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }
}
