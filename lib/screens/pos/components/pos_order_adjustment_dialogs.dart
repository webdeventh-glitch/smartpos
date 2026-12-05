import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/money.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import '../../../services/auth_service.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../utils/currency_formatter.dart';
import '../../../utils/input_validators.dart';

/// Category/Brand filter dialogs, Order/Item discount modals, Order tax selector,
/// and shipping charge modal for PosTerminalScreen.
class PosOrderAdjustmentDialogs {
  static void showCategoryFilter(
    BuildContext context, {
    required List<Category> categories,
    required int? selectedCategoryId,
    required ValueChanged<int?> onSelected,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Row(
          children: [
            const Icon(Icons.grid_view_outlined,
                color: Color(0xFF4F46E5), size: 20),
            const SizedBox(width: 8),
            Text(PosLocalization.tr('Filter by Category'),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textPrimary)),
            const SizedBox(width: 16),
            IconButton(
              icon: Icon(Icons.close, size: 18, color: textSecondary),
              onPressed: () => Navigator.pop(ctx),
              splashRadius: 16,
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading:
                    const Icon(Icons.all_inclusive, color: Color(0xFF4F46E5)),
                title: Text(PosLocalization.tr('All Categories'),
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: textPrimary)),
                trailing: selectedCategoryId == null
                    ? const Icon(Icons.check_circle,
                        color: Color(0xFF4F46E5), size: 20)
                    : null,
                onTap: () {
                  onSelected(null);
                  Navigator.pop(ctx);
                },
              ),
              Divider(height: 1, color: borderColor),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: categories.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: borderColor),
                  itemBuilder: (_, i) {
                    final cat = categories[i];
                    final isSel = selectedCategoryId == cat.id;
                    return ListTile(
                      title: Text(cat.name,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  isSel ? FontWeight.bold : FontWeight.w500,
                              color: textPrimary)),
                      trailing: isSel
                          ? const Icon(Icons.check_circle,
                              color: Color(0xFF4F46E5), size: 20)
                          : null,
                      onTap: () {
                        onSelected(cat.id);
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static void showBrandFilter(
    BuildContext context, {
    required List<Brand> brands,
    required int? selectedBrandId,
    required ValueChanged<int?> onSelected,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Row(
          children: [
            const Icon(Icons.branding_watermark_outlined,
                color: Color(0xFF4F46E5), size: 20),
            const SizedBox(width: 8),
            Text(PosLocalization.tr('Filter by Brand'),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textPrimary)),
            const SizedBox(width: 16),
            IconButton(
              icon: Icon(Icons.close, size: 18, color: textSecondary),
              onPressed: () => Navigator.pop(ctx),
              splashRadius: 16,
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading:
                    const Icon(Icons.all_inclusive, color: Color(0xFF4F46E5)),
                title: Text(PosLocalization.tr('All Brands'),
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: textPrimary)),
                trailing: selectedBrandId == null
                    ? const Icon(Icons.check_circle,
                        color: Color(0xFF4F46E5), size: 20)
                    : null,
                onTap: () {
                  onSelected(null);
                  Navigator.pop(ctx);
                },
              ),
              Divider(height: 1, color: borderColor),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: brands.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: borderColor),
                  itemBuilder: (_, i) {
                    final b = brands[i];
                    final isSel = selectedBrandId == b.id;
                    return ListTile(
                      title: Text(b.name,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  isSel ? FontWeight.bold : FontWeight.w500,
                              color: textPrimary)),
                      trailing: isSel
                          ? const Icon(Icons.check_circle,
                              color: Color(0xFF4F46E5), size: 20)
                          : null,
                      onTap: () {
                        onSelected(b.id);
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static void showOrderDiscount(
    BuildContext context, {
    required WidgetRef ref,
    required BusinessSettings settings,
    required VoidCallback onManualDiscountOverride,
  }) {
    if (ref.read(cartProvider).items.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Please add products to cart before applying discount.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final currentUser = AuthService.currentUser;
    final canGiveDiscount = currentUser == null
        ? true
        : currentUser.hasPermission('pos.give_discount');
    final maxDiscPercent = currentUser?.maxDiscountPercent ??
        ((currentUser?.isAdmin == true) ? 100.0 : 5.0);

    if (!canGiveDiscount) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Permission Denied: Discounting is disabled for this salesman account by the Owner.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final subtleBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);

    String tempType = ref.read(cartProvider).discountType;
    final controller = TextEditingController(
      text: ref.read(cartProvider).discountValue > 0
          ? (ref.read(cartProvider).discountValue.truncateToDouble() ==
                  ref.read(cartProvider).discountValue
              ? ref.read(cartProvider).discountValue.toInt().toString()
              : ref.read(cartProvider).discountValue.toString())
          : '',
    );
    final currency = settings.currencySymbol;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final cart = ref.read(cartProvider);
          final maxDiscBase = cart.salesSubtotal > 0 ? cart.salesSubtotal : 0.0;
          final inputVal = InputValidators.parseAmount(controller.text);
          double calcDiscAmt = 0.0;
          if (tempType == 'percentage') {
            calcDiscAmt =
                (maxDiscBase * (inputVal / 100.0)).clamp(0.0, maxDiscBase);
          } else {
            calcDiscAmt = inputVal.clamp(0.0, maxDiscBase);
          }
          final newTotal = (cart.subtotal -
                  calcDiscAmt +
                  cart.exclusiveOrderTax +
                  cart.shippingCharge)
              .clamp(0.0, double.infinity);

          return AlertDialog(
            backgroundColor: cardBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF312E81)
                        : const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.discount_outlined,
                      color: isDark
                          ? const Color(0xFFA5B4FC)
                          : const Color(0xFF4F46E5),
                      size: 20),
                ),
                const SizedBox(width: 10),
                Text(
                    PosLocalization.tr('Order Discount System',
                        settings: settings),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: textPrimary)),
                const SizedBox(width: 16),
                IconButton(
                  icon: Icon(Icons.close, size: 18, color: textSecondary),
                  onPressed: () => Navigator.pop(ctx),
                  splashRadius: 16,
                ),
              ],
            ),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PosLocalization.tr('Discount Type', settings: settings),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: textSecondary)),
                  const SizedBox(height: 8),

