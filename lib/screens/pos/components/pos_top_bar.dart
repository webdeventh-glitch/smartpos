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
          height: isFullscreen ? 38 : 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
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
                    Icon(Icons.store_mall_directory_outlined,
                        size: 14, color: textSecondary),
                    const SizedBox(width: 4),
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
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                        labelBuilder: (id) => locations
                            .firstWhere((l) => l.id == id,
                                orElse: () => locations.first)
                            .name,
                        onChanged: onLocationChanged,
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 145),
                        child: Text(
                          locations.isNotEmpty
                              ? locations.first.name
                              : settings.businessName,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: textSecondary),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 10),

                // Compact Date & Time Pill
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5B6DF0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.schedule_outlined,
                          color: Colors.white, size: 12),
                      const SizedBox(width: 4),
                      Text(nowTime,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],

              // Industry Presets Quick Action Bar
              if (settings.isRestaurantEnabled) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    side: const BorderSide(color: Color(0xFFEA580C)),
                    foregroundColor: const Color(0xFFEA580C),
                  ),
                  icon: const Icon(Icons.restaurant_menu_rounded, size: 13),
                  label: Text('$diningMode: $selectedTable',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onOpenDiningTablePicker,
                ),
                const SizedBox(width: 4),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 13),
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
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  icon: const Icon(Icons.medical_services_rounded, size: 13),
                  label: Text(
                      PosLocalization.tr('Narcotic Register',
                          settings: settings),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onShowNarcoticRegister,
                ),
              ],

              if (settings.isMobileElectronicsEnabled) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    side: const BorderSide(color: Color(0xFF4F46E5)),
                    foregroundColor: const Color(0xFF4F46E5),
                  ),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 13),
                  label: Text(PosLocalization.tr('IMEI', settings: settings),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  onPressed: onOpenImeiModal,
                ),
              ],

              const SizedBox(width: 8),

              // Clean De-congested Header Action Bar
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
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
                          tooltip: PosLocalization.tr('Back to Dashboard',
                              settings: settings),
                          isDark: isDark,
                        ),

                        // Suspended / Parked Bills with Counter Badge
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Tooltip(
                            message: PosLocalization.trParams(
                              'Suspended Bills ({count} held) [F4]',
                              {'count': '$parkedCount'},
                              settings: settings,
                            ),
                            child: InkWell(
                              onTap: onOpenParkedSales,
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                height: 30,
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
                                      Icons.pause_circle_outline_rounded,
                                      size: 15,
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
                                          borderRadius:
                                              BorderRadius.circular(10),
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

                        _topIconBtn(
                          icon: Icons.price_check_rounded,
                          onTap: onOpenPriceCheck,
                          color: const Color(0xFF0284C7),
                          tooltip:
                              '${PosLocalization.tr('Quick Price & Stock Check', settings: settings)} [Ctrl+L]',
                          isDark: isDark,
                        ),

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
                          tooltip: PosLocalization.tr('Sales Return / Refund',
                              settings: settings),
                          isDark: isDark,
                        ),

                        _topIconBtn(
                          icon: Icons.account_balance_wallet_outlined,
                          onTap: () => showDialog(
                            context: context,
                            builder: (_) =>
                                RegisterDetailsDialog(settings: settings),
                          ),
                          color: const Color(0xFF10B981),
                          tooltip: PosLocalization.tr(
                              'Cash Register Details [F10]',
                              settings: settings),
                          isDark: isDark,
                        ),

                        if (showProductPanel)
                          _topIconBtn(
                            icon: isGridView
                                ? Icons.view_list_rounded
                                : Icons.grid_view_rounded,
                            onTap: onToggleProductLayout,
                            tooltip: isGridView
                                ? PosLocalization.tr('Switch to List View [F5]',
                                    settings: settings)
                                : PosLocalization.tr('Switch to Grid View [F5]',
                                    settings: settings),
                            color: const Color(0xFF4F46E5),
                            isDark: isDark,
                          ),

                        // Show / Hide Product Catalog Panel (keeps exact tooltip for tests)
                        _topIconBtn(
                          icon: showProductPanel
                              ? Icons.view_sidebar_rounded
                              : Icons.view_sidebar_outlined,
                          onTap: onToggleProductPanelVisibility,
                          tooltip: showProductPanel
                              ? PosLocalization.tr(
                                  'Hide Product Panel (Full-Width Cart + Barcode)',
                                  settings: settings)
                              : PosLocalization.tr(
                                  'Show Product Grid / List Panel',
                                  settings: settings),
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
                                    ? PosLocalization.trParams(
                                        'LAN Live Sync Connected ({host}:{port})',
                                        {
                                          'host': settings.serverHost,
                                          'port': '${settings.serverPort}',
                                        },
                                        settings: settings,
                                      )
                                    : PosLocalization.trParams(
                                        'LAN Offline / Reconnecting to {host}',
                                        {'host': settings.serverHost},
                                        settings: settings,
                                      ))
                                : PosLocalization.trParams(
                                    'LAN Multi-Counter Hub Active ({count} counters live)',
                                    {
                                      'count':
                                          '${LocalApiService.instance.connectedClientCount}',
                                    },
                                    settings: settings,
                                  ),
                            child: Container(
                              height: 28,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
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
                                    size: 12,
                                    color: (settings.isLanSecondaryTerminal
                                            ? lanWsConnected
                                            : true)
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFD97706),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    settings.isLanSecondaryTerminal
                                        ? (lanWsConnected ? 'LAN' : 'SYNC')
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

                        const SizedBox(width: 4),

                        // Compact "More Tools" menu replaces overflowed duplicate buttons
                        PopupMenuButton<String>(
                          tooltip: PosLocalization.tr(
                              'More POS Tools & Shortcuts',
                              settings: settings),
                          color:
                              isDark ? const Color(0xFF1E293B) : Colors.white,
                          offset: const Offset(0, 36),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: borderColor),
                          ),
                          onSelected: (value) {
                            switch (value) {
                              case 'reset':
                                onClearCart();
                                break;
                              case 'recent':
                                onOpenRecentTransactions();
                                break;
                              case 'expense':
                                showDialog(
                                  context: context,
                                  builder: (_) =>
                                      AddExpenseDialog(settings: settings),
                                );
                                break;
                              case 'calc':
                                showDialog(
                                  context: context,
                                  builder: (_) => const CalculatorDialog(),
                                );
                                break;
                              case 'display':
                                onOpenCustomerFacingDisplay();
                                break;
                              case 'drawer':
                                onOpenCashDrawer();
                                break;
                              case 'fullscreen':
                                onToggleFullscreen();
                                break;
                              case 'shortcuts':
                                onShowShortcuts();
                                break;
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'recent',
                              child: Row(
                                children: [
                                  const Icon(Icons.history_rounded,
                                      size: 16, color: Color(0xFF4F46E5)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Text(PosLocalization.tr(
                                          'Recent Sales',
                                          settings: settings))),
                                  _posShortcutBadge('F9', isDark: isDark),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'expense',
                              child: Row(
                                children: [
                                  const Icon(Icons.add_card_rounded,
                                      size: 16, color: Color(0xFFEF4444)),
                                  const SizedBox(width: 10),
                                  Text(PosLocalization.tr('Add Expense',
                                      settings: settings)),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'calc',
                              child: Row(
                                children: [
                                  const Icon(Icons.calculate_outlined,
                                      size: 16, color: Color(0xFF4F46E5)),
                                  const SizedBox(width: 10),
                                  Text(PosLocalization.tr('Calculator',
                                      settings: settings)),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'display',
                              child: Row(
                                children: [
                                  const Icon(Icons.desktop_windows_outlined,
                                      size: 16, color: Color(0xFF0D9488)),
                                  const SizedBox(width: 10),
                                  Text(PosLocalization.tr(
                                      'Customer Facing Display',
                                      settings: settings)),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'drawer',
                              child: Row(
                                children: [
                                  const Icon(Icons.point_of_sale_rounded,
                                      size: 16, color: Color(0xFF10B981)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Text(PosLocalization.tr(
                                          'Open Cash Drawer',
                                          settings: settings))),
                                  _posShortcutBadge('Ctrl+D', isDark: isDark),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'fullscreen',
                              child: Row(
                                children: [
                                  Icon(
                                      isFullscreen
                                          ? Icons.fullscreen_exit
                                          : Icons.fullscreen,
                                      size: 16,
                                      color: textSecondary),
                                  const SizedBox(width: 10),
                                  Text(isFullscreen
                                      ? PosLocalization.tr('Exit Fullscreen',
                                          settings: settings)
                                      : PosLocalization.tr('Fullscreen Mode',
                                          settings: settings)),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'reset',
                              child: Row(
                                children: [
                                  const Icon(Icons.restart_alt_rounded,
                                      size: 16, color: Color(0xFFEF4444)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Text(PosLocalization.tr(
                                          'Reset / Clear Cart',
                                          settings: settings))),
                                  _posShortcutBadge('F8', isDark: isDark),
                                ],
                              ),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'shortcuts',
                              child: Row(
                                children: [
                                  const Icon(Icons.keyboard_outlined,
                                      size: 16, color: Color(0xFF4F46E5)),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Text(PosLocalization.tr(
                                          'Shortcuts',
                                          settings: settings))),
                                  _posShortcutBadge('F1', isDark: isDark),
                                ],
                              ),
                            ),
                          ],
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 9),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: borderColor),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.apps_rounded,
                                    size: 15, color: textPrimary),
                                const SizedBox(width: 5),
                                Text(
                                  PosLocalization.tr('Tools',
                                      settings: settings),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(Icons.arrow_drop_down,
                                    size: 16, color: textSecondary),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: PosLocalization.tr(
                              'Keyboard Shortcuts Guide [F1]',
                              settings: settings),
                          child: InkWell(
                            onTap: onShowShortcuts,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              height: 30,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.keyboard_outlined,
                                      size: 14, color: Colors.white),
                                  const SizedBox(width: 4),
                                  _posShortcutBadge('F1',
                                      onSolid: true, isDark: isDark),
                                ],
                              ),
                            ),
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
