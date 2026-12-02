import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/local_api_service.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/calculator_dialog.dart';
import '../../../widgets/smart_menu_dropdown.dart';
import '../../expenses/add_expense_dialog.dart';
import '../register_details_dialog.dart';
import '../../returns/sales_return_dialog.dart';
import 'pos_ui_widgets.dart';
import '../../../utils/currency_formatter.dart';

/// Top bar and compact tablet Catalog/Cart switcher for PosTerminalScreen.
class PosTopBar extends StatelessWidget {
  final BusinessSettings settings;
  final List<BusinessLocation> locations;
  final int selectedLocationId;
  final ValueChanged<int> onLocationChanged;
  final String nowTime;
  final bool isFullscreen;
  final VoidCallback onToggleFullscreen;
  final String diningMode;
  final String? selectedTable;
  final int parkedCount;
  final double grandTotal;
  final int cartItemCount;
  final int productCount;
  final bool showProductPanel;
  final bool isGridView;
  final bool lanWsConnected;
  final bool isTabletCompact;
  final int mobileTabIndex;
  final ValueChanged<int> onMobileTabChanged;
  final VoidCallback? onBackToDashboard;
  final VoidCallback onLoadInitialData;
  final VoidCallback onOpenDiningTablePicker;
  final VoidCallback onOpenKotDialog;
  final VoidCallback onShowNarcoticRegister;
  final VoidCallback onOpenImeiModal;
  final VoidCallback onOpenPriceCheck;
  final VoidCallback onOpenCustomerFacingDisplay;
  final VoidCallback onOpenCashDrawer;
  final VoidCallback onToggleProductLayout;
  final VoidCallback onToggleProductPanelVisibility;
  final VoidCallback onOpenParkedSales;
  final VoidCallback onClearCart;
  final VoidCallback onOpenRecentTransactions;
  final VoidCallback onShowShortcuts;
  final bool isDark;
  final Color cardBg;
  final Color borderColor;
  final Color textPrimary;
  final Color textSecondary;
  final String currency;

  const PosTopBar({
    super.key,
    required this.settings,
    required this.locations,
    required this.selectedLocationId,
    required this.onLocationChanged,
    required this.nowTime,
    required this.isFullscreen,
    required this.onToggleFullscreen,
    required this.diningMode,
    required this.selectedTable,
    required this.parkedCount,
    required this.grandTotal,
    required this.cartItemCount,
    required this.productCount,
    required this.showProductPanel,
    required this.isGridView,
    required this.lanWsConnected,
    required this.isTabletCompact,
    required this.mobileTabIndex,
    required this.onMobileTabChanged,
    required this.onBackToDashboard,
    required this.onLoadInitialData,
    required this.onOpenDiningTablePicker,
    required this.onOpenKotDialog,
    required this.onShowNarcoticRegister,
    required this.onOpenImeiModal,
    required this.onOpenPriceCheck,
    required this.onOpenCustomerFacingDisplay,
    required this.onOpenCashDrawer,
    required this.onToggleProductLayout,
    required this.onToggleProductPanelVisibility,
    required this.onOpenParkedSales,
    required this.onClearCart,
    required this.onOpenRecentTransactions,
    required this.onShowShortcuts,
    required this.isDark,
    required this.cardBg,
    required this.borderColor,
    required this.textPrimary,
    required this.textSecondary,
    required this.currency,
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

  Widget _topIconBtn({
    required IconData icon,
    required VoidCallback onTap,
    Color? color,
    required String tooltip,
    required bool isDark,
  }) =>
      PosTopIconBtn(
        icon: icon,
        onTap: onTap,
        color: color,
        tooltip: tooltip,
        isDark: isDark,
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: isFullscreen ? 42 : 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: cardBg,
            border: Border(bottom: BorderSide(color: borderColor)),
          ),
          child: Row(
            children: [
              if (!isFullscreen) ...[
                // Location / Active Branch Switcher
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                        '${PosLocalization.tr('Location', settings: settings)}: ',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: textPrimary)),
                    if (locations.length > 1)
                      SmartMenuDropdown<int>(
                        value: locations.any((l) => l.id == selectedLocationId)
                            ? selectedLocationId
                            : locations.first.id,
                        items: locations
                            .where((l) => l.id != null)
                            .map((l) => l.id!)
                            .toList(),
                        compact: true,
                        isExpanded: false,
                        menuMinWidth: 180,
                        textStyle: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: textSecondary,
                        ),
                        labelBuilder: (id) => locations
                            .firstWhere((l) => l.id == id,
                                orElse: () => locations.first)
                            .name,
                        onChanged: onLocationChanged,
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: Text(
                          locations.isNotEmpty
                              ? locations.first.name
                              : settings.businessName,
                          style:
                              TextStyle(fontSize: 12.5, color: textSecondary),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 14),

                // Date & Time Pill
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5B6DF0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(nowTime,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(width: 6),
                      const Icon(Icons.schedule_outlined,
                          color: Colors.white, size: 14),
                    ],
                  ),
                ),
              ],

