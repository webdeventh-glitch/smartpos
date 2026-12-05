import 'package:flutter/material.dart';
import '../models/models.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/backup_update_service.dart';
import '../services/localization_service.dart';
import '../services/urdu_font_service.dart';
import '../services/urdu_keyboard_service.dart';
import 'about_developer_dialog.dart';

class SmartSidebar extends StatefulWidget {
  final AppRoute selectedRoute;
  final ValueChanged<AppRoute> onSelect;
  final bool isCollapsed;
  final BusinessSettings? settings;

  const SmartSidebar({
    super.key,
    required this.selectedRoute,
    required this.onSelect,
    required this.isCollapsed,
    this.settings,
  });

  @override
  State<SmartSidebar> createState() => _SmartSidebarState();
}

class _SmartSidebarState extends State<SmartSidebar> {
  final TextEditingController _menuSearchCtrl = TextEditingController();
  String _filter = '';
  bool _renderCompact = false;

  // Expandable sections matching Smart POS structure
  bool _userMgmtExpanded = false;
  bool _contactsExpanded = false;
  bool _productsExpanded = false;
  bool _purchasesExpanded = false;
  bool _sellExpanded = false;
  bool _transfersExpanded = false;
  bool _adjustmentsExpanded = false;
  bool _expensesExpanded = false;
  bool _reportsExpanded = false;
  bool _settingsExpanded = false;
  AppRoute? _activeSubItemRoute;
  String? _activeSubItemTitle;

  @override
  void initState() {
    super.initState();
    _syncActiveSection(widget.selectedRoute);
  }

