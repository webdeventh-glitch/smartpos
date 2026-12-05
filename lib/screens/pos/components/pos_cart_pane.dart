import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/product_thumbnail.dart';
import '../../../widgets/smart_menu_dropdown.dart';
import 'pos_ui_widgets.dart';
import '../../../utils/currency_formatter.dart';
import '../../../utils/input_validators.dart';

/// Left-hand order cart, customer header bar, wholesale/promo controls, and
/// interactive cart table for PosTerminalScreen.
class PosCartPane extends ConsumerWidget {
  final BusinessSettings settings;
  final List<CommissionAgent> commissionAgents;
  final CommissionAgent? selectedCommissionAgent;
  final ValueChanged<CommissionAgent?> onCommissionAgentChanged;
  final String appliedPromoRuleName;
  final GlobalKey customerBoxKey;
  final LayerLink customerDropdownLink;
  final Object customerDropdownTapGroup;
  final Contact? selectedCustomer;
  final TextEditingController customWalkInNameCtrl;
  final TextEditingController? representativeNameCtrl;
  final bool isWholesaleMode;
  final VoidCallback onToggleWholesaleMode;
  final VoidCallback onOpenCustomProductDialog;
  final VoidCallback onOpenCustomerSearchModal;
  final VoidCallback onResetToWalkInCustomer;
  final VoidCallback onShowPromptWalkInNameDialog;
  final VoidCallback onOpenQuickCustomerModal;
  final VoidCallback onReceiveCustomerDuePayment;
  final Widget barcodeSearchRow;
  final Widget Function(CartItem item, int index, bool isDark)
      unitDropdownBuilder;
  final Widget summaryBar;
  final void Function(CartItem item, int index) onOpenQuantityDialog;
  final void Function(CartItem item, int index) onShowItemDiscountDialog;
  final void Function(int index) onTryIncrementCartItem;
  final void Function(int index)? onDecrementCartItem;
  final void Function(int index)? onRemoveCartItem;
  final int? Function(String? expiryDate) getDaysUntilExpiry;
  final bool isDark;
  final bool isSmallScreen;
  final bool isTabletCompact;
  final bool isTouchFriendly;
  final Color cardBg;
  final Color subtleBg;
  final Color borderColor;
  final Color inputBg;
  final Color inputBorder;
  final Color textPrimary;
  final Color textSecondary;
  final String currency;
  final int? selectedCartIndex;
  final ValueChanged<int>? onSelectCartItem;
  final ScrollController? cartScrollController;

  const PosCartPane({
    super.key,
    required this.settings,
    required this.commissionAgents,
    required this.selectedCommissionAgent,
    required this.onCommissionAgentChanged,
    required this.appliedPromoRuleName,
    required this.customerBoxKey,
    required this.customerDropdownLink,
    required this.customerDropdownTapGroup,
    required this.selectedCustomer,
    required this.customWalkInNameCtrl,
    this.representativeNameCtrl,
    required this.isWholesaleMode,
    required this.onToggleWholesaleMode,
    required this.onOpenCustomProductDialog,
    required this.onOpenCustomerSearchModal,
    required this.onResetToWalkInCustomer,
    required this.onShowPromptWalkInNameDialog,
    required this.onOpenQuickCustomerModal,
    required this.onReceiveCustomerDuePayment,
    required this.barcodeSearchRow,
    required this.unitDropdownBuilder,
    required this.summaryBar,
    required this.onOpenQuantityDialog,
    required this.onShowItemDiscountDialog,
    required this.onTryIncrementCartItem,
    this.onDecrementCartItem,
    this.onRemoveCartItem,
    required this.getDaysUntilExpiry,
    required this.isDark,
    required this.isSmallScreen,
    required this.isTabletCompact,
    required this.isTouchFriendly,
    required this.cardBg,
    required this.subtleBg,
    required this.borderColor,
    required this.inputBg,
    required this.inputBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.currency,
    this.selectedCartIndex,
    this.onSelectCartItem,
    this.cartScrollController,
  });

