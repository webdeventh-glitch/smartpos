import '../models/business_settings.dart';
import '../models/user.dart';
import 'app_routes.dart';

/// Centralized, fail-closed RBAC & module-gate helper used across [MainShell],
/// [SmartSidebar], [QuickCommandPaletteDialog], and feature screens.
class RoutePermissions {
  RoutePermissions._();

  /// Fail-closed permission check: returns `false` when [user] is `null` or inactive.
  static bool hasPerm(User? user, String permission) {
    if (user == null || !user.isActive) return false;
    return user.hasPermission(permission);
  }

  /// Fail-closed check returning `true` if [user] holds any permission in [permissions].
  static bool hasAnyPerm(User? user, List<String> permissions) {
    if (user == null || !user.isActive) return false;
    for (final perm in permissions) {
      if (user.hasPermission(perm)) return true;
    }
    return false;
  }

  /// Whether [user] is permitted to view purchase/cost prices (`report.view_cost_price`).
  static bool canViewCostPrice(User? user) =>
      hasPerm(user, 'report.view_cost_price');

  /// Whether [user] is permitted to view profit/margin figures (`report.view_profit`).
  static bool canViewProfit(User? user) => hasPerm(user, 'report.view_profit');

  /// Checks whether the module backing [route] is enabled in [settings].
  static bool isModuleEnabledForRoute(
    BusinessSettings? settings,
    AppRoute route, {
    bool enforceConfiguredOnly = false,
  }) {
    if (settings == null) return true;
    if (enforceConfiguredOnly && !settings.isConfigured) return true;

    switch (route) {
      case AppRoute.restaurantCafe:
        return settings.isModuleEnabled(BusinessSettings.moduleRestaurant);
      case AppRoute.repairService:
        return settings.isModuleEnabled(BusinessSettings.moduleRepair);
      case AppRoute.hotelManagement:
        return settings.isModuleEnabled(BusinessSettings.moduleHotel);
      case AppRoute.gymFitness:
        return settings.isModuleEnabled(BusinessSettings.moduleGym);
      case AppRoute.manufacturing:
        return settings.isModuleEnabled(BusinessSettings.moduleManufacturing);
      case AppRoute.fruitMandi:
        return settings.isModuleEnabled(BusinessSettings.moduleFruitMandi);
      case AppRoute.poultryBusiness:
        return settings.isModuleEnabled(BusinessSettings.modulePoultry);
      case AppRoute.notificationTemplates:
        return settings.isModuleEnabled(BusinessSettings.moduleMessaging);
      case AppRoute.cloudSync:
        return settings.isModuleEnabled(BusinessSettings.moduleCloudSync);
      case AppRoute.paymentAccounts:
      case AppRoute.chequeManagement:
      case AppRoute.accountingCrm:
        return settings.isModuleEnabled(BusinessSettings.moduleAccountingCrm);
      case AppRoute.salesOrders:
      case AppRoute.purchaseOrders:
      case AppRoute.sellingPriceGroups:
      case AppRoute.discountRules:
      case AppRoute.commissionAgents:
        return settings.isModuleEnabled(BusinessSettings.moduleWholesaleTools);
      case AppRoute.printLabels:
      case AppRoute.importProducts:
        return settings.isModuleEnabled(BusinessSettings.modulePrintLabels);
      case AppRoute.variationTemplates:
        return settings.isModuleEnabled(BusinessSettings.moduleVariations);
      case AppRoute.stockTransfers:
        return settings.isModuleEnabled(BusinessSettings.moduleStockTransfers);
      case AppRoute.stockAdjustments:
      case AppRoute.inventoryAudit:
        return settings.isModuleEnabled(BusinessSettings.moduleStockAudit);
      case AppRoute.expenses:
        return settings.isModuleEnabled(BusinessSettings.moduleExpenses);
      case AppRoute.salesReturn:
      case AppRoute.purchaseReturn:
        return settings.isModuleEnabled(BusinessSettings.moduleReturns);
      case AppRoute.annualClosing:
        return settings.isModuleEnabled(BusinessSettings.moduleFiscalClosing);
      case AppRoute.hrmEmployee:
        return settings.isModuleEnabled(BusinessSettings.moduleHrm);
      case AppRoute.wooCommerceSync:
        return settings.isModuleEnabled(BusinessSettings.moduleWooCommerce);
      case AppRoute.reports:
        return settings.isModuleEnabled(BusinessSettings.moduleReporting);
      default:
        return true;
    }
  }