              // Industry Presets Quick Action Bar
              if (settings.isRestaurantEnabled) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    side: const BorderSide(color: Color(0xFFEA580C)),
                    foregroundColor: const Color(0xFFEA580C),
                  ),
                  icon: const Icon(Icons.restaurant_menu_rounded, size: 14),
                  label: Text('$diningMode: $selectedTable',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onOpenDiningTablePicker,
                ),
                const SizedBox(width: 6),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 14),
                  label: const Text('KOT',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onOpenKotDialog,
                ),
              ],

              if (settings.isPharmacy) ...[
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  icon: const Icon(Icons.medical_services_rounded, size: 14),
                  label: const Text('Narcotic Register',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onShowNarcoticRegister,
                ),
              ],

              if (settings.isMobileElectronicsEnabled) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    side: const BorderSide(color: Color(0xFF4F46E5)),
                    foregroundColor: const Color(0xFF4F46E5),
                  ),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 14),
                  label: const Text('IMEI',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onOpenImeiModal,
                ),
              ],

              const SizedBox(width: 16),

              // Header Action icons:
              // Header Action icons:
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      // [ < ] Back
                      _topIconBtn(
                        icon: Icons.chevron_left,
                        onTap: () {
                          if (onBackToDashboard != null) {
                            onBackToDashboard!();
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                        color: const Color(0xFF4F46E5),
                        tooltip: 'Back to Dashboard',
                        isDark: isDark,
                      ),

                      // [ ↻ ] Reset / Clear Order
                      _topIconBtn(
                        icon: Icons.restart_alt_rounded,
                        onTap: onClearCart,
                        tooltip: 'Reset Order',
                        isDark: isDark,
                      ),

                      // [ || ] Pause / Suspend bills drawer with badge
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Tooltip(
                          message: 'Suspended Bills ($parkedCount held)',
                          child: InkWell(
                            onTap: onOpenParkedSales,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              height: 32,
                              padding: EdgeInsets.symmetric(
                                  horizontal: parkedCount > 0 ? 8 : 6),
                              decoration: BoxDecoration(
                                color: parkedCount > 0
                                    ? (isDark
                                        ? const Color(0xFF451A03)
                                        : const Color(0xFFFEF3C7))
                                    : (isDark
                                        ? const Color(0xFF1E293B)
                                        : Colors.white),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: parkedCount > 0
                                      ? const Color(0xFFD97706)
                                      : (isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0)),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.pause,
                                    size: 16,
                                    color: parkedCount > 0
                                        ? const Color(0xFFD97706)
                                        : (isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF475569)),
                                  ),
                                  if (parkedCount > 0) ...[
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFD97706),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '$parkedCount',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      // [ ] Register Details (Green icon)
                      _topIconBtn(
                        icon: Icons.work_outline,
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (_) =>
                                RegisterDetailsDialog(settings: settings),
                          );
                        },
                        color: const Color(0xFF10B981),
                        tooltip: 'Cash Register Details',
                        isDark: isDark,
                      ),

                      // [ ⌧ ] Close
                      _topIconBtn(
                        icon: Icons.highlight_off,
                        onTap: onClearCart,
                        color: const Color(0xFFEF4444),
                        tooltip: 'Cancel Order',
                        isDark: isDark,
                      ),

                      // [ ] Price Check [Ctrl+L]
                      _topIconBtn(
                        icon: Icons.price_check_rounded,
                        onTap: onOpenPriceCheck,
                        color: const Color(0xFF0284C7),
                        tooltip:
                            '${PosLocalization.tr('Quick Price & Stock Check', settings: settings)} [Ctrl+L]',
                        isDark: isDark,
                      ),

                      // [ ] Calculator
                      _topIconBtn(
                        icon: Icons.calculate_outlined,
                        onTap: () => showDialog(
                            context: context,
                            builder: (_) => const CalculatorDialog()),
                        color: const Color(0xFF4F46E5),
                        tooltip: 'Calculator',
                        isDark: isDark,
                      ),

                      // [ ] Sales Return / Refund
                      _topIconBtn(
                        icon: Icons.assignment_return_outlined,
                        onTap: () => showDialog(
                          context: context,
                          builder: (_) => SalesReturnDialog(
                            settings: settings,
                            locationId: selectedLocationId,
                            onReturnSuccess: onLoadInitialData,
                          ),
                        ),
                        color: const Color(0xFFEF4444),
                        tooltip: 'Sales Return / Refund',
                        isDark: isDark,
                      ),

                      // [ ] Fullscreen
                      _topIconBtn(
                        icon: isFullscreen
                            ? Icons.fullscreen_exit
                            : Icons.fullscreen,
                        onTap: () => onToggleFullscreen(),
                        tooltip: isFullscreen
                            ? 'Exit Compact Fullscreen'
                            : 'Fullscreen Toggle',
                        color: isFullscreen ? const Color(0xFF4F46E5) : null,
                        isDark: isDark,
                      ),

                      // [ ️ ] Screen
                      _topIconBtn(
                        icon: Icons.desktop_windows_outlined,
                        onTap: onOpenCustomerFacingDisplay,
                        color: const Color(0xFF0D9488),
                        tooltip: 'Customer Facing Display',
                        isDark: isDark,
                      ),
                      _topIconBtn(
                        icon: Icons.point_of_sale_rounded,
                        onTap: onOpenCashDrawer,
                        color: const Color(0xFF10B981),
                        tooltip:
                            '${PosLocalization.tr('Open Cash Drawer', settings: settings)} [Ctrl+D]',
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),

                      // [ ⊞ / ] Toggle Grid / List Layout
                      if (showProductPanel) ...[
                        _topIconBtn(
                          icon: isGridView
                              ? Icons.view_list_rounded
                              : Icons.grid_view_rounded,
                          onTap: onToggleProductLayout,
                          tooltip: isGridView
                              ? 'Switch to List View [F5]'
                              : 'Switch to Grid View [F5]',
                          color: const Color(0xFF4F46E5),
                          isDark: isDark,
                        ),
                        const SizedBox(width: 4),
                      ],

                      // Show / Hide Product Catalog Panel (Barcode Superstore Mode)
                      _topIconBtn(
                        icon: showProductPanel
                            ? Icons.view_sidebar_rounded
                            : Icons.view_sidebar_outlined,
                        onTap: onToggleProductPanelVisibility,
                        tooltip: showProductPanel
                            ? 'Hide Product Panel (Full-Width Cart + Barcode)'
                            : 'Show Product Grid / List Panel',
                        color: showProductPanel
                            ? const Color(0xFF0D9488)
                            : const Color(0xFF4F46E5),
                        isDark: isDark,
                      ),
                      if (settings.isLanSecondaryTerminal ||
                          LocalApiService.instance.isRunning) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message: settings.isLanSecondaryTerminal
                              ? (lanWsConnected
                                  ? 'LAN Live Sync Connected (${settings.serverHost}:${settings.serverPort})'
                                  : 'LAN Offline / Reconnecting to ${settings.serverHost}')
                              : 'LAN Multi-Counter Hub Active (${LocalApiService.instance.connectedClientCount} counters live)',
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: (settings.isLanSecondaryTerminal
                                      ? lanWsConnected
                                      : true)
                                  ? const Color(0xFF10B981)
                                      .withValues(alpha: 0.14)
                                  : const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: (settings.isLanSecondaryTerminal
                                        ? lanWsConnected
                                        : true)
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.hub_rounded,
                                  size: 13,
                                  color: (settings.isLanSecondaryTerminal
                                          ? lanWsConnected
                                          : true)
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFD97706),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  settings.isLanSecondaryTerminal
                                      ? (lanWsConnected
                                          ? 'LAN LIVE'
                                          : 'LAN SYNC')
                                      : 'HUB',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: (settings.isLanSecondaryTerminal
                                            ? lanWsConnected
                                            : true)
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFD97706),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),

                      // [ + Add Expense ]
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: borderColor),
                          foregroundColor: textPrimary,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                        icon: const Icon(Icons.add, size: 14),
                        label: Text(
                            PosLocalization.tr('Add Expense',
                                settings: settings),
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (_) => AddExpenseDialog(
                              settings: settings,
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 6),

                      // [ Recent Sales F9 ]
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: borderColor),
                          foregroundColor: textPrimary,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                        icon: const Icon(Icons.history_rounded,
                            size: 15, color: Color(0xFF4F46E5)),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                                PosLocalization.tr('Recent Sales',
                                    settings: settings),
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 6),
                            _posShortcutBadge('F9', isDark: isDark),
                          ],
                        ),
                        onPressed: onOpenRecentTransactions,
                      ),
                      const SizedBox(width: 6),

                      // [ Till Session F10 ]
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: borderColor),
                          foregroundColor: textPrimary,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                        icon: const Icon(Icons.account_balance_wallet_outlined,
                            size: 15, color: Color(0xFF10B981)),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(PosLocalization.tr('Till', settings: settings),
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 6),
                            _posShortcutBadge('F10', isDark: isDark),
                          ],
                        ),
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (_) =>
                                RegisterDetailsDialog(settings: settings),
                          );
                        },
                      ),
                      const SizedBox(width: 6),

                      // [ ⌨ Shortcuts F1 ]
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFF1E293B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6)),
                        ),
                        icon: const Icon(Icons.keyboard_outlined, size: 14),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                                PosLocalization.tr('Shortcuts',
                                    settings: settings),
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 6),
                            _posShortcutBadge('F1',
                                onSolid: true, isDark: isDark),
                          ],
                        ),
                        onPressed: onShowShortcuts,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (isTabletCompact)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    selected: mobileTabIndex == 1,
                    onSelected: (_) => onMobileTabChanged(1),
                    label: SizedBox(
                      width: double.infinity,
                      child: Text(
                        'Catalog ($productCount)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    selected: mobileTabIndex == 0,
                    onSelected: (_) => onMobileTabChanged(0),
                    label: SizedBox(
                      width: double.infinity,
                      child: Text(
                        'Cart ($cartItemCount) • $currency ${CurrencyFormatter.count((grandTotal).round())}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