  Widget _posShortcutBadge(
    String keyLabel, {
    bool onSolid = false,
    Color? fgColor,
    required bool isDark,
  }) =>
      PosShortcutBadge(
        keyLabel: keyLabel,
        onSolid: onSolid,
        fgColor: fgColor,
        isDark: isDark,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cartState = ref.watch(cartProvider);
    final cartItems = cartState.items;
    return Container(
      color: cardBg,
      child: Column(
        children: [
          // Row 1: Dedicated Full-Width Customer Selector & Live Search (F3)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (commissionAgents.isNotEmpty ||
                    appliedPromoRuleName.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        if (commissionAgents.isNotEmpty) ...[
                          const Icon(Icons.badge_outlined,
                              size: 15, color: Color(0xFF4F46E5)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: SmartMenuDropdown<CommissionAgent?>(
                              value: selectedCommissionAgent,
                              items: <CommissionAgent?>[
                                null,
                                ...commissionAgents,
                              ],
                              compact: true,
                              menuMinWidth: 220,
                              textStyle: const TextStyle(fontSize: 11.5),
                              hintText: PosLocalization.tr(
                                  'Assign Commission Agent (optional)',
                                  settings: settings),
                              labelBuilder: (a) => a == null
                                  ? PosLocalization.tr('No Commission Agent',
                                      settings: settings)
                                  : PosLocalization.trParams(
                                      'Agent: {name} ({pct}%)',
                                      {
                                        'name': a.name,
                                        'pct': a.commissionPercent
                                            .toStringAsFixed(1),
                                      },
                                      settings: settings),
                              onChanged: onCommissionAgentChanged,
                            ),
                          ),
                        ],
                        if (appliedPromoRuleName.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: const Color(0xFF10B981)),
                              ),
                              child: Text(
                                'Promo Applied: $appliedPromoRuleName',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF10B981)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: Row(
                        children: [
                          // Customer Selector with Live Search (F3) - Expanded
                          Expanded(
                            child: TapRegion(
                              groupId: customerDropdownTapGroup,
                              child: CompositedTransformTarget(
                                link: customerDropdownLink,
                                child: Container(
                                  key: customerBoxKey,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: inputBg,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: inputBorder),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: onOpenCustomerSearchModal,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                                left: 8, right: 2),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                    Icons
                                                        .person_outline_rounded,
                                                    size: 17,
                                                    color: Color(0xFF4F46E5)),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                  child: Text(
                                                    (selectedCustomer == null ||
                                                                selectedCustomer!
                                                                    .name
                                                                    .toLowerCase()
                                                                    .contains(
                                                                        'walk-in') ||
                                                                selectedCustomer!
                                                                    .name
                                                                    .toLowerCase()
                                                                    .contains(
                                                                        'walk in')) &&
                                                            customWalkInNameCtrl
                                                                .text
                                                                .trim()
                                                                .isNotEmpty
                                                        ? 'Walk-in: ${customWalkInNameCtrl.text.trim()}'
                                                        : PosLocalization.tr(
                                                            selectedCustomer
                                                                    ?.name ??
                                                                'General Walk-in Shopper',
                                                            settings: settings,
                                                          ),
                                                    style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: textPrimary),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (ref
                                                        .watch(cartProvider)
                                                        .activeCustomerGroup !=
                                                    null) ...[
                                                  const SizedBox(width: 6),
                                                  Builder(
                                                    builder: (_) {
                                                      final grp = ref
                                                          .watch(cartProvider)
                                                          .activeCustomerGroup!;
                                                      final pctTag = grp
                                                                  .amount ==
                                                              0
                                                          ? ''
                                                          : (grp.amount < 0
                                                              ? ' ${grp.amount.toStringAsFixed(0)}%'
                                                              : ' +${grp.amount.toStringAsFixed(0)}%');
                                                      return Flexible(
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal: 6,
                                                                  vertical: 2),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: const Color(
                                                                0xFF4F46E5),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        4),
                                                          ),
                                                          child: Text(
                                                            '${grp.name}$pctTag',
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: const TextStyle(
                                                                fontSize: 10,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                color: Colors
                                                                    .white),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ],
                                                const SizedBox(width: 4),
                                                _posShortcutBadge('F3',
                                                    isDark: isDark),
                                                const SizedBox(width: 2),
                                                Icon(Icons.arrow_drop_down,
                                                    size: 16,
                                                    color: textSecondary),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (selectedCustomer != null &&
                                          !selectedCustomer!.name
                                              .toLowerCase()
                                              .contains('walk-in'))
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(right: 6),
                                          child: Tooltip(
                                            message: PosLocalization.tr(
                                                'Reset to Walk-in Customer',
                                                settings: settings),
                                            child: InkWell(
                                              onTap: onResetToWalkInCustomer,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(2),
                                                decoration: BoxDecoration(
                                                  color: isDark
                                                      ? const Color(0xFF450A0A)
                                                      : const Color(0xFFFEE2E2),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(Icons.close,
                                                    size: 13,
                                                    color: Color(0xFFDC2626)),
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (selectedCustomer == null ||
                                          selectedCustomer!.name
                                              .toLowerCase()
                                              .contains('walk-in') ||
                                          selectedCustomer!.name
                                              .toLowerCase()
                                              .contains('walk in'))
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(right: 6),
                                          child: Tooltip(
                                            message: customWalkInNameCtrl.text
                                                    .trim()
                                                    .isEmpty
                                                ? 'Add Customer Name to Bill'
                                                : 'Change Customer Name on Bill (${customWalkInNameCtrl.text.trim()})',
                                            child: InkWell(
                                              onTap:
                                                  onShowPromptWalkInNameDialog,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: customWalkInNameCtrl
                                                          .text
                                                          .trim()
                                                          .isNotEmpty
                                                      ? const Color(0xFF10B981)
                                                          .withValues(
                                                              alpha: 0.15)
                                                      : (isDark
                                                          ? const Color(
                                                              0xFF334155)
                                                          : const Color(
                                                              0xFFE2E8F0)),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: customWalkInNameCtrl
                                                            .text
                                                            .trim()
                                                            .isNotEmpty
                                                        ? const Color(
                                                            0xFF10B981)
                                                        : borderColor,
                                                  ),
                                                ),
                                                child: Icon(
                                                  customWalkInNameCtrl.text
                                                          .trim()
                                                          .isNotEmpty
                                                      ? Icons.badge
                                                      : Icons.badge_outlined,
                                                  size: 15,
                                                  color: customWalkInNameCtrl
                                                          .text
                                                          .trim()
                                                          .isNotEmpty
                                                      ? const Color(0xFF10B981)
                                                      : textSecondary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),

                          // [ + ] Quick Add Customer blue button
                          Tooltip(
                            message:
                                '${PosLocalization.tr('Add New Customer', settings: settings)} [F6]',
                            child: InkWell(
                              onTap: onOpenQuickCustomerModal,
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4F46E5),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(Icons.person_add_rounded,
                                    color: Colors.white, size: 17),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),

                          // Customer Balance Due & Khata Payment (Khata customers only — hidden for Walk-in)
                          if (selectedCustomer != null &&
                              !selectedCustomer!.isWalkIn) ...[
                            if (selectedCustomer!.balance != 0)
                              Tooltip(
                                message: PosLocalization.tr(
                                  'Click to Receive Due Payment',
                                  settings: settings,
                                ),
                                child: InkWell(
                                  onTap: onReceiveCustomerDuePayment,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 38,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: selectedCustomer!.balance > 0
                                          ? (isDark
                                              ? const Color(0xFF451A03)
                                              : const Color(0xFFFEF3C7))
                                          : (isDark
                                              ? const Color(0xFF052E16)
                                              : const Color(0xFFDCFCE7)),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: selectedCustomer!.balance > 0
                                            ? (isDark
                                                ? const Color(0xFF78350F)
                                                : const Color(0xFFFDE68A))
                                            : (isDark
                                                ? const Color(0xFF065F46)
                                                : const Color(0xFFA7F3D0)),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      'Due: ${settings.currencySymbol} ${CurrencyFormatter.count((selectedCustomer!.balance).round())}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: selectedCustomer!.balance > 0
                                            ? (isDark
                                                ? const Color(0xFFFCD34D)
                                                : const Color(0xFFD97706))
                                            : (isDark
                                                ? const Color(0xFF6EE7B7)
                                                : const Color(0xFF16A34A)),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              Tooltip(
                                message: PosLocalization.tr(
                                  'Record Khata Payment',
                                  settings: settings,
                                ),
                                child: InkWell(
                                  onTap: onReceiveCustomerDuePayment,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF312E81)
                                          : const Color(0xFFEEF2FF),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                          color: isDark
                                              ? const Color(0xFF4338CA)
                                              : const Color(0xFFC7D2FE)),
                                    ),
                                    child: Icon(Icons.payments_outlined,
                                        color: isDark
                                            ? const Color(0xFFA5B4FC)
                                            : const Color(0xFF4F46E5),
                                        size: 18),
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (representativeNameCtrl != null) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 32,
                    child: TextField(
                      controller: representativeNameCtrl,
                      inputFormatters: InputValidators.titleCaseFormatters,
                      style: TextStyle(fontSize: 12, color: textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: inputBg,
                        prefixIcon: const Icon(
                          Icons.assignment_ind_outlined,
                          size: 16,
                          color: Color(0xFF0D9488),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 30,
                        ),
                        hintText: PosLocalization.tr(
                          'Party Salesman / Handover To (optional — for audit)',
                          settings: settings,
                        ),
                        hintStyle: TextStyle(
                          fontSize: 11.5,
                          color: textSecondary,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: BorderSide(color: inputBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: BorderSide(color: inputBorder),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Universal POS Bar: Wholesale/Retail Mode Toggle + Open Item + Speed Hints
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
              border: Border(
                top: BorderSide(color: borderColor, width: 0.8),
                bottom: BorderSide(color: borderColor, width: 0.8),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Retail / Wholesale Pill Toggle
                  InkWell(
                    onTap: onToggleWholesaleMode,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isWholesaleMode
                            ? const Color(0xFF0891B2)
                            : (isDark ? const Color(0xFF334155) : Colors.white),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isWholesaleMode
                              ? const Color(0xFF0891B2)
                              : (isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFFCBD5E1)),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isWholesaleMode
                                ? Icons.inventory_2_rounded
                                : Icons.storefront_rounded,
                            size: 14,
                            color: isWholesaleMode
                                ? Colors.white
                                : (isDark
                                    ? const Color(0xFFA5B4FC)
                                    : const Color(0xFF4F46E5)),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isWholesaleMode
                                ? PosLocalization.tr('Wholesale Tier (Active)',
                                    settings: settings)
                                : PosLocalization.tr('Retail Mode',
                                    settings: settings),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color:
                                  isWholesaleMode ? Colors.white : textPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _posShortcutBadge('F12',
                              onSolid: isWholesaleMode, isDark: isDark),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // "+ Custom / Open Item" Pill
                  InkWell(
                    onTap: onOpenCustomProductDialog,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF312E81)
                            : const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF4338CA)
                                : const Color(0xFFC7D2FE)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.add_circle_outline_rounded,
                              size: 14, color: Color(0xFF4F46E5)),
                          const SizedBox(width: 5),
                          Text(
                            PosLocalization.tr('Custom Item',
                                settings: settings),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? const Color(0xFFA5B4FC)
                                  : const Color(0xFF4F46E5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 10),

                  // Undo / Redo Cart History Buttons
                  Tooltip(
                    message: PosLocalization.tr('Undo Cart Change (Ctrl+Z)',
                        settings: settings),
                    child: InkWell(
                      onTap: cartState.canUndo
                          ? () => ref.read(cartProvider.notifier).undo()
                          : null,
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF1E293B) : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: cartState.canUndo
                                ? const Color(0xFF6366F1)
                                : borderColor,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.undo_rounded,
                              size: 14,
                              color: cartState.canUndo
                                  ? const Color(0xFF4F46E5)
                                  : textSecondary.withValues(alpha: 0.45),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              PosLocalization.tr('Undo', settings: settings),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cartState.canUndo
                                    ? textPrimary
                                    : textSecondary.withValues(alpha: 0.45),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: PosLocalization.tr('Redo Cart Change (Ctrl+Y)',
                        settings: settings),
                    child: InkWell(
                      onTap: cartState.canRedo
                          ? () => ref.read(cartProvider.notifier).redo()
                          : null,
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color:
                              isDark ? const Color(0xFF1E293B) : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: cartState.canRedo
                                ? const Color(0xFF6366F1)
                                : borderColor,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.redo_rounded,
                              size: 14,
                              color: cartState.canRedo
                                  ? const Color(0xFF4F46E5)
                                  : textSecondary.withValues(alpha: 0.45),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              PosLocalization.tr('Redo', settings: settings),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cartState.canRedo
                                    ? textPrimary
                                    : textSecondary.withValues(alpha: 0.45),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 12),

                  // Quick keyboard billing hint
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFE2E8F0).withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      PosLocalization.tr(
                          '↑↓ Select • →/+ Inc • ←/- Dec • Del • Ctrl+N Quick Add',
                          settings: settings),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Cart Table Header
          Container(
            color: subtleBg,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              children: [
                SizedBox(
                    width: 20,
                    child: Text('#',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: textSecondary))),
                Expanded(
                    flex: 5,
                    child: Text(
                        PosLocalization.tr('PRODUCT', settings: settings),
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? const Color(0xFFA5B4FC)
                                : const Color(0xFF4F46E5)))),
                Expanded(
                    flex: 3,
                    child: Text(
                        PosLocalization.tr('QUANTITY', settings: settings),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: textSecondary))),
                Expanded(
                    flex: 3,
                    child: Text(
                        PosLocalization.tr(
                            settings.isTaxEnabled
                                ? 'PRICE INC. TAX'
                                : 'UNIT PRICE',
                            settings: settings),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: textSecondary))),
                Expanded(
                    flex: 2,
                    child: Text(
                        PosLocalization.tr('SUBTOTAL', settings: settings),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: textSecondary))),
                const SizedBox(width: 68),
              ],
            ),
          ),

          // Spreadsheet Top-Most Empty Quick-Entry Row (Scan / Search / Quick Add Product)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF172554).withValues(alpha: 0.35)
                  : const Color(0xFFF8FAFF),
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 22,
                  child: Icon(
                    Icons.add_box_rounded,
                    size: 16,
                    color: Color(0xFF4F46E5),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(child: barcodeSearchRow),
              ],
            ),
          ),

          // Cart Rows List
          Expanded(
            child: cartItems.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.shopping_cart_outlined,
                            size: 54,
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                        const SizedBox(height: 10),
                        Text(
                            PosLocalization.tr('No products in cart',
                                settings: settings),
                            style: TextStyle(
                                color: textSecondary,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                            PosLocalization.tr(
                                'Scan barcode or select products on the right',
                                settings: settings),
                            style:
                                TextStyle(color: textSecondary, fontSize: 12)),
                      ],
                    ),
                  )
                : ListView.separated(
                    controller: cartScrollController,
                    itemCount: cartItems.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: borderColor),
                    itemBuilder: (context, index) {
                      final item = cartItems[index];
                      final isSelected = selectedCartIndex == index;
                      return InkWell(
                        onTap: () => onSelectCartItem?.call(index),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isSelected
                                ? (isDark
                                    ? const Color(0xFF1E1B4B)
                                        .withValues(alpha: 0.55)
                                    : const Color(0xFFEEF2FF))
                                : Colors.transparent,
                            border: Border(
                              left: BorderSide(
                                color: isSelected
                                    ? const Color(0xFF4F46E5)
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 6),
                          child: Row(
                            children: [
                              // Index #
                              SizedBox(
                                  width: 20,
                                  child: Text('${index + 1}',
                                      style: TextStyle(
                                          fontSize: 12, color: textSecondary))),

                              // Thumbnail image
                              ProductThumbnail(
                                imagePath: item.product.resolvedImagePath,
                                imageColor: item.product.imageColor,
                                size: 36,
                                borderRadius: 6,
                              ),
                              const SizedBox(width: 10),

                              // Product Name (Dark) + SKU & Stock + Batch & Expiry
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (item.isReturnItem)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(right: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDC2626),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              PosLocalization.tr('RETURN',
                                                  settings: settings),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            item.displayName,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                                color: item.isReturnItem
                                                    ? const Color(0xFFEF4444)
                                                    : textPrimary),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 2,
                                      children: [
                                        Text(
                                          '${item.product.sku} • ${item.product.stockQuantity.toInt()} left',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: textSecondary),
                                        ),
                                        if (item.batchNumber != null &&
                                            item.batchNumber!.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF312E81)
                                                  : const Color(0xFFEEF2FF),
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              border: Border.all(
                                                  color: isDark
                                                      ? const Color(0xFF4338CA)
                                                      : const Color(
                                                          0xFFC7D2FE)),
                                            ),
                                            child: Text(
                                              'Batch: ${item.batchNumber}',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark
                                                      ? const Color(0xFFA5B4FC)
                                                      : const Color(
                                                          0xFF4F46E5)),
                                            ),
                                          ),
                                        if (item.expiryDate != null &&
                                            item.expiryDate!.isNotEmpty)
                                          Builder(
                                            builder: (_) {
                                              final expDays =
                                                  getDaysUntilExpiry(
                                                      item.expiryDate);
                                              final isExp = expDays != null &&
                                                  expDays < 0;
                                              final isNear = expDays != null &&
                                                  expDays >= 0 &&
                                                  expDays <= 60;
                                              final bg = isExp
                                                  ? (isDark
                                                      ? const Color(0xFF450A0A)
                                                      : const Color(0xFFFEE2E2))
                                                  : (isNear
                                                      ? (isDark
                                                          ? const Color(
                                                              0xFF451A03)
                                                          : const Color(
                                                              0xFFFEF3C7))
                                                      : (isDark
                                                          ? const Color(
                                                              0xFF1E293B)
                                                          : const Color(
                                                              0xFFF1F5F9)));
                                              final border = isExp
                                                  ? (isDark
                                                      ? const Color(0xFF7F1D1D)
                                                      : const Color(0xFFFECACA))
                                                  : (isNear
                                                      ? (isDark
                                                          ? const Color(
                                                              0xFF78350F)
                                                          : const Color(
                                                              0xFFFDE68A))
                                                      : (isDark
                                                          ? const Color(
                                                              0xFF334155)
                                                          : const Color(
                                                              0xFFCBD5E1)));
                                              final textCol = isExp
                                                  ? (isDark
                                                      ? const Color(0xFFF87171)
                                                      : const Color(0xFFDC2626))
                                                  : (isNear
                                                      ? (isDark
                                                          ? const Color(
                                                              0xFFFCD34D)
                                                          : const Color(
                                                              0xFFD97706))
                                                      : textSecondary);
                                              final label = isExp
                                                  ? 'EXPIRED: ${item.expiryDate}'
                                                  : (isNear
                                                      ? 'Nearing Expiry: ${item.expiryDate} (${expDays}d left)'
                                                      : 'Exp: ${item.expiryDate}');
                                              return Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: bg,
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                  border:
                                                      Border.all(color: border),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    if (isExp || isNear) ...[
                                                      Icon(
                                                        isExp
                                                            ? Icons
                                                                .cancel_outlined
                                                            : Icons
                                                                .warning_amber_rounded,
                                                        size: 11,
                                                        color: textCol,
                                                      ),
                                                      const SizedBox(width: 3),
                                                    ],
                                                    Text(
                                                      label,
                                                      style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: textCol),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ),
                                        if (settings.enableBonusSystem &&
                                            item.bonusQuantity > 0)
                                          InkWell(
                                            onTap: () =>
                                                onShowItemDiscountDialog(
                                                    item, index),
                                            borderRadius:
                                                BorderRadius.circular(3),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 1),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? const Color(0xFF052E16)
                                                    : const Color(0xFFECFDF5),
                                                borderRadius:
                                                    BorderRadius.circular(3),
                                                border: Border.all(
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF065F46)
                                                        : const Color(
                                                            0xFFA7F3D0)),
                                              ),
                                              child: Text(
                                                '+Bonus: ${item.bonusQuantity.truncateToDouble() == item.bonusQuantity ? item.bonusQuantity.toInt() : item.bonusQuantity.toStringAsFixed(1)}',
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF6EE7B7)
                                                        : const Color(
                                                            0xFF059669)),
                                              ),
                                            ),
                                          )
                                        else if (settings.enableBonusSystem &&
                                            !item.isReturnItem)
                                          InkWell(
                                            onTap: () =>
                                                onShowItemDiscountDialog(
                                                    item, index),
                                            borderRadius:
                                                BorderRadius.circular(3),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 1),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? const Color(0xFF1E293B)
                                                    : const Color(0xFFF8FAFC),
                                                borderRadius:
                                                    BorderRadius.circular(3),
                                                border: Border.all(
                                                    color: borderColor),
                                              ),
                                              child: Text(
                                                '+ Bonus',
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                    color: textSecondary),
                                              ),
                                            ),
                                          ),
                                        if (item.calculatedDiscount > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF450A0A)
                                                  : const Color(0xFFFEE2E2),
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              border: Border.all(
                                                  color: isDark
                                                      ? const Color(0xFF7F1D1D)
                                                      : const Color(
                                                          0xFFFECACA)),
                                            ),
                                            child: Text(
                                              item.packDiscount > 0
                                                  ? 'Disc: ${item.packDiscount.toStringAsFixed(0)}% (-${CurrencyFormatter.exact((item.calculatedDiscount).toDouble(), currency: currency)})'
                                                  : 'Disc: -${CurrencyFormatter.exact((item.calculatedDiscount).toDouble(), currency: currency)}',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark
                                                      ? const Color(0xFFF87171)
                                                      : const Color(
                                                          0xFFDC2626)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                              // Quantity Stepper: compact capsule [-] 1 [+] + unit
                              Expanded(
                                flex: 3,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1E293B)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isSelected
                                              ? const Color(0xFF4F46E5)
                                                  .withValues(alpha: 0.7)
                                              : borderColor,
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(5),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            // [-] button
                                            InkWell(
                                              onTap: () {
                                                onSelectCartItem?.call(index);
                                                if (onDecrementCartItem !=
                                                    null) {
                                                  onDecrementCartItem!(index);
                                                } else {
                                                  ref
                                                      .read(
                                                          cartProvider.notifier)
                                                      .decrementQuantity(index);
                                                }
                                              },
                                              child: Container(
                                                width: 24,
                                                height: 26,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: isDark
                                                      ? const Color(0xFF450A0A)
                                                          .withValues(
                                                              alpha: 0.85)
                                                      : const Color(0xFFFEE2E2),
                                                  borderRadius:
                                                      const BorderRadiusDirectional
                                                          .horizontal(
                                                    start: Radius.circular(5),
                                                  ),
                                                ),
                                                child: const Icon(
                                                  Icons.remove_rounded,
                                                  size: 14,
                                                  color: Color(0xFFEF4444),
                                                ),
                                              ),
                                            ),
                                            // Clickable Qty Display
                                            InkWell(
                                              key: Key('cart_qty_btn_$index'),
                                              onTap: () {
                                                onSelectCartItem?.call(index);
                                                onOpenQuantityDialog(
                                                    item, index);
                                              },
                                              child: ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                  minWidth: 32,
                                                ),
                                                child: Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(horizontal: 6),
                                                  child: Text(
                                                    item.quantity ==
                                                            item.quantity
                                                                .toInt()
                                                        ? item.quantity
                                                            .toInt()
                                                            .toString()
                                                        : item.quantity.toStringAsFixed(
                                                            settings.quantityPrecision >
                                                                    0
                                                                ? settings
                                                                    .quantityPrecision
                                                                : 2),
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 12.5,
                                                      color: textPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            // [+] button
                                            InkWell(
                                              onTap: () {
                                                onSelectCartItem?.call(index);
                                                onTryIncrementCartItem(index);
                                              },
                                              child: Container(
                                                width: 24,
                                                height: 26,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: isDark
                                                      ? const Color(0xFF052E16)
                                                          .withValues(
                                                              alpha: 0.9)
                                                      : const Color(0xFFDCFCE7),
                                                  borderRadius:
                                                      const BorderRadiusDirectional
                                                          .horizontal(
                                                    end: Radius.circular(5),
                                                  ),
                                                ),
                                                child: const Icon(
                                                  Icons.add_rounded,
                                                  size: 14,
                                                  color: Color(0xFF16A34A),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    unitDropdownBuilder(item, index, isDark),
                                  ],
                                ),
                              ),

                              // Price Inc. Tax input field (Click to edit price / item discount)
                              Expanded(
                                flex: 3,
                                child: Center(
                                  child: Tooltip(
                                    message: PosLocalization.tr(
                                        'Click to edit item price or discount',
                                        settings: settings),
                                    child: InkWell(
                                      onTap: () =>
                                          onShowItemDiscountDialog(item, index),
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 86,
                                          minHeight: 32,
                                        ),
                                        height: 32,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        decoration: BoxDecoration(
                                          color: inputBg,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          border: Border.all(
                                              color: item.calculatedDiscount > 0
                                                  ? const Color(0xFFEF4444)
                                                  : inputBorder),
                                        ),
                                        alignment: Alignment.center,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Text(
                                                    item.unitPrice
                                                        .toStringAsFixed(2),
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 12,
                                                      color:
                                                          item.calculatedDiscount >
                                                                  0
                                                              ? const Color(
                                                                  0xFFEF4444)
                                                              : textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 3),
                                                  Icon(Icons.edit,
                                                      size: 10,
                                                      color: textSecondary),
                                                ],
                                              ),
                                              if (item.calculatedDiscount > 0)
                                                Text(
                                                  item.discountType ==
                                                              'percentage' &&
                                                          item.discountValue > 0
                                                      ? '-${item.discountValue.toStringAsFixed(item.discountValue == item.discountValue.roundToDouble() ? 0 : 1)}%'
                                                      : '-$currency ${CurrencyFormatter.count((item.calculatedDiscount).round())}',
                                                  style: const TextStyle(
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFFEF4444)),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Subtotal
                              Expanded(
                                flex: 2,
                                child: Text(
                                  CurrencyFormatter.exact(
                                      (item.subtotal).toDouble(),
                                      currency: currency),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: item.isReturnItem
                                          ? const Color(0xFFEF4444)
                                          : textPrimary),
                                ),
                              ),

                              // Return / Exchange Item Toggle Button
                              IconButton(
                                icon: Icon(
                                  item.isReturnItem
                                      ? Icons.assignment_return
                                      : Icons.assignment_return_outlined,
                                  size: 18,
                                  color: item.isReturnItem
                                      ? const Color(0xFFDC2626)
                                      : textSecondary,
                                ),
                                tooltip: item.isReturnItem
                                    ? 'Switch to Sale item'
                                    : 'Mark as Customer Return / Exchange item',
                                onPressed: () => ref
                                    .read(cartProvider.notifier)
                                    .toggleItemAsReturn(index),
                              ),

                              // Trash Red button
                              IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    size: 18, color: Color(0xFFEF4444)),
                                onPressed: () {
                                  if (onRemoveCartItem != null) {
                                    onRemoveCartItem!(index);
                                  } else {
                                    ref
                                        .read(cartProvider.notifier)
                                        .removeAt(index);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          summaryBar,
        ],
      ),
    );
  }
}