  /// Centralized fail-closed route guard (`user == null` -> `false`).
  static bool canAccess(
    User? user,
    AppRoute route, {
    BusinessSettings? settings,
    bool enforceConfiguredModulesOnly = false,
    bool isEditingProduct = false,
  }) {
    if (user == null || !user.isActive) return false;
    if (!isModuleEnabledForRoute(
      settings,
      route,
      enforceConfiguredOnly: enforceConfiguredModulesOnly,
    )) {
      return false;
    }
    if (user.isAdmin) return true;

    switch (route) {
      case AppRoute.dashboard:
        return true;
      case AppRoute.posTerminal:
      case AppRoute.restaurantCafe:
      case AppRoute.repairService:
      case AppRoute.hotelManagement:
      case AppRoute.gymFitness:
      case AppRoute.fruitMandi:
      case AppRoute.poultryBusiness:
        return user.hasPermission('pos.access');
      case AppRoute.hrmEmployee:
        return user.hasPermission('user.manage') ||
            user.hasPermission('expense.add');
      case AppRoute.accountingCrm:
      case AppRoute.paymentAccounts:
      case AppRoute.chequeManagement:
        return user.hasPermission('account.manage');
      case AppRoute.manufacturing:
        return user.hasPermission('inventory.adjust') ||
            user.hasPermission('product.create');
      case AppRoute.wooCommerceSync:
      case AppRoute.businessModulesHub:
      case AppRoute.settings:
      case AppRoute.moduleSettings:
      case AppRoute.cloudSync:
      case AppRoute.notificationTemplates:
        return user.hasPermission('settings.manage');
      case AppRoute.productsList:
      case AppRoute.categories:
      case AppRoute.units:
      case AppRoute.brands:
      case AppRoute.warranties:
        return user.hasPermission('product.view');
      case AppRoute.addProduct:
        return isEditingProduct
            ? user.hasPermission('product.edit')
            : user.hasPermission('product.create');
      case AppRoute.printLabels:
        return user.hasPermission('product.print_labels');
      case AppRoute.importProducts:
        return user.hasPermission('product.import');
      case AppRoute.variationTemplates:
      case AppRoute.sellingPriceGroups:
      case AppRoute.discountRules:
        return user.hasPermission('product.edit') ||
            user.hasPermission('settings.manage');
      case AppRoute.salesList:
      case AppRoute.salesOrders:
      case AppRoute.commissionAgents:
        return user.hasPermission('sale.view');
      case AppRoute.salesReturn:
        return user.hasPermission('sale.return');
      case AppRoute.purchasesList:
      case AppRoute.purchaseOrders:
        return user.hasPermission('purchase.view');
      case AppRoute.addPurchase:
        return user.hasPermission('purchase.create');
      case AppRoute.purchaseReturn:
        return user.hasPermission('purchase.return');
      case AppRoute.customers:
        return user.hasPermission('customer.view') ||
            user.hasPermission('customer.manage') ||
            user.hasPermission('contact.khata_payment');
      case AppRoute.suppliers:
        return user.hasPermission('supplier.view') ||
            user.hasPermission('supplier.manage') ||
            user.hasPermission('contact.khata_payment');
      case AppRoute.expenses:
        return user.hasPermission('expense.view') ||
            user.hasPermission('expense.add');
      case AppRoute.reports:
        return user.hasPermission('report.view');
      case AppRoute.stockTransfers:
        return user.hasPermission('inventory.transfer');
      case AppRoute.stockAdjustments:
        return user.hasPermission('inventory.adjust');
      case AppRoute.inventoryAudit:
        return user.hasPermission('inventory.audit');
      case AppRoute.annualClosing:
        return user.hasPermission('fiscal.close');
      case AppRoute.userManagement:
        return user.hasPermission('user.manage') ||
            user.hasPermission('role.manage');
    }
  }
}