                  // Segmented Switcher: [ % Percentage ] [ Fixed Amount ]
                  Container(
                    height: 38,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: inputBorder),
                    ),
                    child: Row(
                      children: [
                        // Percentage Button
                        Expanded(
                          child: InkWell(
                            onTap: () =>
                                setDlgState(() => tempType = 'percentage'),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: tempType == 'percentage'
                                    ? const Color(0xFF4F46E5)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                boxShadow: tempType == 'percentage'
                                    ? [
                                        BoxShadow(
                                            color: const Color(0xFF4F46E5)
                                                .withValues(alpha: 0.25),
                                            blurRadius: 4,
                                            offset: const Offset(0, 1))
                                      ]
                                    : null,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.percent,
                                      size: 14,
                                      color: tempType == 'percentage'
                                          ? Colors.white
                                          : textSecondary),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Percentage (%)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: tempType == 'percentage'
                                          ? Colors.white
                                          : textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),

                        // Fixed Amount Button
                        Expanded(
                          child: InkWell(
                            onTap: () => setDlgState(() => tempType = 'fixed'),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: tempType == 'fixed'
                                    ? const Color(0xFF4F46E5)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                boxShadow: tempType == 'fixed'
                                    ? [
                                        BoxShadow(
                                            color: const Color(0xFF4F46E5)
                                                .withValues(alpha: 0.25),
                                            blurRadius: 4,
                                            offset: const Offset(0, 1))
                                      ]
                                    : null,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.payments_outlined,
                                      size: 14,
                                      color: tempType == 'fixed'
                                          ? Colors.white
                                          : textSecondary),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Fixed ($currency)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: tempType == 'fixed'
                                          ? Colors.white
                                          : textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Discount Value Input Field
                  Text(
                    tempType == 'percentage'
                        ? 'Enter Percentage Rate (%)'
                        : 'Enter Fixed Discount Amount ($currency)',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: textSecondary),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    inputFormatters: InputValidators.decimalFormatters,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(fontSize: 14, color: textPrimary),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: inputBg,
                      errorText: inputVal < 0
                          ? 'Discount cannot be negative'
                          : (tempType == 'percentage' && inputVal > 100
                              ? 'Must be between 0% and 100%'
                              : (tempType == 'percentage' &&
                                      inputVal > maxDiscPercent
                                  ? 'Exceeds max limit (${maxDiscPercent.toStringAsFixed(0)}%)'
                                  : null)),
                      prefixIcon: Icon(
                        tempType == 'percentage'
                            ? Icons.percent
                            : Icons.attach_money,
                        size: 18,
                        color: const Color(0xFF4F46E5),
                      ),
                      suffixText: tempType == 'percentage' ? '%' : currency,
                      suffixStyle: TextStyle(
                          fontWeight: FontWeight.bold, color: textSecondary),
                      hintText:
                          tempType == 'percentage' ? 'e.g. 10' : 'e.g. 150',
                      hintStyle: TextStyle(color: textSecondary),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder)),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                              color: Color(0xFF4F46E5), width: 1.5)),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),

                  // Quick Preset Chips
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: tempType == 'percentage'
                        ? [
                            _presetChip(
                                '0%', 0, controller, setDlgState, isDark),
                            _presetChip(
                                '5%', 5, controller, setDlgState, isDark),
                            _presetChip(
                                '10%', 10, controller, setDlgState, isDark),
                            _presetChip(
                                '15%', 15, controller, setDlgState, isDark),
                            _presetChip(
                                '20%', 20, controller, setDlgState, isDark),
                            _presetChip(
                                '25%', 25, controller, setDlgState, isDark),
                            _presetChip(
                                '50%', 50, controller, setDlgState, isDark),
                          ]
                        : [
                            _presetChip(
                                'Clear', 0, controller, setDlgState, isDark),
                            _presetChip(
                                '50', 50, controller, setDlgState, isDark),
                            _presetChip(
                                '100', 100, controller, setDlgState, isDark),
                            _presetChip(
                                '200', 200, controller, setDlgState, isDark),
                            _presetChip(
                                '500', 500, controller, setDlgState, isDark),
                            _presetChip(
                                '1000', 1000, controller, setDlgState, isDark),
                          ],
                  ),
                  const SizedBox(height: 14),

                  // Live Calculation Preview Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Subtotal:',
                                style: TextStyle(
                                    fontSize: 12, color: textSecondary)),
                            Text(
                                CurrencyFormatter.exact(
                                    (ref.read(cartProvider).subtotal)
                                        .toDouble(),
                                    currency: currency),
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: textPrimary)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Discount (${tempType == 'percentage' ? '${inputVal.toStringAsFixed(0)}%' : 'Fixed'}):',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFEF4444),
                                  fontWeight: FontWeight.bold),
                            ),
                            Text(
                                '- ${CurrencyFormatter.exact((calcDiscAmt).toDouble(), currency: currency)}',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFEF4444))),
                          ],
                        ),
                        Divider(height: 12, color: borderColor),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                                PosLocalization.tr('New Total Payable:',
                                    settings: settings),
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF16A34A))),
                            Text(
                                CurrencyFormatter.exact((newTotal).toDouble(),
                                    currency: currency),
                                style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF16A34A))),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  onManualDiscountOverride();
                  ref
                      .read(cartProvider.notifier)
                      .setOrderDiscount('fixed', 0.0);
                  Navigator.pop(ctx);
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                      content: Text(PosLocalization.tr('Discount removed.',
                          settings: settings)),
                      backgroundColor: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFF475569),
                      duration: const Duration(milliseconds: 900),
                    ),
                  );
                },
                child: Text(
                    PosLocalization.tr('Clear Discount', settings: settings),
                    style: const TextStyle(
                        color: Color(0xFFEF4444), fontWeight: FontWeight.bold)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  final parsed = InputValidators.parseAmount(controller.text);

                  if (parsed < 0 || !parsed.isFinite) {
                    AppToast.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Discount cannot be negative.'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  if (tempType == 'percentage' && parsed > 100) {
                    AppToast.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                            'Percentage discount must be between 0% and 100%.'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  if (tempType == 'percentage' && parsed > maxDiscPercent) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                            'Limit Exceeded: Maximum authorized discount for this salesman is ${maxDiscPercent.toStringAsFixed(0)}%!'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  if (tempType == 'fixed' &&
                      ref.read(cartProvider).subtotal > 0) {
                    final effectivePct =
                        (parsed / ref.read(cartProvider).subtotal) * 100.0;
                    if (effectivePct > maxDiscPercent) {
                      AppToast.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Fixed discount exceeds your maximum authorized rate of ${maxDiscPercent.toStringAsFixed(0)}%!'),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return;
                    }
                  }

                  final totalCartCost = ref.read(cartProvider).items.fold(
                    0.0,
                    (sum, it) {
                      if (it.quantity <= 0) return sum;
                      final mult =
                          it.unitMultiplier > 0 ? it.unitMultiplier : 1.0;
                      final baseUnitCost = it.unitCostAtSale > 0
                          ? it.unitCostAtSale
                          : it.product.purchasePrice;
                      final unitCost = baseUnitCost * mult;
                      final totalUnits = it.quantity + it.bonusQuantity;
                      return sum + (unitCost * totalUnits);
                    },
                  );
                  final netOrderTotal =
                      ref.read(cartProvider).subtotal - calcDiscAmt;
                  if (totalCartCost > 0 &&
                      netOrderTotal < totalCartCost - 0.01) {
                    final isSuper = currentUser?.isSuperAdmin == true;
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isSuper
                              ? 'Loss Guard Blocked: Total invoice after discount (${CurrencyFormatter.exact((netOrderTotal).toDouble(), currency: currency)}) cannot be lower than total cost (${CurrencyFormatter.exact((totalCartCost).toDouble(), currency: currency)})!'
                              : PosLocalization.tr(
                                  'Loss Guard Blocked: Total invoice after discount cannot be lower than total cost price!',
                                  settings: settings),
                        ),
                        backgroundColor: Colors.red,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                    return;
                  }

                  onManualDiscountOverride();
                  ref
                      .read(cartProvider.notifier)
                      .setOrderDiscount(tempType, parsed);
                  Navigator.pop(ctx);

                  final saved = ref.read(cartProvider).calculatedDiscount;
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ref.read(cartProvider).discountValue > 0
                            ? 'Discount applied: ${CurrencyFormatter.exact((saved).toDouble(), currency: currency)} saved!'
                            : 'Discount updated.',
                      ),
                      backgroundColor: const Color(0xFF16A34A),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
                child: const Text('Apply Discount',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  static Widget _presetChip(
    String label,
    double val,
    TextEditingController c,
    StateSetter setDlgState, [
    bool isDark = false,
  ]) {
    return InkWell(
      onTap: () {
        setDlgState(() {
          c.text = val > 0
              ? (val.truncateToDouble() == val
                  ? val.toInt().toString()
                  : val.toString())
              : '';
        });
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF312E81) : const Color(0xFFEEF2FF),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF4338CA) : const Color(0xFFC7D2FE)),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isDark
                    ? const Color(0xFFA5B4FC)
                    : const Color(0xFF4F46E5))),
      ),
    );
  }

  static void showItemDiscount(
    BuildContext context, {
    required WidgetRef ref,
    required CartItem item,
    required int index,
    required BusinessSettings settings,
    required int? Function(String? expiryDate) getDaysUntilExpiry,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final subtleBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);

    final currentUser = AuthService.currentUser;
    final canEditPrice = currentUser == null
        ? false
        : currentUser.hasPermission('pos.edit_price');
    final canGiveDiscount = currentUser == null
        ? true
        : currentUser.hasPermission('pos.give_discount');
    final maxDiscPercent = currentUser?.maxDiscountPercent ??
        ((currentUser?.isAdmin == true) ? 100.0 : 5.0);

    String lineDiscType =
        (item.discountType == 'percentage' || item.packDiscount > 0)
            ? 'percentage'
            : 'fixed';
    final initialDisc = lineDiscType == 'percentage'
        ? (item.discountValue > 0 ? item.discountValue : item.packDiscount)
        : (item.discount > 0 ? item.discount : item.discountValue);
    final bonusEnabled = settings.enableBonusSystem;
    bool resetBonusToAuto = !item.manualBonusOverride;
    final priceCtrl =
        TextEditingController(text: item.unitPrice.toStringAsFixed(2));
    final bonusCtrl = TextEditingController(
      text: (bonusEnabled && item.bonusQuantity > 0)
          ? (item.bonusQuantity.truncateToDouble() == item.bonusQuantity
              ? item.bonusQuantity.toInt().toString()
              : item.bonusQuantity.toString())
          : '0',
    );
    final discCtrl = TextEditingController(
      text: initialDisc > 0
          ? (initialDisc.truncateToDouble() == initialDisc
              ? initialDisc.toInt().toString()
              : initialDisc.toString())
          : '',
    );
    final currency = settings.currencySymbol;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final curUnitPrice = priceCtrl.text.trim().isEmpty
              ? item.unitPrice
              : InputValidators.parseAmount(priceCtrl.text);
          final curBonus = InputValidators.parseAmount(bonusCtrl.text);
          final curDiscVal = InputValidators.parseAmount(discCtrl.text);
          final packVal = curUnitPrice * item.quantity;
          final maxLineDisc = packVal > 0 ? packVal : 0.0;
          double lineDiscAmt = 0.0;
          if (lineDiscType == 'percentage') {
            lineDiscAmt =
                (maxLineDisc * (curDiscVal / 100.0)).clamp(0.0, maxLineDisc);
          } else {
            lineDiscAmt = curDiscVal.clamp(0.0, maxLineDisc);
          }
          final lineSubtotal = packVal - lineDiscAmt;

          return AlertDialog(
            backgroundColor: cardBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            title: Row(
              children: [
                const Icon(Icons.edit_note_rounded,
                    color: Color(0xFF4F46E5), size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Item Pricing: ${item.product.name}',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, size: 18, color: textSecondary),
                  onPressed: () => Navigator.pop(ctx),
                  splashRadius: 16,
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Unit Price
                  Row(
                    children: [
                      Text('Unit Price ($currency)',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: textSecondary)),
                      const SizedBox(width: 16),
                      if (!canEditPrice)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(4)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.lock_rounded,
                                  size: 10, color: Color(0xFFD97706)),
                              const SizedBox(width: 3),
                              Text(
                                  PosLocalization.tr('Locked by Owner',
                                      settings: settings),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFD97706))),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: priceCtrl,
                    readOnly: !canEditPrice,
                    inputFormatters: InputValidators.decimalFormatters,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                        fontSize: 14,
                        color: !canEditPrice
                            ? const Color(0xFF94A3B8)
                            : textPrimary),
                    decoration: InputDecoration(
                      errorText:
                          priceCtrl.text.trim().isNotEmpty && curUnitPrice <= 0
                              ? 'Unit price must be greater than 0'
                              : null,
                      filled: true,
                      fillColor: !canEditPrice
                          ? (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9))
                          : inputBg,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder)),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 12),

                  if (!canGiveDiscount) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_outline,
                              color: Colors.red, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              PosLocalization.tr(
                                  'Discounts are restricted for this account by the Business Owner.',
                                  settings: settings),
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // Discount Type
                    Row(
                      children: [
                        Text(
                            PosLocalization.tr('Discount Type',
                                settings: settings),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: textSecondary)),
                        const SizedBox(width: 16),
                        Text(
                            PosLocalization.trParams('Max Limit: {max}%',
                                {'max': maxDiscPercent.toStringAsFixed(0)},
                                settings: settings),
                            style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF4F46E5))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 34,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: inputBorder),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => setDlgState(
                                  () => lineDiscType = 'percentage'),
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: lineDiscType == 'percentage'
                                      ? const Color(0xFF4F46E5)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Percentage (%)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: lineDiscType == 'percentage'
                                        ? Colors.white
                                        : textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: InkWell(
                              onTap: () =>
                                  setDlgState(() => lineDiscType = 'fixed'),
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: lineDiscType == 'fixed'
                                      ? const Color(0xFF4F46E5)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Fixed ($currency)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: lineDiscType == 'fixed'
                                        ? Colors.white
                                        : textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Discount Value
                    Text(
                      lineDiscType == 'percentage'
                          ? 'Discount Rate (%)'
                          : 'Discount Amount ($currency)',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: textSecondary),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: discCtrl,
                      inputFormatters: InputValidators.decimalFormatters,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(fontSize: 14, color: textPrimary),
                      decoration: InputDecoration(
                        errorText: curDiscVal < 0
                            ? 'Discount cannot be negative'
                            : (lineDiscType == 'percentage' && curDiscVal > 100
                                ? 'Must be 0% - 100%'
                                : (lineDiscType == 'percentage' &&
                                        curDiscVal > maxDiscPercent
                                    ? 'Exceeds max limit (${maxDiscPercent.toStringAsFixed(0)}%)'
                                    : null)),
                        filled: true,
                        fillColor: inputBg,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: inputBorder)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: inputBorder)),
                        suffixText:
                            lineDiscType == 'percentage' ? '%' : currency,
                        suffixStyle: TextStyle(
                            fontWeight: FontWeight.bold, color: textSecondary),
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Preview & Bonus Quantity
                  if (bonusEnabled) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                PosLocalization.tr('Bonus / Free Qty',
                                    settings: settings),
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: textSecondary),
                              ),
                              if (item.product.bonusQty > 0)
                                Text(
                                  'Scheme: ${item.product.bonusQty.truncateToDouble() == item.product.bonusQty ? item.product.bonusQty.toInt() : item.product.bonusQty} free / ${item.product.bonusMinQty.truncateToDouble() == item.product.bonusMinQty ? item.product.bonusMinQty.toInt() : item.product.bonusMinQty} paid',
                                  style: TextStyle(
                                      fontSize: 10.5, color: textSecondary),
                                ),
                            ],
                          ),
                        ),
                        if (item.product.bonusQty > 0)
                          TextButton(
                            onPressed: () {
                              final autoVal = item.quantity > 0
                                  ? item.product
                                      .calculateAutoBonus(item.quantity)
                                  : 0.0;
                              setDlgState(() {
                                resetBonusToAuto = true;
                                bonusCtrl.text =
                                    autoVal.truncateToDouble() == autoVal
                                        ? autoVal.toInt().toString()
                                        : autoVal.toString();
                              });
                            },
                            child: const Text('Auto',
                                style: TextStyle(fontSize: 11)),
                          ),
                        SizedBox(
                          width: 110,
                          child: TextField(
                            controller: bonusCtrl,
                            inputFormatters: InputValidators.decimalFormatters,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: textPrimary),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: inputBg,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: inputBorder)),
                              enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: inputBorder)),
                            ),
                            onChanged: (_) => setDlgState(() {
                              resetBonusToAuto = false;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Preview
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                            bonusEnabled && curBonus > 0
                                ? 'Line Subtotal (${item.quantity.toInt()} + ${curBonus.toInt()} free):'
                                : 'Line Subtotal (${item.quantity.toInt()}):',
                            style:
                                TextStyle(fontSize: 12, color: textSecondary)),
                        Text(
                            CurrencyFormatter.exact((lineSubtotal).toDouble(),
                                currency: currency),
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: textPrimary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  ref.read(cartProvider.notifier).updateLineItem(
                        index,
                        unitPrice: item.unitPrice,
                        discount: 0.0,
                        packDiscount: 0.0,
                        discountType: 'fixed',
                        discountValue: 0.0,
                      );
                  Navigator.pop(ctx);
                },
                child: const Text('Clear Discount',
                    style: TextStyle(color: Color(0xFFEF4444))),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white),
                onPressed: () {
                  final newPrice =
                      double.tryParse(priceCtrl.text.trim()) ?? item.unitPrice;
                  final newDisc = double.tryParse(discCtrl.text.trim()) ?? 0.0;

                  if (newPrice != item.unitPrice && !canEditPrice) {
                    AppToast.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              'Permission Denied: Changing unit prices is not authorized for this salesman account.'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (newDisc > 0 && !canGiveDiscount) {
                    AppToast.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              'Permission Denied: Discounts are disabled for this account.'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (newDisc < 0) {
                    AppToast.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Discount cannot be negative.'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (lineDiscType == 'percentage' && newDisc > 100) {
                    AppToast.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              'Percentage discount must be between 0% and 100%.'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (lineDiscType == 'percentage' &&
                      newDisc > maxDiscPercent) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                          content: Text(
                              'Limit Exceeded: Maximum authorized discount is ${maxDiscPercent.toStringAsFixed(0)}%!'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (lineDiscType == 'fixed' && item.unitPrice > 0) {
                    final effective =
                        (newDisc / (item.unitPrice * item.quantity)) * 100.0;
                    if (effective > maxDiscPercent) {
                      AppToast.of(context).showSnackBar(
                        SnackBar(
                            content: Text(
                                'Fixed discount exceeds maximum allowed rate of ${maxDiscPercent.toStringAsFixed(0)}%!'),
                            backgroundColor: Colors.red),
                      );
                      return;
                    }
                  }

                  final newBonus = bonusEnabled
                      ? InputValidators.parseAmount(bonusCtrl.text)
                          .clamp(0.0, 99999.0)
                      : 0.0;
                  double effectiveDiscAmt = 0.0;
                  if (lineDiscType == 'percentage') {
                    effectiveDiscAmt = (newPrice * (newDisc / 100.0));
                  } else {
                    effectiveDiscAmt =
                        item.quantity > 0 ? (newDisc / item.quantity) : newDisc;
                  }
                  final netSellingPerUnit = newPrice - effectiveDiscAmt;
                  final mult =
                      item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
                  final baseCostPrice = item.unitCostAtSale > 0
                      ? item.unitCostAtSale
                      : item.product.purchasePrice;
                  final minCostPrice = baseCostPrice * mult;
                  final totalLineRev = netSellingPerUnit * item.quantity;
                  final totalLineCost =
                      minCostPrice * (item.quantity + newBonus);

                  if (item.quantity > 0 &&
                      minCostPrice > 0 &&
                      totalLineRev < totalLineCost - 0.01) {
                    final isSuper = currentUser?.isSuperAdmin == true;
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isSuper
                              ? 'Loss Guard Blocked: Line net revenue (${CurrencyFormatter.exact(totalLineRev, currency: currency)}) cannot be lower than total cost including bonus qty (${CurrencyFormatter.exact(totalLineCost, currency: currency)})!'
                              : PosLocalization.tr(
                                  'Loss Guard Blocked: Net selling price cannot be lower than purchase cost price!',
                                  settings: settings),
                        ),
                        backgroundColor: Colors.red,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                    return;
                  }

                  ref.read(cartProvider.notifier).updateLineItem(
                        index,
                        unitPrice: newPrice,
                        discount: lineDiscType == 'percentage' ? 0.0 : newDisc,
                        packDiscount:
                            lineDiscType == 'percentage' ? newDisc : 0.0,
                        discountType: lineDiscType,
                        discountValue: newDisc,
                        bonusQuantity: newBonus,
                        manualBonusOverride:
                            bonusEnabled ? !resetBonusToAuto : false,
                      );
                  Navigator.pop(ctx);
                },
                child: const Text('Update Item'),
              ),
            ],
          );
        },
      ),
    );
  }

  static Future<void> showOrderTax(
    BuildContext context, {
    required WidgetRef ref,
    required BusinessSettings settings,
    required Future<DatabaseService> dbFuture,
    required List<TaxRate> taxRates,
    required List<TaxGroup> taxGroups,
    required void Function(List<TaxRate> rates, List<TaxGroup> groups)
        onTaxesLoaded,
  }) async {
    var activeTaxRates = taxRates;
    var activeTaxGroups = taxGroups;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    if (activeTaxRates.isEmpty || activeTaxGroups.isEmpty) {
      final db = await dbFuture;
      final rates = await db.getTaxRates();
      final groups = await db.getTaxGroups();
      activeTaxRates = rates;
      activeTaxGroups = groups;
      onTaxesLoaded(rates, groups);
    }
    if (!context.mounted) return;

    final cartSnap = ref.read(cartProvider);
    final isEffectiveInclusive = cartSnap.effectiveIsTaxInclusive;
    final taxableBase = cartSnap.grossAfterDiscount;
    final controller = TextEditingController(
        text: ref.read(cartProvider).orderTax > 0
            ? ref.read(cartProvider).orderTax.toStringAsFixed(2)
            : '');
    final currency = settings.currencySymbol;
    TaxGroup? chosenGroup = cartSnap.selectedTaxGroup;
    TaxRate? chosenRate = cartSnap.selectedTaxRate;
    Map<String, double> previewBreakdown =
        Map<String, double>.from(cartSnap.taxBreakdown);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: cardBg,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text(
              PosLocalization.tr('Order Tax & Compound Tax Groups',
                  settings: settings),
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: textPrimary)),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (activeTaxGroups.isNotEmpty) ...[
                    Text(
                        'Compound / Group Taxes (Taxable: ${CurrencyFormatter.exact((taxableBase).toDouble(), currency: currency)}):',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: activeTaxGroups.map((g) {
                        final selected = chosenGroup?.id == g.id;
                        final eff = g.computeEffectiveRate(activeTaxRates);
                        return ChoiceChip(
                          label: Text(
                            '${g.name} (${g.isCompound ? "Compound" : "Additive"} ${eff.toStringAsFixed(2)}%)',
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: selected,
                          onSelected: (_) {
                            final Map<String, double> bd;
                            final double tot;
                            if (isEffectiveInclusive) {
                              tot = eff > 0
                                  ? Money.round2(
                                      taxableBase * eff / (100.0 + eff))
                                  : 0.0;
                              final exTaxBase =
                                  Money.clampNonNegative(taxableBase - tot);
                              bd = Map<String, double>.from(
                                g.calculateBreakdown(exTaxBase, activeTaxRates),
                              );
                              if (bd.isNotEmpty) {
                                final sumBk = bd.values.fold<int>(
                                    0, (s, v) => s + Money.toPaisa(v));
                                final diff = Money.toPaisa(tot) - sumBk;
                                if (diff != 0) {
                                  final lastKey = bd.keys.last;
                                  bd[lastKey] = Money.fromPaisa(
                                      Money.toPaisa(bd[lastKey]!) + diff);
                                }
                              }
                            } else {
                              bd = g.calculateBreakdown(
                                  taxableBase, activeTaxRates);
                              tot = g.calculateTotalTax(
                                  taxableBase, activeTaxRates);
                            }
                            setDlgState(() {
                              chosenGroup = g;
                              chosenRate = null;
                              previewBreakdown = bd;
                              controller.text = tot.toStringAsFixed(2);
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (activeTaxRates.isNotEmpty) ...[
                    Text(
                        PosLocalization.tr('Single Tax Rates:',
                            settings: settings),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: activeTaxRates.map((r) {
                        final selected =
                            chosenRate?.id == r.id && chosenGroup == null;
                        return ChoiceChip(
                          label: Text(
                              '${r.name} (${r.amount.toStringAsFixed(1)}%)',
                              style: const TextStyle(fontSize: 11)),
                          selected: selected,
                          onSelected: (_) {
                            final amt = isEffectiveInclusive
                                ? (r.amount > 0
                                    ? Money.round2(taxableBase *
                                        r.amount /
                                        (100.0 + r.amount))
                                    : 0.0)
                                : Money.round2(
                                    taxableBase * (r.amount / 100.0));
                            setDlgState(() {
                              chosenGroup = null;
                              chosenRate = r;
                              previewBreakdown = {
                                '${r.name} (${r.amount}%)': amt
                              };
                              controller.text = amt.toStringAsFixed(2);
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (previewBreakdown.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF312E81)
                                : const Color(0xFFC7D2FE)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Tax Breakdown:',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: textPrimary)),
                          const SizedBox(height: 4),
                          ...previewBreakdown.entries.map(
                            (e) => Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(e.key,
                                    style: TextStyle(
                                        fontSize: 11.5, color: textSecondary)),
                                Text(
                                    CurrencyFormatter.exact(
                                        (e.value).toDouble(),
                                        currency: currency),
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: textPrimary)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Text('Custom / Manual Tax Override ($currency):',
                      style: TextStyle(fontSize: 12, color: textSecondary)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: controller,
                    inputFormatters: InputValidators.decimalFormatters,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(fontSize: 14, color: textPrimary),
                    onChanged: (_) {
                      if (chosenGroup != null || chosenRate != null) {
                        setDlgState(() {
                          chosenGroup = null;
                          chosenRate = null;
                          previewBreakdown = {};
                        });
                      }
                    },
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: inputBg,
                      prefixText: '$currency ',
                      prefixStyle: TextStyle(
                          color: textPrimary, fontWeight: FontWeight.bold),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder)),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                ref.read(cartProvider.notifier).setOrderTax(0.0);
                Navigator.pop(ctx);
              },
              child: const Text('Clear'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white),
              onPressed: () {
                final notifier = ref.read(cartProvider.notifier);
                if (chosenGroup != null) {
                  notifier.applyTaxGroup(chosenGroup, activeTaxRates);
                } else if (chosenRate != null) {
                  notifier.applyTaxRate(chosenRate);
                } else {
                  final parsed = double.tryParse(controller.text.trim()) ?? 0.0;
                  notifier.setOrderTax(parsed < 0.0 ? 0.0 : parsed);
                }
                Navigator.pop(ctx);
              },
              child: Text(PosLocalization.tr('Apply Tax', settings: settings)),
            ),
          ],
        ),
      ),
    );
  }

  static void showShipping(
    BuildContext context, {
    required WidgetRef ref,
    required BusinessSettings settings,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    final controller = TextEditingController(
        text: ref.read(cartProvider).shippingCharge > 0
            ? ref.read(cartProvider).shippingCharge.toString()
            : '');
    final currency = settings.currencySymbol;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
            PosLocalization.tr('Shipping & Delivery Charges',
                settings: settings),
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 16, color: textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                PosLocalization.tr('Enter Delivery / Shipping Charge:',
                    settings: settings),
                style: TextStyle(fontSize: 12, color: textSecondary)),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              inputFormatters: InputValidators.decimalFormatters,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(fontSize: 14, color: textPrimary),
              decoration: InputDecoration(
                filled: true,
                fillColor: inputBg,
                prefixText: '$currency ',
                prefixStyle:
                    TextStyle(color: textPrimary, fontWeight: FontWeight.bold),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: inputBorder)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: inputBorder)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(cartProvider.notifier).setShippingCharge(0.0);
              Navigator.pop(ctx);
            },
            child: Text(PosLocalization.tr('Clear', settings: settings)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white),
            onPressed: () {
              final parsed = double.tryParse(controller.text.trim()) ?? 0.0;
              ref
                  .read(cartProvider.notifier)
                  .setShippingCharge(parsed < 0.0 ? 0.0 : parsed);
              Navigator.pop(ctx);
            },
            child: Text(PosLocalization.tr('Save', settings: settings)),
          ),
        ],
      ),
    );
  }
}