  @override
  void didUpdateWidget(SmartSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedRoute != widget.selectedRoute) {
      if (_activeSubItemRoute != widget.selectedRoute) {
        _activeSubItemRoute = null;
        _activeSubItemTitle = null;
      }
      _syncActiveSection(widget.selectedRoute);
    }
  }

  void _syncActiveSection(AppRoute route) {
    if (route == AppRoute.userManagement) {
      _userMgmtExpanded = true;
    } else if (route == AppRoute.customers || route == AppRoute.suppliers) {
      _contactsExpanded = true;
    } else if (const [
      AppRoute.productsList,
      AppRoute.categories,
      AppRoute.addProduct,
      AppRoute.printLabels,
      AppRoute.variationTemplates,
      AppRoute.units,
      AppRoute.brands,
      AppRoute.warranties,
      AppRoute.sellingPriceGroups,
      AppRoute.importProducts,
      AppRoute.discountRules
    ].contains(route)) {
      _productsExpanded = true;
    } else if (const [
      AppRoute.purchasesList,
      AppRoute.purchaseReturn,
      AppRoute.addPurchase,
      AppRoute.purchaseOrders
    ].contains(route)) {
      _purchasesExpanded = true;
    } else if (const [
      AppRoute.posTerminal,
      AppRoute.salesList,
      AppRoute.salesReturn,
      AppRoute.salesOrders,
      AppRoute.commissionAgents
    ].contains(route)) {
      _sellExpanded = true;
    } else if (route == AppRoute.stockTransfers) {
      _transfersExpanded = true;
    } else if (route == AppRoute.stockAdjustments) {
      _adjustmentsExpanded = true;
    } else if (route == AppRoute.expenses) {
      _expensesExpanded = true;
    } else if (const [AppRoute.reports, AppRoute.inventoryAudit]
        .contains(route)) {
      _reportsExpanded = true;
    } else if (const [
      AppRoute.settings,
      AppRoute.paymentAccounts,
      AppRoute.chequeManagement,
      AppRoute.annualClosing,
      AppRoute.moduleSettings,
      AppRoute.cloudSync
    ].contains(route)) {
      _settingsExpanded = true;
    }
  }

  bool _isModEnabled(String key) {
    if (widget.settings == null) return true;
    final s = widget.settings!;
    if (s.isConfigured && !s.isModuleAllowedForInstalledBusiness(key)) {
      return false;
    }
    return s.isModuleEnabled(key);
  }

  @override
  void dispose() {
    _menuSearchCtrl.dispose();
    super.dispose();
  }

  Widget _sectionHeader(String title) {
    if (_renderCompact) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),
      );
    }
    if (_filter.isNotEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final localized =
        PosLocalization.trPrimary(title, settings: widget.settings);
    return Padding(
      padding: const EdgeInsets.only(left: 14, right: 12, top: 16, bottom: 6),
      child: Row(
        children: [
          Flexible(
            child: Text(
              localized.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color:
                    isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Divider(
              height: 1,
              thickness: 0.8,
              color: isDark
                  ? const Color(0xFF334155).withValues(alpha: 0.6)
                  : const Color(0xFFE2E8F0),
            ),
          ),
        ],
      ),
    );
  }

  String _getDisplayTitle(String title) =>
      PosLocalization.trPrimary(title, settings: widget.settings);

  String? _getLocalizedSubtitle(String title) =>
      PosLocalization.trSecondary(title, settings: widget.settings);

  Widget _navItem({
    required IconData icon,
    required String title,
    required AppRoute route,
    bool hasSubmenu = false,
    bool isExpanded = false,
    bool isActiveParent = false,
    String? badgeText,
    Color? badgeColor,
    VoidCallback? onToggleSubmenu,
    VoidCallback? onTapDirect,
  }) {
    final displayTitle = _getDisplayTitle(title);
    final activeSubtitle = _getLocalizedSubtitle(title);
    final matchesFilter = _filter.isEmpty ||
        title.toLowerCase().contains(_filter) ||
        displayTitle.toLowerCase().contains(_filter) ||
        (activeSubtitle != null &&
            activeSubtitle.toLowerCase().contains(_filter));

    if (!matchesFilter) {
      return const SizedBox.shrink();
    }

    final isSelected = widget.selectedRoute == route || isActiveParent;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final activeBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFEEF2FF);
    final activeText =
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF4F46E5);
    final activeIcon =
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF4F46E5);
    final inactiveText =
        isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
    final inactiveIcon =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    if (_renderCompact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 8),
        child: Tooltip(
          message: activeSubtitle != null && activeSubtitle.isNotEmpty
              ? '$displayTitle ($activeSubtitle)'
              : displayTitle,
          preferBelow: false,
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(6),
          ),
          textStyle: const TextStyle(
              color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                if (hasSubmenu && onToggleSubmenu != null) {
                  onToggleSubmenu();
                }
                if (onTapDirect != null) {
                  onTapDirect();
                } else {
                  widget.onSelect(route);
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 42,
                decoration: BoxDecoration(
                  color: isSelected ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: isSelected
                      ? Border.all(
                          color: isDark
                              ? const Color(0xFF3B82F6)
                              : const Color(0xFFC7D2FE),
                          width: 1)
                      : null,
                ),
                child: Center(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(icon,
                          size: 21,
                          color: isSelected ? activeIcon : inactiveIcon),
                      if (badgeText != null)
                        Positioned(
                          top: -3,
                          right: -5,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: badgeColor ?? const Color(0xFFEF4444),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (hasSubmenu && onToggleSubmenu != null) {
              onToggleSubmenu();
              if (onTapDirect != null) {
                onTapDirect();
              }
            } else {
              widget.onSelect(route);
            }
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: isSelected
                  ? Border.all(
                      color: isDark
                          ? const Color(0xFF3B82F6).withValues(alpha: 0.5)
                          : const Color(0xFFC7D2FE),
                      width: 1)
                  : null,
            ),
            child: Row(
              children: [
                // Active indicator pill on left edge
                if (isSelected)
                  Container(
                    width: 3.5,
                    height: 18,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: activeIcon,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  )
                else
                  const SizedBox(width: 4),

                Icon(
                  icon,
                  size: 19,
                  color: isSelected ? activeIcon : inactiveIcon,
                ),
                const SizedBox(width: 10),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: isSelected ? activeText : inactiveText,
                          letterSpacing: -0.1,
                        ),
                      ),
                      if (activeSubtitle != null && activeSubtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            activeSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: (13.0 *
                                      (widget.settings?.secondaryFontScale ??
                                          0.82))
                                  .clamp(8.5, 11.5),
                              fontFamilyFallback:
                                  UrduFontService.resolvedFallbackFamilies(
                                      widget.settings),
                              color: isSelected
                                  ? (isDark
                                      ? const Color(0xFF93C5FD)
                                      : const Color(0xFF6366F1))
                                  : (isDark
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF94A3B8)),
                              fontWeight: FontWeight.normal,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                if (badgeText != null) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor ?? const Color(0xFF4F46E5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],

                if (hasSubmenu)
                  AnimatedRotation(
                    turns: isExpanded ? 0.25 : 0.0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 17,
                      color: isSelected ? activeIcon : const Color(0xFF94A3B8),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _subItem({
    required String title,
    required AppRoute route,
    bool isSecondaryAlias = false,
    VoidCallback? onTapCustom,
  }) {
    final displayTitle = _getDisplayTitle(title);
    final activeSubtitle = _getLocalizedSubtitle(title);
    final matchesFilter = _filter.isEmpty ||
        title.toLowerCase().contains(_filter) ||
        displayTitle.toLowerCase().contains(_filter) ||
        (activeSubtitle != null &&
            activeSubtitle.toLowerCase().contains(_filter));

    if (!matchesFilter) {
      return const SizedBox.shrink();
    }

    final bool isSelected;
    if (onTapCustom != null) {
      isSelected = false;
    } else if (_activeSubItemRoute == route && _activeSubItemTitle != null) {
      isSelected =
          widget.selectedRoute == route && _activeSubItemTitle == title;
    } else {
      isSelected = widget.selectedRoute == route && !isSecondaryAlias;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final activeBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFEEF2FF);
    final activeText =
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF4F46E5);
    final activeDot =
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF4F46E5);
    final inactiveText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    final inactiveDot =
        isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);

    return Padding(
      padding:
          const EdgeInsets.only(left: 28, right: 10, top: 1.5, bottom: 1.5),
      child: Material(
        color: Colors.transparent,
        child: Tooltip(
          message: activeSubtitle != null && activeSubtitle.isNotEmpty
              ? '$displayTitle ($activeSubtitle)'
              : displayTitle,
          waitDuration: const Duration(milliseconds: 350),
          child: InkWell(
            onTap: onTapCustom ??
                () {
                  setState(() {
                    _activeSubItemRoute = route;
                    _activeSubItemTitle = title;
                  });
                  widget.onSelect(route);
                },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
              decoration: BoxDecoration(
                color: isSelected ? activeBg : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  // Connecting Guide Dot
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? activeDot : inactiveDot,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected ? activeText : inactiveText,
                          ),
                        ),
                        if (activeSubtitle != null && activeSubtitle.isNotEmpty)
                          Text(
                            activeSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: (12.5 *
                                      (widget.settings?.secondaryFontScale ??
                                          0.82))
                                  .clamp(8.0, 11.0),
                              fontFamilyFallback:
                                  UrduFontService.resolvedFallbackFamilies(
                                      widget.settings),
                              color: isSelected
                                  ? activeText.withValues(alpha: 0.85)
                                  : (isDark
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF94A3B8)),
                              fontWeight: FontWeight.normal,
                            ),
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

  List<Widget> _buildMenuItems() {
    final user = AuthService.currentUser;
    bool can(String perm) => RoutePermissions.hasPerm(user, perm);
    bool canRoute(AppRoute route) =>
        RoutePermissions.canAccess(user, route, settings: widget.settings);
    final canPos = canRoute(AppRoute.posTerminal);
    final canProducts = canRoute(AppRoute.productsList);
    final canAddProduct = canRoute(AppRoute.addProduct);
    final canPrintLabels = canRoute(AppRoute.printLabels);
    final canSales = canRoute(AppRoute.salesList);
    final canReturns = canRoute(AppRoute.salesReturn);
    final canPurchases =
        canRoute(AppRoute.purchasesList) || canRoute(AppRoute.addPurchase);
    final canAddPurchase = canRoute(AppRoute.addPurchase);
    final canExpenses = canRoute(AppRoute.expenses);
    final canInventory = canRoute(AppRoute.stockTransfers) ||
        canRoute(AppRoute.stockAdjustments) ||
        canRoute(AppRoute.inventoryAudit) ||
        can('inventory.manage');
    final canReports = canRoute(AppRoute.reports);
    final canCustomers = canRoute(AppRoute.customers);
    final canSuppliers = canRoute(AppRoute.suppliers);
    final canKhata = canCustomers || canSuppliers;
    final canManageUsers = canRoute(AppRoute.userManagement);
    final canSettings = canRoute(AppRoute.settings);

    // Check if parent sections are active
    final isProductsActive = const [
      AppRoute.productsList,
      AppRoute.categories,
      AppRoute.addProduct,
      AppRoute.printLabels,
      AppRoute.variationTemplates,
      AppRoute.units,
      AppRoute.brands,
      AppRoute.warranties,
      AppRoute.sellingPriceGroups,
      AppRoute.importProducts,
      AppRoute.discountRules
    ].contains(widget.selectedRoute);
    final isPurchasesActive = const [
      AppRoute.purchasesList,
      AppRoute.purchaseReturn,
      AppRoute.addPurchase,
      AppRoute.purchaseOrders
    ].contains(widget.selectedRoute);
    final isSellActive = const [
      AppRoute.posTerminal,
      AppRoute.salesList,
      AppRoute.salesReturn,
      AppRoute.salesOrders,
      AppRoute.commissionAgents
    ].contains(widget.selectedRoute);
    final isContactsActive = const [AppRoute.customers, AppRoute.suppliers]
        .contains(widget.selectedRoute);
    final isTransfersActive = widget.selectedRoute == AppRoute.stockTransfers;
    final isAdjustmentsActive =
        widget.selectedRoute == AppRoute.stockAdjustments;
    final isExpensesActive = widget.selectedRoute == AppRoute.expenses;
    final isReportsActive = const [AppRoute.reports, AppRoute.inventoryAudit]
        .contains(widget.selectedRoute);
    final isSettingsActive = const [
      AppRoute.settings,
      AppRoute.paymentAccounts,
      AppRoute.chequeManagement,
      AppRoute.annualClosing,
      AppRoute.moduleSettings,
      AppRoute.cloudSync
    ].contains(widget.selectedRoute);
    final hasDirectModuleItems = canRoute(AppRoute.restaurantCafe) ||
        canRoute(AppRoute.repairService) ||
        canRoute(AppRoute.hotelManagement) ||
        canRoute(AppRoute.gymFitness) ||
        canRoute(AppRoute.manufacturing) ||
        canRoute(AppRoute.wooCommerceSync) ||
        canRoute(AppRoute.hrmEmployee) ||
        canRoute(AppRoute.accountingCrm) ||
        canRoute(AppRoute.fruitMandi) ||
        canRoute(AppRoute.poultryBusiness);

    return [
      // ==========================================
      // SECTION 1: OVERVIEW & COUNTER
      // ==========================================
      _sectionHeader('Dashboard & Counter'),

      // 1. Home (Dashboard)
      _navItem(
        icon: Icons.dashboard_outlined,
        title: 'Home',
        route: AppRoute.dashboard,
      ),

      // POS Terminal Quick Link
      if (canPos)
        _navItem(
          icon: Icons.point_of_sale_rounded,
          title: 'POS Terminal (F1)',
          badgeText: 'F1',
          badgeColor: const Color(0xFF10B981),
          route: AppRoute.posTerminal,
        ),

      // ==========================================
      // SECTION 2: INVENTORY & CATALOG
      // ==========================================
      if (canProducts || canInventory) ...[
        _sectionHeader('Inventory & Products'),

        // 4. Products
        if (canProducts) ...[
          _navItem(
            icon: Icons.inventory_2_outlined,
            title: 'Products',
            route: AppRoute.productsList,
            hasSubmenu: true,
            isExpanded: _productsExpanded,
            isActiveParent: isProductsActive,
            onToggleSubmenu: () =>
                setState(() => _productsExpanded = !_productsExpanded),
            onTapDirect: () => widget.onSelect(AppRoute.productsList),
          ),
          if (!_renderCompact && _productsExpanded) ...[
            _subItem(title: 'List Products', route: AppRoute.productsList),
            if (canAddProduct)
              _subItem(title: 'Add Product', route: AppRoute.addProduct),
            if (canPrintLabels &&
                _isModEnabled(BusinessSettings.modulePrintLabels))
              _subItem(title: 'Print Labels', route: AppRoute.printLabels),
            if (canRoute(AppRoute.variationTemplates) &&
                _isModEnabled(BusinessSettings.moduleVariations))
              _subItem(title: 'Variations', route: AppRoute.variationTemplates),
            if (canRoute(AppRoute.importProducts) &&
                _isModEnabled(BusinessSettings.modulePrintLabels))
              _subItem(
                  title: 'Import Products', route: AppRoute.importProducts),
            if (canRoute(AppRoute.sellingPriceGroups) &&
                _isModEnabled(BusinessSettings.moduleWholesaleTools))
              _subItem(
                  title: 'Price Groups', route: AppRoute.sellingPriceGroups),
            if (canRoute(AppRoute.discountRules) &&
                _isModEnabled(BusinessSettings.moduleWholesaleTools))
              _subItem(title: 'Discount Rules', route: AppRoute.discountRules),
            if (canRoute(AppRoute.units))
              _subItem(title: 'Units', route: AppRoute.units),
            if (canRoute(AppRoute.categories))
              _subItem(title: 'Categories', route: AppRoute.categories),
            if (canRoute(AppRoute.brands))
              _subItem(title: 'Brands', route: AppRoute.brands),
            if (canRoute(AppRoute.warranties))
              _subItem(title: 'Warranties', route: AppRoute.warranties),
          ],
        ],
      ],

      // Stock Transfers
      if (canRoute(AppRoute.stockTransfers) &&
          _isModEnabled(BusinessSettings.moduleStockTransfers)) ...[
        _navItem(
          icon: Icons.local_shipping_outlined,
          title: 'Stock Transfers',
          route: AppRoute.stockTransfers,
          hasSubmenu: true,
          isExpanded: _transfersExpanded,
          isActiveParent: isTransfersActive,
          onToggleSubmenu: () =>
              setState(() => _transfersExpanded = !_transfersExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.stockTransfers),
        ),
        if (!_renderCompact && _transfersExpanded) ...[
          _subItem(title: 'List Transfers', route: AppRoute.stockTransfers),
          _subItem(
            title: 'Add Transfer',
            route: AppRoute.stockTransfers,
            isSecondaryAlias: true,
          ),
        ],
      ],

      // Stock Adjustment
      if (canRoute(AppRoute.stockAdjustments) &&
          _isModEnabled(BusinessSettings.moduleStockAudit)) ...[
        _navItem(
          icon: Icons.tune_outlined,
          title: 'Stock Adjustment',
          route: AppRoute.stockAdjustments,
          hasSubmenu: true,
          isExpanded: _adjustmentsExpanded,
          isActiveParent: isAdjustmentsActive,
          onToggleSubmenu: () =>
              setState(() => _adjustmentsExpanded = !_adjustmentsExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.stockAdjustments),
        ),
        if (!_renderCompact && _adjustmentsExpanded) ...[
          _subItem(title: 'Adjustments List', route: AppRoute.stockAdjustments),
          _subItem(
            title: 'Add Adjustment',
            route: AppRoute.stockAdjustments,
            isSecondaryAlias: true,
          ),
        ],
      ],

      // ==========================================
      // SECTION 3: SALES & PURCHASES
      // ==========================================
      if (canSales || canPos || canPurchases || canExpenses)
        _sectionHeader('Sales & Purchases'),

      // Sell
      if (canSales || canPos) ...[
        _navItem(
          icon: Icons.receipt_long_outlined,
          title: 'Sell',
          route: AppRoute.salesList,
          hasSubmenu: true,
          isExpanded: _sellExpanded,
          isActiveParent: isSellActive,
          onToggleSubmenu: () => setState(() => _sellExpanded = !_sellExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.salesList),
        ),
        if (!_renderCompact && _sellExpanded) ...[
          if (canSales) _subItem(title: 'All Sales', route: AppRoute.salesList),
          if (canRoute(AppRoute.salesOrders) &&
              _isModEnabled(BusinessSettings.moduleWholesaleTools))
            _subItem(title: 'Sales Orders', route: AppRoute.salesOrders),
          if (canRoute(AppRoute.commissionAgents) &&
              _isModEnabled(BusinessSettings.moduleWholesaleTools))
            _subItem(
                title: 'Commission Agents', route: AppRoute.commissionAgents),
          if (canPos)
            _subItem(title: 'POS Terminal', route: AppRoute.posTerminal),
          if (canSales)
            _subItem(
              title: 'List POS',
              route: AppRoute.salesList,
              isSecondaryAlias: true,
            ),
          if (canReturns && _isModEnabled(BusinessSettings.moduleReturns))
            _subItem(title: 'Sales Return', route: AppRoute.salesReturn),
        ],
      ],

      // Purchases
      if (canPurchases) ...[
        _navItem(
          icon: Icons.shopping_cart_outlined,
          title: 'Purchases',
          route: AppRoute.purchasesList,
          hasSubmenu: true,
          isExpanded: _purchasesExpanded,
          isActiveParent: isPurchasesActive,
          onToggleSubmenu: () =>
              setState(() => _purchasesExpanded = !_purchasesExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.purchasesList),
        ),
        if (!_renderCompact && _purchasesExpanded) ...[
          if (canRoute(AppRoute.purchasesList))
            _subItem(title: 'Purchases List', route: AppRoute.purchasesList),
          if (canRoute(AppRoute.purchaseOrders) &&
              _isModEnabled(BusinessSettings.moduleWholesaleTools))
            _subItem(title: 'Purchase Orders', route: AppRoute.purchaseOrders),
          if (canAddPurchase)
            _subItem(title: 'Add Purchase', route: AppRoute.addPurchase),
          if (canRoute(AppRoute.purchaseReturn) &&
              _isModEnabled(BusinessSettings.moduleReturns))
            _subItem(title: 'Purchase Return', route: AppRoute.purchaseReturn),
        ],
      ],

      // Expenses
      if (canExpenses && _isModEnabled(BusinessSettings.moduleExpenses)) ...[
        _navItem(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Expenses',
          route: AppRoute.expenses,
          hasSubmenu: true,
          isExpanded: _expensesExpanded,
          isActiveParent: isExpensesActive,
          onToggleSubmenu: () =>
              setState(() => _expensesExpanded = !_expensesExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.expenses),
        ),
        if (!_renderCompact && _expensesExpanded) ...[
          _subItem(title: 'List Expenses', route: AppRoute.expenses),
          _subItem(
            title: 'Add Expense',
            route: AppRoute.expenses,
            isSecondaryAlias: true,
          ),
        ],
      ],

      // ==========================================
      // SECTION 4: CONTACTS & ACCOUNTS
      // ==========================================
      _sectionHeader('Contacts & Khata'),

      // Contacts
      if (canKhata)
        _navItem(
          icon: Icons.people_alt_outlined,
          title: 'Contacts & Khata',
          route: AppRoute.customers,
          hasSubmenu: true,
          isExpanded: _contactsExpanded,
          isActiveParent: isContactsActive,
          onToggleSubmenu: () =>
              setState(() => _contactsExpanded = !_contactsExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.customers),
        ),
      if (!_renderCompact && _contactsExpanded && canKhata) ...[
        if (canCustomers)
          _subItem(title: 'Customers', route: AppRoute.customers),
        if (canSuppliers)
          _subItem(title: 'Suppliers', route: AppRoute.suppliers),
        if (canCustomers)
          _subItem(
            title: 'Customer Groups',
            route: AppRoute.customers,
            isSecondaryAlias: true,
          ),
      ],

      if (canRoute(AppRoute.chequeManagement)) ...[
        _navItem(
          icon: Icons.account_balance_outlined,
          title: 'Cheques & Clearing',
          route: AppRoute.chequeManagement,
        ),
      ],

      // User Management
      if (canManageUsers)
        _navItem(
          icon: Icons.manage_accounts_outlined,
          title: 'User Management',
          route: AppRoute.userManagement,
          hasSubmenu: true,
          isExpanded: _userMgmtExpanded,
          isActiveParent: widget.selectedRoute == AppRoute.userManagement,
          onToggleSubmenu: () =>
              setState(() => _userMgmtExpanded = !_userMgmtExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.userManagement),
        ),
      if (!_renderCompact && _userMgmtExpanded && canManageUsers) ...[
        _subItem(title: 'Users', route: AppRoute.userManagement),
        _subItem(
          title: 'Roles & Permissions',
          route: AppRoute.userManagement,
          isSecondaryAlias: true,
        ),
      ],

      // ==========================================
      // SECTION 5: INTELLIGENCE & AUDIT
      // ==========================================
      _sectionHeader('Reports & Audit'),

      // Reports
      if (canReports && _isModEnabled(BusinessSettings.moduleReporting)) ...[
        _navItem(
          icon: Icons.analytics_outlined,
          title: 'Reports',
          route: AppRoute.reports,
          hasSubmenu: true,
          isExpanded: _reportsExpanded,
          isActiveParent: isReportsActive,
          onToggleSubmenu: () =>
              setState(() => _reportsExpanded = !_reportsExpanded),
          onTapDirect: () => widget.onSelect(AppRoute.reports),
        ),
        if (!_renderCompact && _reportsExpanded) ...[
          _subItem(title: 'Profit / Loss Report', route: AppRoute.reports),
          _subItem(
            title: 'Purchase & Sale',
            route: AppRoute.reports,
            isSecondaryAlias: true,
          ),
          if (_isModEnabled(BusinessSettings.moduleFiscalTax))
            _subItem(
              title: 'Tax Report',
              route: AppRoute.reports,
              isSecondaryAlias: true,
            ),
          _subItem(
            title: 'Contact Dues',
            route: AppRoute.reports,
            isSecondaryAlias: true,
          ),
          if (_isModEnabled(BusinessSettings.moduleStockAudit))
            _subItem(
                title: 'Stock & Expiry Audit', route: AppRoute.inventoryAudit),
          _subItem(
            title: 'Trending Products',
            route: AppRoute.reports,
            isSecondaryAlias: true,
          ),
        ],
      ] else if (canReports &&
          _isModEnabled(BusinessSettings.moduleStockAudit)) ...[
        _navItem(
          icon: Icons.fact_check_outlined,
          title: 'Stock & Expiry Audit',
          route: AppRoute.inventoryAudit,
        ),
      ],

      // Notification Templates
      if (canRoute(AppRoute.notificationTemplates))
        _navItem(
          icon: Icons.mark_email_read_outlined,
          title: 'SMS & WhatsApp Alerts',
          route: AppRoute.notificationTemplates,
        ),

      // ==========================================
      // SECTION 6: INSTALLED BUSINESS MODULES (CLIENT-SCOPED)
      // ==========================================
      if (hasDirectModuleItems) ...[
        _sectionHeader('Business Operations'),
        if (canRoute(AppRoute.restaurantCafe))
          _navItem(
            icon: Icons.restaurant_rounded,
            title: 'Restaurant / Cafe',
            route: AppRoute.restaurantCafe,
            isActiveParent: widget.selectedRoute == AppRoute.restaurantCafe,
          ),
        if (canRoute(AppRoute.repairService))
          _navItem(
            icon: Icons.build_circle_outlined,
            title: 'Repair Shop / Service',
            route: AppRoute.repairService,
            isActiveParent: widget.selectedRoute == AppRoute.repairService,
          ),
        if (canRoute(AppRoute.hotelManagement))
          _navItem(
            icon: Icons.hotel_outlined,
            title: 'Hotel Management',
            route: AppRoute.hotelManagement,
            isActiveParent: widget.selectedRoute == AppRoute.hotelManagement,
          ),
        if (canRoute(AppRoute.gymFitness))
          _navItem(
            icon: Icons.fitness_center_rounded,
            title: 'Gym & Fitness Center',
            route: AppRoute.gymFitness,
            isActiveParent: widget.selectedRoute == AppRoute.gymFitness,
          ),
        if (canRoute(AppRoute.manufacturing))
          _navItem(
            icon: Icons.precision_manufacturing_outlined,
            title: 'Manufacturing / BOM',
            route: AppRoute.manufacturing,
            isActiveParent: widget.selectedRoute == AppRoute.manufacturing,
          ),
        if (canRoute(AppRoute.fruitMandi))
          _navItem(
            icon: Icons.agriculture_outlined,
            title: 'Fruit Mandi (Arhat)',
            route: AppRoute.fruitMandi,
            isActiveParent: widget.selectedRoute == AppRoute.fruitMandi,
          ),
        if (canRoute(AppRoute.poultryBusiness))
          _navItem(
            icon: Icons.egg_outlined,
            title: 'Poultry Farm & Trading',
            route: AppRoute.poultryBusiness,
            isActiveParent: widget.selectedRoute == AppRoute.poultryBusiness,
          ),
        if (canRoute(AppRoute.wooCommerceSync))
          _navItem(
            icon: Icons.shopping_bag_outlined,
            title: 'Online Store (Woo)',
            route: AppRoute.wooCommerceSync,
            isActiveParent: widget.selectedRoute == AppRoute.wooCommerceSync,
          ),
        if (canRoute(AppRoute.hrmEmployee))
          _navItem(
            icon: Icons.badge_outlined,
            title: 'HR & Employee (Payroll)',
            route: AppRoute.hrmEmployee,
            isActiveParent: widget.selectedRoute == AppRoute.hrmEmployee,
          ),
        if (canRoute(AppRoute.accountingCrm))
          _navItem(
            icon: Icons.account_balance_outlined,
            title: 'Accounting & Ledgers',
            route: AppRoute.accountingCrm,
            isActiveParent: widget.selectedRoute == AppRoute.accountingCrm,
          ),
        if (canRoute(AppRoute.paymentAccounts))
          _navItem(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Cash & Bank Accounts',
            route: AppRoute.paymentAccounts,
            isActiveParent: widget.selectedRoute == AppRoute.paymentAccounts,
          ),
      ],

      // ==========================================
      // SECTION 7: SYSTEM PREFERENCES (ALWAYS LAST)
      // ==========================================
      if (canSettings) _sectionHeader('System Settings'),

      if (canSettings) ...[
        ValueListenableBuilder<Map<String, dynamic>?>(
          valueListenable: BackupUpdateService.availableUpdateNotifier,
          builder: (context, updateInfo, _) {
            final hasUpdate = updateInfo != null &&
                updateInfo['has_update'] == true &&
                updateInfo['update_allowed'] == true;
            final verLabel =
                (updateInfo?['latest_version'] ?? '').toString().trim();
            return _navItem(
              icon: Icons.settings_suggest_outlined,
              title: 'Settings',
              route: AppRoute.settings,
              hasSubmenu: true,
              isExpanded: _settingsExpanded,
              isActiveParent: isSettingsActive,
              badgeText: hasUpdate
                  ? (verLabel.isNotEmpty ? 'v$verLabel' : 'NEW')
                  : null,
              badgeColor: hasUpdate ? const Color(0xFF10B981) : null,
              onToggleSubmenu: () =>
                  setState(() => _settingsExpanded = !_settingsExpanded),
              onTapDirect: () => widget.onSelect(AppRoute.settings),
            );
          },
        ),
        if (!_renderCompact && _settingsExpanded) ...[
          _subItem(title: 'Business Settings', route: AppRoute.settings),
          if (canRoute(AppRoute.paymentAccounts))
            _subItem(
                title: 'Payment Accounts', route: AppRoute.paymentAccounts),
          if (canRoute(AppRoute.annualClosing))
            _subItem(
                title: 'Annual Fiscal Closing', route: AppRoute.annualClosing),
          if (canRoute(AppRoute.cloudSync))
            _subItem(title: 'Cloud & MySQL Sync', route: AppRoute.cloudSync),
          _subItem(title: 'Modular Features', route: AppRoute.moduleSettings),
          _subItem(
            title: 'About Developer & Support',
            route: AppRoute.settings,
            onTapCustom: () =>
                AboutDeveloperDialog.show(context, settings: widget.settings),
          ),
        ],
      ],

      const SizedBox(height: 24),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = AuthService.currentUser;
    final userName = user?.name ?? 'Admin User';
    final userRole = user?.role ?? 'Superadmin';
    final branchName = widget.settings?.branchName ?? 'Main Branch HQ';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: widget.isCollapsed ? 68 : 252,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        border: Border(
          right: BorderSide(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
            blurRadius: 10,
            offset: const Offset(2, 0),
          ),
        ],
      ),
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, sidebarConstraints) {
            _renderCompact =
                widget.isCollapsed || sidebarConstraints.maxWidth < 170;
            return Column(
              children: [
                // 1. Search Box (Only when expanded)
                if (!_renderCompact)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                    child: Container(
                      height: 38,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: TextField(
                        controller: _menuSearchCtrl,
                        inputFormatters:
                            UrduKeyboardService.textInputFormatters(
                          widget.settings,
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                        onChanged: (val) =>
                            setState(() => _filter = val.trim().toLowerCase()),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Search menu...',
                              settings: widget.settings),
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8),
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 17,
                            color: isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8),
                          ),
                          suffixIcon: _filter.isNotEmpty
                              ? IconButton(
                                  icon:
                                      const Icon(Icons.close_rounded, size: 14),
                                  onPressed: () {
                                    _menuSearchCtrl.clear();
                                    setState(() => _filter = '');
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 9),
                        ),
                      ),
                    ),
                  ),

                // 2. High-Impact Fast Checkout Terminal Action Pill
                if (RoutePermissions.canAccess(user, AppRoute.posTerminal,
                    settings: widget.settings))
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: _renderCompact ? 8 : 12,
                      vertical: 6,
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => widget.onSelect(AppRoute.posTerminal),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 42,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF4F46E5), Color(0xFF6366F1)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF4F46E5)
                                    .withValues(alpha: 0.35),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: _renderCompact
                              ? const Center(
                                  child: Icon(Icons.bolt_rounded,
                                      color: Colors.white, size: 22),
                                )
                              : Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.bolt_rounded,
                                          color: Colors.amberAccent, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          PosLocalization.tr('POS Terminal',
                                              settings: widget.settings),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.22),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: const Text(
                                          'F1',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),

                // 3. Navigation Items Scrollable Tree
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    children: _buildMenuItems(),
                  ),
                ),

                // 4. Sleek Profile & Active Branch Footer Card
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: _renderCompact ? 8 : 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B).withValues(alpha: 0.6)
                        : const Color(0xFFF8FAFC),
                    border: Border(
                      top: BorderSide(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                  child: _renderCompact
                      ? Tooltip(
                          message: PosLocalization.trParams(
                            '{user} ({role})\n{branch}\n● Smart POS Live',
                            {
                              'user': userName,
                              'role': PosLocalization.tr(userRole,
                                  settings: widget.settings),
                              'branch': branchName,
                            },
                            settings: widget.settings,
                          ),
                          preferBelow: false,
                          child: Center(
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: const Color(0xFF4F46E5),
                                  child: Text(
                                    userName.isNotEmpty
                                        ? userName[0].toUpperCase()
                                        : 'A',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13),
                                  ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: -1,
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.white, width: 1.5),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Row(
                          children: [
                            CircleAvatar(
                              radius: 17,
                              backgroundColor: const Color(0xFF4F46E5),
                              child: Text(
                                userName.isNotEmpty
                                    ? userName[0].toUpperCase()
                                    : 'A',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    userName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Row(
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFF10B981),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          branchName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Tooltip(
                              message: PosLocalization.tr(
                                  'About Developer & Support (Webpixels)',
                                  settings: widget.settings),
                              child: InkWell(
                                onTap: () => AboutDeveloperDialog.show(context,
                                    settings: widget.settings),
                                borderRadius: BorderRadius.circular(4),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF4F46E5)
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFF4F46E5)
                                          .withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.verified,
                                          size: 10, color: Color(0xFF4F46E5)),
                                      SizedBox(width: 3),
                                      Text(
                                        'v${BackupUpdateService.currentAppVersion}',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F46E5),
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
              ],
            );
          },
        ),
      ),
    );
  }
}
