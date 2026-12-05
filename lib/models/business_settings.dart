import 'package:intl/intl.dart';
import 'model_helpers.dart';
import 'print_document_config.dart';

/// Business settings and store configuration
class BusinessSettings {
  final int id;
  final String businessName;
  final String branchName;
  final String currencySymbol;
  final String currencyCode;
  final double defaultTaxRate;
  final String phone;
  final String email;
  final String address;
  final String invoicePrefix;
  final String receiptFooter;
  final String purchaseKey;
  final String
      businessType; // 'general', 'pharmacy', 'solar', 'electronics', 'clothing'
  final String drugLicenseNo;
  final String dlWarrantor;
  final String timeZone;
  final String currencyPlacement; // 'before', 'after'
  final String financialYearStartMonth;
  final String stockAccountingMethod; // 'FIFO', 'LIFO', 'Average'
  final int transactionEditDays;
  final String dateFormat;
  final String timeFormat;
  final int currencyPrecision;
  final int quantityPrecision;
  final double defaultProfitPercent;
  final String startDate;
  final bool isConfigured;
  final String logoPath;
  final String trialStartDate;
  final String enabledModules;
  final String setupDisabledModules;
  final String syncMode; // 'offline', 'hybrid', 'online'
  final String syncServerUrl;
  final String syncApiKey;
  final int syncBranchId;
  final int syncAutoIntervalMinutes;
  final String lastSyncTimestamp;
  final String loginBannerPath;
  final String loginSideTitle;
  final String loginSideSubtitle;

  final String taxNumber;
  final String hardwareId;
  final String
      deploymentMode; // 'offline_server', 'lan_secondary', 'cloud_hybrid'
  final String serverHost;
  final int serverPort;
  final String dbHost;
  final int dbPort;
  final String dbName;
  final String dbUser;
  final String dbPassword;
  final String primaryDbType; // 'mysql', 'postgresql', 'sqlite'
  final bool autoStartEmbeddedServer;
  final int embeddedServerPort;
  final String industryPresets;
  final String receiptPaperSize; // '80mm', '58mm', 'a4'
  final String receiptHeaderTagline;
  final String receiptHeaderNote;
  final String receiptReturnPolicy;
  final bool showLogoOnReceipt;
  final bool showBarcodeOnReceipt;
  final bool showQrOnReceipt;
  final bool showCustomerBalanceOnReceipt;
  final bool showTaxBreakdownOnReceipt;
  final bool showCashierNameOnReceipt;
  final int invoicePrintCopies;
  final bool multiCurrencyEnabled;
  final String exchangeRatesJson;
  final String customRatesJson;
  final String lastRatesSync;
  final String invoiceLayoutDesign; // 'detailed', 'classic', 'elegant', 'slim'
  final bool showBatchOnInvoice;
  final bool showExpiryOnInvoice;
  final bool showBrandOnInvoice;
  final bool showSkuOnInvoice;
  final bool showWarrantyOnInvoice;
  final bool showTotalInWords;
  final bool enablePosSounds;
  final String primaryLanguage;
  final String totalInWordsLanguage;
  final bool enableSecondaryLanguage;
  final String secondaryLanguage;
  final String invoiceHeading;
  final int sessionTimeoutMinutes;
  final bool autoPrintReceipt;
  final bool autoPrintKot;
  final int? defaultPrinterId;
  final int? defaultInvoiceLayoutId;
  final bool autoBackupEnabled;
  final String backupFrequency; // 'daily', 'weekly', 'custom'
  final int backupIntervalHours;
  final int backupRetentionCount;
  final String lastAutoBackupAt;
  final String customBackupDir;
  final bool touchFriendlyMode;
  final String keyboardShortcutsJson;
  final bool allowOverselling;
  final bool showPosProductPanel;
  final bool compactPosProductList;
  final bool autoFocusBarcodeSearch;
  final bool confirmBeforeCancelSale;
  final bool confirmBeforeCashSale;
  final bool enableCounterTokenQueue;
  final bool enableBonusSystem;
  final bool enableVoiceSearch;
  final String fiscalComplianceMode; // 'none', 'zatca', 'fbr'
  final String fbrPosId;
  final String zatcaVatNumber;
  final String whatsappCloudToken;
  final String whatsappPhoneNumberId;
  final bool autoSendWhatsAppReceipt;
  final String posDefaultPrintFormat; // 'thermal', 'a4'
  final String
      defaultBarcodeType; // 'Code 128 (C128)', 'Code 39', 'EAN-13', 'UPC-A'
  final bool promptWalkinCustomerName;
  final bool enableCardPayment;
  final bool enableEasyPaisa;
  final bool enableJazzCash;
  final bool enableBankTransfer;
  final bool enableCreditSale;
  final bool enableChequePayment;
  final bool enableTax;
  final bool taxInclusivePricing;
  final bool blindRegisterClosing;
  final String fiscalLockDate;
  final String urduFontFamily;
  final double secondaryFontScale;
  final double uiFontScale;
  final bool autoUrduKeyboard;
  final String printConfigJson;

  BusinessSettings({
    this.id = 1,
    this.businessName = 'Smart POS System',
    this.branchName = 'Main Branch HQ',
    this.currencySymbol = 'Rs',
    this.currencyCode = 'PKR',
    this.defaultTaxRate = 5.0,
    this.phone = '+92 300 1234567',
    this.email = 'contact@smartpos.com',
    this.address = 'Commercial Plaza, Main Boulevard, Karachi',
    this.invoicePrefix = 'INV-',
    this.receiptFooter = 'Thank you for your business! Please visit again.',
    this.purchaseKey = '',
    this.businessType = 'general',
    this.drugLicenseNo = '',
    this.dlWarrantor = 'Irfan Khan',
    this.timeZone = 'Asia/Karachi',
    this.currencyPlacement = 'before',
    this.financialYearStartMonth = 'January',
    this.stockAccountingMethod = 'FIFO',
    this.transactionEditDays = 30,
    this.dateFormat = 'dd/mm/yyyy',
    this.timeFormat = '12 Hour',
    this.currencyPrecision = 2,
    this.quantityPrecision = 2,
    this.defaultProfitPercent = 25.0,
    String? startDate,
    this.isConfigured = false,
    this.logoPath = '',
    this.trialStartDate = '',
    this.enabledModules = '',
    this.setupDisabledModules = '',
    this.syncMode = 'offline',
    this.syncServerUrl = '',
    this.syncApiKey = '',
    this.syncBranchId = 1,
    this.syncAutoIntervalMinutes = 5,
    this.lastSyncTimestamp = '',
    this.loginBannerPath = '',
    this.loginSideTitle = '',
    this.loginSideSubtitle = '',
    this.taxNumber = '',
    this.hardwareId = '',
    this.deploymentMode = 'offline_server',
    this.serverHost = '127.0.0.1',
    this.serverPort = 8080,
    this.primaryDbType = 'mysql',
    this.autoStartEmbeddedServer = true,
    this.embeddedServerPort = 3307,
    this.dbHost = 'localhost',
    this.dbPort = 3307,
    this.dbName = 'smartpos',
    this.dbUser = 'root',
    this.dbPassword = '',
    this.industryPresets = '',
    this.receiptPaperSize = '80mm',
    this.receiptHeaderTagline = 'Wholesale & Retail Distributor',
    this.receiptHeaderNote = 'Welcome to our store!',
    this.receiptReturnPolicy =
        'Goods once sold can only be exchanged within 7 days with original receipt.',
    this.showLogoOnReceipt = true,
    this.showBarcodeOnReceipt = true,
    this.showQrOnReceipt = true,
    this.showCustomerBalanceOnReceipt = true,
    this.showTaxBreakdownOnReceipt = true,
    this.showCashierNameOnReceipt = true,
    this.invoicePrintCopies = 1,
    this.multiCurrencyEnabled = true,
    this.exchangeRatesJson = '',
    this.customRatesJson = '',
    this.lastRatesSync = '',
    this.invoiceLayoutDesign = 'detailed',
    this.showBatchOnInvoice = true,
    this.showExpiryOnInvoice = true,
    this.showBrandOnInvoice = true,
    this.showSkuOnInvoice = true,
    this.showWarrantyOnInvoice = true,
    this.showTotalInWords = true,
    this.enablePosSounds = true,
    this.primaryLanguage = 'en',
    this.totalInWordsLanguage = 'en',
    this.enableSecondaryLanguage = false,
    this.secondaryLanguage = 'ur',
    this.invoiceHeading = 'TAX INVOICE',
    this.sessionTimeoutMinutes = 480,
    this.autoPrintReceipt = false,
    this.autoPrintKot = false,
    this.defaultPrinterId,
    this.defaultInvoiceLayoutId,
    this.autoBackupEnabled = false,
    this.backupFrequency = 'daily',
    this.backupIntervalHours = 24,
    this.backupRetentionCount = 10,
    this.lastAutoBackupAt = '',
    this.customBackupDir = '',
    this.touchFriendlyMode = false,
    this.keyboardShortcutsJson = '',
    this.allowOverselling = false,
    this.showPosProductPanel = true,
    this.compactPosProductList = true,
    this.autoFocusBarcodeSearch = true,
    this.confirmBeforeCancelSale = true,
    this.confirmBeforeCashSale = true,
    this.enableCounterTokenQueue = false,
    this.enableBonusSystem = true,
    this.enableVoiceSearch = false,
    this.fiscalComplianceMode = 'none',
    this.fbrPosId = '',
    this.zatcaVatNumber = '',
    this.whatsappCloudToken = '',
    this.whatsappPhoneNumberId = '',
    this.autoSendWhatsAppReceipt = false,
    this.posDefaultPrintFormat = 'thermal',
    this.defaultBarcodeType = 'Code 128 (C128)',
    this.promptWalkinCustomerName = false,
    this.enableCardPayment = false,
    this.enableEasyPaisa = true,
    this.enableJazzCash = true,
    this.enableBankTransfer = true,
    this.enableCreditSale = true,
    this.enableChequePayment = true,
    this.enableTax = true,
    this.taxInclusivePricing = false,
    this.blindRegisterClosing = false,
    this.fiscalLockDate = '',
    this.urduFontFamily = 'system',
    this.secondaryFontScale = 0.82,
    this.uiFontScale = 1.0,
    this.autoUrduKeyboard = false,
    this.printConfigJson = '',
  }) : startDate = (startDate != null && startDate.isNotEmpty)
            ? startDate
            : '01/01/${DateTime.now().year}';

  /// Returns true when tax/GST is enabled in settings.
  bool get isTaxEnabled =>
      enableTax &&
      (defaultTaxRate > 0 ||
          showTaxBreakdownOnReceipt ||
          taxInclusivePricing ||
          fiscalComplianceMode != 'none');

  /// Resolves the bill/invoice heading while stripping "TAX" when tax is disabled.
  String resolveInvoiceHeading([String? layoutHeading]) {
    final raw = (layoutHeading != null && layoutHeading.trim().isNotEmpty)
        ? layoutHeading.trim()
        : invoiceHeading.trim();
    if (!enableTax) {
      if (raw.isEmpty || raw.toLowerCase().contains('tax')) {
        return 'INVOICE';
      }
      return raw;
    }
    return raw.isNotEmpty ? raw : 'TAX INVOICE';
  }

  String get effectiveLoginBanner {
    if (loginBannerPath.trim().isNotEmpty) {
      return loginBannerPath.trim();
    }
    if (isPharmacy) {
      return 'assets/images/medicine_agency_banner.jpg';
    }
    return '';
  }

  /// Secondary language is ONLY allowed when Primary Language is English ('en')
  /// AND Multi-Language is permitted by the active license/module settings.
  bool get isSecondaryLanguageAllowed =>
      (licenseAllowsMultiLanguageProvider?.call() ?? true) &&
      activePrimaryLanguage == 'en';

  /// Effective secondary language check: strictly requires primary to be 'en' and secondary enabled
  bool get hasEffectiveSecondaryLanguage =>
      isSecondaryLanguageAllowed &&
      enableSecondaryLanguage &&
      secondaryLanguage.trim().isNotEmpty &&
      secondaryLanguage.toLowerCase().trim() != 'en';

  /// Active primary language code (e.g. 'en', 'ur', 'fa', 'ar', 'ps')
  /// When the license locks a single language, that licensed language takes precedence.
  String get activePrimaryLanguage {
    final allowsMulti = licenseAllowsMultiLanguageProvider?.call() ?? true;
    if (!allowsMulti) {
      final locked = licensedPrimaryLanguageProvider?.call()?.trim();
      if (locked != null && locked.isNotEmpty) {
        return locked.toLowerCase();
      }
    }
    return primaryLanguage.trim().isNotEmpty
        ? primaryLanguage.toLowerCase().trim()
        : 'en';
  }

  /// Effective secondary language code (null if primary is not 'en' or secondary disabled)
  String? get effectiveSecondaryLanguage => hasEffectiveSecondaryLanguage
      ? secondaryLanguage.toLowerCase().trim()
      : null;

  /// Effective multi-currency check respecting both toggle and active license ceiling.
  bool get isMultiCurrencyActive =>
      multiCurrencyEnabled && isModuleEnabled(moduleMultiCurrency);

  bool get isHybridSync => syncMode == 'hybrid';
  bool get isOnlineOnly => syncMode == 'online';
  bool get isOfflineOnly => syncMode == 'offline' || syncMode.isEmpty;
  bool get hasOnlineSync => isHybridSync || isOnlineOnly;

  bool get isMySql => primaryDbType.toLowerCase() == 'mysql';
  bool get isPostgreSql => primaryDbType.toLowerCase() == 'postgresql';
  bool get isSqlitePrimary => primaryDbType.toLowerCase() == 'sqlite';

  bool get isPharmacy =>
      businessType == 'pharmacy' || isModuleEnabled(presetPharmacy);
  bool get isSolarOrElectronics =>
      businessType == 'solar' ||
      businessType == 'electronics' ||
      businessType == 'mobile';
  bool get isGeneral =>
      businessType == 'general' ||
      businessType == 'general_store' ||
      businessType == 'kiryana';
  bool get isSupermarket => businessType == 'supermarket';
  bool get isClothing =>
      businessType == 'clothing' || businessType == 'garments';
  bool get isWholesale => businessType == 'wholesale';
  bool get isRestaurant =>
      businessType == 'restaurant' || businessType == 'cafe';
  bool get isRepair => businessType == 'repair' || businessType == 'service';
  bool get isHotel => businessType == 'hotel';
  bool get isGym => businessType == 'gym';
  bool get isManufacturing => businessType == 'manufacturing';
  bool get isWooCommerce => businessType == 'woocommerce';
  bool get isHrm => businessType == 'hrm';
  bool get isAccountingCrm => businessType == 'accounting_crm';
  bool get isFruitWholesale => businessType == 'fruit_wholesale';
  bool get isPoultry => businessType == 'poultry';
  bool get isDairy => businessType == 'dairy_milk' || businessType == 'dairy';
  bool get isTyres =>
      businessType == 'tyres_battery' || businessType == 'tyres';
  bool get isHardware =>
      businessType == 'hardware_tools' || businessType == 'hardware';
  bool get isAutoParts => businessType == 'auto_parts';
  bool get isMeat => businessType == 'meat_butchery' || businessType == 'meat';
  bool get isFabrics =>
      businessType == 'fabrics_textile' || businessType == 'fabrics';
  bool get isLubricants =>
      businessType == 'lubricants_oil' || businessType == 'lubricants';
  bool get isSanitaryTiles =>
      businessType == 'sanitary_tiles' || businessType == 'sanitary';
  bool get isUniversal =>
      businessType == 'universal' || businessType == 'all_in_one';
  bool get isCustomOther =>
      businessType == 'custom_other' ||
      businessType == 'other' ||
      businessType == 'custom';

  // Industry Preset Identifiers (Strictly 1 Active At A Time)
  static const String presetPharmacy = 'pharmacy';
  static const String presetRetailSuperStore = 'retail_supermarket';
  static const String presetMobileElectronics = 'mobile_electronics';
  static const String presetSolarHardware = 'solar_hardware';
  static const String presetRestaurantCafe = 'restaurant_cafe';

  bool get isRetailEnabled =>
      !isPharmacy &&
      !isRestaurant &&
      !isSolarOrElectronics &&
      (isModuleEnabled(presetRetailSuperStore) || isSupermarket || isGeneral);

  bool get isMobileElectronicsEnabled =>
      !isPharmacy &&
      !isRestaurant &&
      (isModuleEnabled(presetMobileElectronics) ||
          businessType == 'mobile' ||
          businessType == 'electronics');

  bool get isSolarHardwareEnabled =>
      !isPharmacy &&
      !isRestaurant &&
      (isModuleEnabled(presetSolarHardware) || businessType == 'solar');

  bool get isRestaurantEnabled =>
      !isPharmacy &&
      !isSolarOrElectronics &&
      (isModuleEnabled(presetRestaurantCafe) ||
          isModuleEnabled(moduleRestaurant) ||
          isRestaurant);

  bool get isBatchExpiryEnabled =>
      isPharmacy || isModuleEnabled(moduleBatchExpiry);
  bool get isVariationsEnabled =>
      isClothing || isModuleEnabled(moduleVariations);
  bool get isWarrantyEnabled =>
      isSolarOrElectronics || isModuleEnabled('warranty');
  bool get isImeiSerialEnabled =>
      isMobileElectronicsEnabled || isModuleEnabled('imei_serial');

  bool get isPrimaryServer =>
      deploymentMode == 'offline_server' ||
      deploymentMode == 'cloud_hybrid' ||
      deploymentMode.isEmpty;
  bool get isLanSecondaryTerminal => deploymentMode == 'lan_secondary';
  bool get isHybridPrimary => deploymentMode == 'cloud_hybrid';

  String get businessTypeDisplayName {
    switch (businessType.toLowerCase()) {
      case 'general_store':
      case 'kiryana':
        return 'General Store / Kiryana';
      case 'supermarket':
        return 'Supermarket / Departmental Store';
      case 'garments':
      case 'clothing':
        return 'Apparel & Garments / Shoes / Boutique';
      case 'mobile':
      case 'electronics':
        return 'Mobile & Electronics Shop';
      case 'solar':
        return 'Solar & Inverter Systems';
      case 'wholesale':
        return 'Wholesale & Distribution';
      case 'pharmacy':
        return 'Pharmacy / Medical Store';
      case 'restaurant':
      case 'cafe':
        return 'Restaurant / Cafe';
      case 'repair':
      case 'service':
        return 'Repairing Shop / Service Center';
      case 'hotel':
        return 'Hotel Management';
      case 'gym':
        return 'Gym / Fitness Center';
      case 'manufacturing':
        return 'Manufacturing / Production';
      case 'woocommerce':
        return 'Online Store / WooCommerce';
      case 'hrm':
        return 'HR & Employee Management';
      case 'accounting_crm':
        return 'Accounting & CRM';
      case 'fruit_wholesale':
        return 'Fruit & Sabzi Wholesale / Mandi';
      case 'poultry':
        return 'Poultry Farm & Trading';
      case 'dairy_milk':
      case 'dairy':
        return 'Dairy, Milk & Eggs';
      case 'tyres_battery':
      case 'tyres':
        return 'Tyre Shop, Rims & Battery';
      case 'hardware_tools':
      case 'hardware':
        return 'Hardware, Tools & Paint';
      case 'auto_parts':
        return 'Auto Spare Parts';
      case 'meat_butchery':
      case 'meat':
        return 'Meat, Butchery & Poultry';
      case 'fabrics_textile':
      case 'fabrics':
        return 'Fabrics & Cloth (Meter / Gazz)';
      case 'lubricants_oil':
      case 'lubricants':
        return 'Mobile Oil & Lubricants';
      case 'sanitary_tiles':
      case 'sanitary':
        return 'Sanitary, Tiles & Bath';
      case 'universal':
        return 'Universal Business (Wholesale & Retail)';
      case 'custom_other':
      case 'other':
      case 'custom':
        return 'Other / Custom Business';
      case 'general':
      default:
        return 'General Retail / Supermarket / Wholesale';
    }
  }

  // ==================== MODULAR ENGINE & FEATURE TOGGLES ====================
  static const String moduleRestaurant = 'restaurant';
  static const String moduleRepair = 'repair';
  static const String moduleHotel = 'hotel';
  static const String moduleGym = 'gym';
  static const String moduleManufacturing = 'manufacturing';
  static const String moduleWooCommerce = 'woocommerce';
  static const String moduleHrm = 'hrm';
  static const String moduleAccountingCrm = 'accounting_crm';
  static const String moduleFruitMandi = 'fruit_mandi';
  static const String modulePoultry = 'poultry';

  static const String moduleVariations = 'variations';
  static const String moduleBatchExpiry = 'batch_expiry';
  static const String moduleStockTransfers = 'stock_transfers';
  static const String moduleStockAudit = 'stock_audit';
  static const String moduleExpenses = 'expenses';
  static const String moduleReturns = 'returns';
  static const String moduleFiscalClosing = 'fiscal_closing';

  // Commercial / SaaS Add-on Feature Modules (toggleable at installation & upgradable by license tier)
  static const String moduleMessaging = 'messaging'; // SMS & WhatsApp alerts
  static const String moduleCloudSync =
      'cloud_sync'; // Cloud Hybrid & Android Sync
  static const String moduleCloudBackup =
      'cloud_backup'; // Encrypted Cloud Backup
  static const String moduleFiscalTax =
      'fiscal_tax'; // FBR / ZATCA Tax Compliance
  static const String moduleMultiCurrency =
      'multi_currency'; // Multi-Currency FX
  static const String moduleMultiLanguage =
      'multi_language'; // Multi-Language & Bilingual Secondary UI
  static const String moduleWholesaleTools =
      'wholesale_tools'; // Orders, Price Groups, Discount Rules, Commission Agents
  static const String modulePrintLabels =
      'print_labels'; // Barcode Labels & Excel Import
  static const String moduleReporting =
      'advanced_reports'; // Detailed Financial & Profit Reports
  static const String moduleLanMultiPc =
      'lan_counter'; // Multi-Counter LAN Server Access

  /// Hook registered by [QulopService] so active license ceilings restrict unpaid commercial features.
  static bool Function(String moduleKey)? licenseFeatureGate;

  /// Hook registered by [QulopService] to check whether the active license allows Multi-Language.
  static bool Function()? licenseAllowsMultiLanguageProvider;

  /// Hook registered by [QulopService] to resolve a license-locked primary language.
  static String? Function()? licensedPrimaryLanguageProvider;

  /// Returns true if [moduleKey] is permitted by the active license (or unrestricted when no gate is installed).
  static bool isLicenseFeaturePermitted(String moduleKey) {
    if (licenseFeatureGate == null) return true;
    return licenseFeatureGate!(moduleKey.trim().toLowerCase());
  }

  /// Canonical list of all commercial feature modules that can be dropped/upgraded per client package.
  static const List<String> commercialFeatureKeys = [
    moduleExpenses,
    moduleReturns,
    modulePrintLabels,
    moduleWholesaleTools,
    moduleVariations,
    moduleStockTransfers,
    moduleStockAudit,
    moduleFiscalClosing,
    moduleAccountingCrm,
    moduleHrm,
    moduleMessaging,
    moduleFiscalTax,
    moduleMultiCurrency,
    moduleMultiLanguage,
    moduleLanMultiPc,
    moduleCloudSync,
    moduleCloudBackup,
    moduleWooCommerce,
    moduleReporting,
  ];

  /// Default active modules list tailored specifically for each business type
  static List<String> defaultModulesForBusinessType(String type) {
    final base = <String>[
      moduleExpenses,
      moduleReturns,
      moduleStockTransfers,
      moduleStockAudit,
      moduleMessaging,
      moduleWholesaleTools,
      modulePrintLabels,
      moduleReporting,
      moduleLanMultiPc,
      moduleMultiCurrency,
      moduleMultiLanguage,
      moduleFiscalTax,
      moduleCloudSync,
      moduleCloudBackup,
    ];

    switch (type.toLowerCase()) {
      case 'universal':
      case 'all_in_one':
      case 'custom_other':
      case 'other':
      case 'custom':
      case 'wholesale':
        // Universal & Unlisted custom businesses get ALL operational modules unlocked with zero restrictions!
        return [
          ...base,
          moduleVariations,
          moduleBatchExpiry,
          moduleAccountingCrm,
          moduleHrm,
          moduleFiscalClosing,
          presetRetailSuperStore,
        ];
      case 'restaurant':
      case 'cafe':
        return [
          ...base,
          moduleRestaurant,
          moduleManufacturing,
          moduleBatchExpiry,
          moduleHrm,
          presetRestaurantCafe,
        ];
      case 'repair':
      case 'service':
        return [...base, moduleRepair];
      case 'hotel':
        return [...base, moduleHotel, moduleHrm, moduleAccountingCrm];
      case 'gym':
        return [...base, moduleGym, moduleHrm];
      case 'manufacturing':
        return [
          ...base,
          moduleManufacturing,
          moduleAccountingCrm,
          moduleVariations
        ];
      case 'woocommerce':
        return [...base, moduleWooCommerce, moduleVariations];
      case 'hrm':
        return [...base, moduleHrm, moduleAccountingCrm];
      case 'accounting_crm':
        return [...base, moduleAccountingCrm];
      case 'fruit_wholesale':
        return [...base, moduleFruitMandi, moduleAccountingCrm];
      case 'poultry':
        return [...base, modulePoultry, moduleAccountingCrm];
      case 'dairy_milk':
      case 'dairy':
      case 'meat_butchery':
      case 'meat':
        return [
          ...base,
          moduleBatchExpiry,
          moduleVariations,
          presetRetailSuperStore
        ];
      case 'fabrics_textile':
      case 'fabrics':
        return [...base, moduleVariations, presetRetailSuperStore];
      case 'lubricants_oil':
      case 'lubricants':
        return [
          ...base,
          moduleVariations,
          moduleBatchExpiry,
          presetRetailSuperStore
        ];
      case 'tyres_battery':
      case 'tyres':
      case 'auto_parts':
      case 'hardware_tools':
      case 'hardware':
      case 'sanitary_tiles':
      case 'sanitary':
        return [...base, moduleVariations, presetRetailSuperStore];
      case 'pharmacy':
        return [...base, moduleBatchExpiry, presetPharmacy];
      case 'mobile':
      case 'electronics':
        return [
          ...base,
          moduleRepair,
          moduleVariations,
          presetMobileElectronics
        ];
      case 'solar':
        return [...base, moduleVariations, presetSolarHardware];
      case 'clothing':
      case 'garments':
        return [...base, moduleVariations];
      case 'supermarket':
        return [
          ...base,
          moduleVariations,
          moduleBatchExpiry,
          presetRetailSuperStore
        ];
      case 'general_store':
      case 'kiryana':
      case 'general':
      default:
        return [...base, presetRetailSuperStore];
    }
  }

  /// Evaluates active modules as a Set.
  /// Includes enabledModules, industryPresets, and falls back to defaultModulesForBusinessType if empty.
  Set<String> get activeModules {
    final modules = <String>{};
    if (enabledModules.trim().isNotEmpty) {
      modules.addAll(enabledModules
          .split(',')
          .map((s) => s.trim().toLowerCase())
          .where((s) => s.isNotEmpty));
    } else {
      modules.addAll(defaultModulesForBusinessType(businessType));
    }
    if (industryPresets.trim().isNotEmpty) {
      modules.addAll(industryPresets
          .split(',')
          .map((s) => s.trim().toLowerCase())
          .where((s) => s.isNotEmpty));
    }
    return modules;
  }

  Set<String> get setupDisabledModuleSet {
    if (setupDisabledModules.trim().isEmpty) return const {};
    return setupDisabledModules
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toSet();
  }

  /// Returns true if the installer explicitly disabled this module during Setup Wizard.
  bool isModuleDisabledAtInstallation(String moduleKey) =>
      setupDisabledModuleSet.contains(moduleKey.trim().toLowerCase());

  /// Checks if a specific feature or industry module is enabled.
  /// Once configured, competing vertical business modules and modules disabled
  /// during installation cannot be enabled, and unpaid commercial modules blocked
  /// by the active license remain disabled.
  bool isModuleEnabled(String moduleKey) {
    final key = moduleKey.trim().toLowerCase();
    if (isConfigured && !isModuleAllowedForInstalledBusiness(key)) {
      return false;
    }
    if (isConfigured && isModuleDisabledAtInstallation(key)) {
      return false;
    }
    if (licenseFeatureGate != null && !licenseFeatureGate!(key)) {
      return false;
    }
    return activeModules.contains(key);
  }

  /// Checks whether a Business Modules Hub entry is openable for the installed business.
  bool isHubBusinessAllowed(String hubId) {
    final id = hubId.trim().toLowerCase();
    if (!isConfigured) return true;
    const utilityModules = {'hrm', 'accounting_crm', 'woocommerce'};
    if (utilityModules.contains(id)) return true;
    final b = businessType.toLowerCase();
    switch (id) {
      case 'general_store':
        return isGeneral || isUniversal || isCustomOther;
      case 'supermarket':
        return isSupermarket || isUniversal || isCustomOther;
      case 'garments':
      case 'clothing':
        return isClothing || isUniversal || isCustomOther;
      case 'electronics':
      case 'mobile':
        return isSolarOrElectronics;
      case 'wholesale':
        return isWholesale || isUniversal || isCustomOther;
      case 'pharmacy':
        return isPharmacy;
      case 'restaurant':
        return isRestaurant;
      case 'repair':
        return isRepair || isModuleAllowedForInstalledBusiness(moduleRepair);
      case 'hotel':
        return isHotel;
      case 'gym':
        return isGym;
      case 'manufacturing':
        return isManufacturing ||
            isModuleAllowedForInstalledBusiness(moduleManufacturing);
      case 'fruit_wholesale':
        return isFruitWholesale;
      case 'poultry':
        return isPoultry;
      default:
        return b == id;
    }
  }

  /// Exclusive vertical business identifiers: only ONE installed business vertical is permitted.
  static const Set<String> exclusiveIndustryKeys = {
    presetPharmacy,
    presetRetailSuperStore,
    presetMobileElectronics,
    presetSolarHardware,
    presetRestaurantCafe,
    moduleRestaurant,
    moduleHotel,
    moduleGym,
    moduleFruitMandi,
    modulePoultry,
    moduleManufacturing,
    moduleRepair,
  };

  /// Canonical single preset tag locked to [businessType].
  String get lockedIndustryPreset {
    switch (businessType.toLowerCase()) {
      case 'pharmacy':
        return presetPharmacy;
      case 'mobile':
      case 'electronics':
        return presetMobileElectronics;
      case 'solar':
        return presetSolarHardware;
      case 'restaurant':
      case 'cafe':
        return presetRestaurantCafe;
      default:
        return presetRetailSuperStore;
    }
  }

  /// Returns true only if [moduleKey] is an operational feature OR belongs to the installed [businessType].
  bool isModuleAllowedForInstalledBusiness(String moduleKey) {
    final key = moduleKey.trim().toLowerCase();
    if (!exclusiveIndustryKeys.contains(key)) return true;
    final allowedDefaults = defaultModulesForBusinessType(businessType)
        .map((e) => e.toLowerCase())
        .toSet();
    if (allowedDefaults.contains(key)) return true;
    if (key == lockedIndustryPreset.toLowerCase()) return true;
    return false;
  }

  /// Filters out any exclusive industry modules that do not belong to the installed [businessType].
  String enforceSingleBusinessModules(String rawModulesCsv) {
    final requested = rawModulesCsv
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .where(isModuleAllowedForInstalledBusiness)
        .where((m) => !isModuleDisabledAtInstallation(m))
        .toSet();
    // Ensure the installed business's own vertical module/preset remains active.
    final requiredDefaults = defaultModulesForBusinessType(businessType)
        .map((e) => e.toLowerCase())
        .where(exclusiveIndustryKeys.contains);
    requested.addAll(requiredDefaults);
    return requested.join(',');
  }

  /// Returns true if at least one specialized industry module is enabled
  bool get hasAnyIndustryModuleEnabled {
    const industryKeys = [
      moduleRestaurant,
      moduleRepair,
      moduleHotel,
      moduleGym,
      moduleManufacturing,
      moduleWooCommerce,
      moduleHrm,
      moduleAccountingCrm,
      moduleFruitMandi,
      modulePoultry,
      presetMobileElectronics,
      presetSolarHardware,
      presetRestaurantCafe,
    ];
    return industryKeys.any((key) => isModuleEnabled(key));
  }

  BusinessSettings copyWith({
    int? id,
    String? businessName,
    String? branchName,
    String? currencySymbol,
    String? currencyCode,
    double? defaultTaxRate,
    String? phone,
    String? email,
    String? address,
    String? invoicePrefix,
    String? receiptFooter,
    String? purchaseKey,
    String? businessType,
    String? drugLicenseNo,
    String? dlWarrantor,
    String? timeZone,
    String? currencyPlacement,
    String? financialYearStartMonth,
    String? stockAccountingMethod,
    int? transactionEditDays,
    String? dateFormat,
    String? timeFormat,
    int? currencyPrecision,
    int? quantityPrecision,
    double? defaultProfitPercent,
    String? startDate,
    bool? isConfigured,
    String? logoPath,
    String? trialStartDate,
    String? enabledModules,
    String? setupDisabledModules,
    String? syncMode,
    String? syncServerUrl,
    String? syncApiKey,
    int? syncBranchId,
    int? syncAutoIntervalMinutes,
    String? lastSyncTimestamp,
    String? loginBannerPath,
    String? loginSideTitle,
    String? loginSideSubtitle,
    String? taxNumber,
    String? hardwareId,
    String? deploymentMode,
    String? serverHost,
    int? serverPort,
    String? dbHost,
    int? dbPort,
    String? dbName,
    String? dbUser,
    String? dbPassword,
    String? industryPresets,
    String? primaryDbType,
    bool? autoStartEmbeddedServer,
    int? embeddedServerPort,
    String? receiptPaperSize,
    String? receiptHeaderTagline,
    String? receiptHeaderNote,
    String? receiptReturnPolicy,
    bool? showLogoOnReceipt,
    bool? showBarcodeOnReceipt,
    bool? showQrOnReceipt,
    bool? showCustomerBalanceOnReceipt,
    bool? showTaxBreakdownOnReceipt,
    bool? showCashierNameOnReceipt,
    int? invoicePrintCopies,
    bool? multiCurrencyEnabled,
    String? exchangeRatesJson,
    String? customRatesJson,
    String? lastRatesSync,
    String? invoiceLayoutDesign,
    bool? showBatchOnInvoice,
    bool? showExpiryOnInvoice,
    bool? showBrandOnInvoice,
    bool? showSkuOnInvoice,
    bool? showWarrantyOnInvoice,
    bool? showTotalInWords,
    bool? enablePosSounds,
    String? primaryLanguage,
    String? totalInWordsLanguage,
    bool? enableSecondaryLanguage,
    String? secondaryLanguage,
    String? invoiceHeading,
    int? sessionTimeoutMinutes,
    bool? autoPrintReceipt,
    bool? autoPrintKot,
    int? defaultPrinterId,
    int? defaultInvoiceLayoutId,
    bool? autoBackupEnabled,
    String? backupFrequency,
    int? backupIntervalHours,
    int? backupRetentionCount,
    String? lastAutoBackupAt,
    String? customBackupDir,
    bool? touchFriendlyMode,
    String? keyboardShortcutsJson,
    bool? allowOverselling,
    bool? showPosProductPanel,
    bool? compactPosProductList,
    bool? autoFocusBarcodeSearch,
    bool? confirmBeforeCancelSale,
    bool? confirmBeforeCashSale,
    bool? enableCounterTokenQueue,
    bool? enableBonusSystem,
    bool? enableVoiceSearch,
    String? fiscalComplianceMode,
    String? fbrPosId,
    String? zatcaVatNumber,
    String? whatsappCloudToken,
    String? whatsappPhoneNumberId,
    bool? autoSendWhatsAppReceipt,
    String? posDefaultPrintFormat,
    String? defaultBarcodeType,
    bool? promptWalkinCustomerName,
    bool? enableCardPayment,
    bool? enableEasyPaisa,
    bool? enableJazzCash,
    bool? enableBankTransfer,
    bool? enableCreditSale,
    bool? enableChequePayment,
    bool? enableTax,
    bool? taxInclusivePricing,
    bool? blindRegisterClosing,
    String? fiscalLockDate,
    String? urduFontFamily,
    double? secondaryFontScale,
    double? uiFontScale,
    bool? autoUrduKeyboard,
    String? printConfigJson,
  }) {
    return BusinessSettings(
      id: id ?? this.id,
      businessName: businessName ?? this.businessName,
      branchName: branchName ?? this.branchName,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      currencyCode: currencyCode ?? this.currencyCode,
      defaultTaxRate: defaultTaxRate ?? this.defaultTaxRate,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      address: address ?? this.address,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      receiptFooter: receiptFooter ?? this.receiptFooter,
      purchaseKey: purchaseKey ?? this.purchaseKey,
      businessType: businessType ?? this.businessType,
      drugLicenseNo: drugLicenseNo ?? this.drugLicenseNo,
      dlWarrantor: dlWarrantor ?? this.dlWarrantor,
      timeZone: timeZone ?? this.timeZone,
      currencyPlacement: currencyPlacement ?? this.currencyPlacement,
      financialYearStartMonth:
          financialYearStartMonth ?? this.financialYearStartMonth,
      stockAccountingMethod:
          stockAccountingMethod ?? this.stockAccountingMethod,
      transactionEditDays: transactionEditDays ?? this.transactionEditDays,
      dateFormat: dateFormat ?? this.dateFormat,
      timeFormat: timeFormat ?? this.timeFormat,
      currencyPrecision: currencyPrecision ?? this.currencyPrecision,
      quantityPrecision: quantityPrecision ?? this.quantityPrecision,
      defaultProfitPercent: defaultProfitPercent ?? this.defaultProfitPercent,
      startDate: startDate ?? this.startDate,
      isConfigured: isConfigured ?? this.isConfigured,
      logoPath: logoPath ?? this.logoPath,
      trialStartDate: trialStartDate ?? this.trialStartDate,
      enabledModules: enabledModules ?? this.enabledModules,
      setupDisabledModules: setupDisabledModules ?? this.setupDisabledModules,
      syncMode: syncMode ?? this.syncMode,
      syncServerUrl: syncServerUrl ?? this.syncServerUrl,
      syncApiKey: syncApiKey ?? this.syncApiKey,
      syncBranchId: syncBranchId ?? this.syncBranchId,
      syncAutoIntervalMinutes:
          syncAutoIntervalMinutes ?? this.syncAutoIntervalMinutes,
      lastSyncTimestamp: lastSyncTimestamp ?? this.lastSyncTimestamp,
      loginBannerPath: loginBannerPath ?? this.loginBannerPath,
      loginSideTitle: loginSideTitle ?? this.loginSideTitle,
      loginSideSubtitle: loginSideSubtitle ?? this.loginSideSubtitle,
      taxNumber: taxNumber ?? this.taxNumber,
      hardwareId: hardwareId ?? this.hardwareId,
      deploymentMode: deploymentMode ?? this.deploymentMode,
      serverHost: serverHost ?? this.serverHost,
      serverPort: serverPort ?? this.serverPort,
      primaryDbType: primaryDbType ?? this.primaryDbType,
      autoStartEmbeddedServer:
          autoStartEmbeddedServer ?? this.autoStartEmbeddedServer,
      embeddedServerPort: embeddedServerPort ?? this.embeddedServerPort,
      dbHost: dbHost ?? this.dbHost,
      dbPort: dbPort ?? this.dbPort,
      dbName: dbName ?? this.dbName,
      dbUser: dbUser ?? this.dbUser,
      dbPassword: dbPassword ?? this.dbPassword,
      industryPresets: industryPresets ?? this.industryPresets,
      receiptPaperSize: receiptPaperSize ?? this.receiptPaperSize,
      receiptHeaderTagline: receiptHeaderTagline ?? this.receiptHeaderTagline,
      receiptHeaderNote: receiptHeaderNote ?? this.receiptHeaderNote,
      receiptReturnPolicy: receiptReturnPolicy ?? this.receiptReturnPolicy,
      showLogoOnReceipt: showLogoOnReceipt ?? this.showLogoOnReceipt,
      showBarcodeOnReceipt: showBarcodeOnReceipt ?? this.showBarcodeOnReceipt,
      showQrOnReceipt: showQrOnReceipt ?? this.showQrOnReceipt,
      showCustomerBalanceOnReceipt:
          showCustomerBalanceOnReceipt ?? this.showCustomerBalanceOnReceipt,
      showTaxBreakdownOnReceipt:
          showTaxBreakdownOnReceipt ?? this.showTaxBreakdownOnReceipt,
      showCashierNameOnReceipt:
          showCashierNameOnReceipt ?? this.showCashierNameOnReceipt,
      invoicePrintCopies: invoicePrintCopies ?? this.invoicePrintCopies,
      multiCurrencyEnabled: multiCurrencyEnabled ?? this.multiCurrencyEnabled,
      exchangeRatesJson: exchangeRatesJson ?? this.exchangeRatesJson,
      customRatesJson: customRatesJson ?? this.customRatesJson,
      lastRatesSync: lastRatesSync ?? this.lastRatesSync,
      invoiceLayoutDesign: invoiceLayoutDesign ?? this.invoiceLayoutDesign,
      showBatchOnInvoice: showBatchOnInvoice ?? this.showBatchOnInvoice,
      showExpiryOnInvoice: showExpiryOnInvoice ?? this.showExpiryOnInvoice,
      showBrandOnInvoice: showBrandOnInvoice ?? this.showBrandOnInvoice,
      showSkuOnInvoice: showSkuOnInvoice ?? this.showSkuOnInvoice,
      showWarrantyOnInvoice:
          showWarrantyOnInvoice ?? this.showWarrantyOnInvoice,
      showTotalInWords: showTotalInWords ?? this.showTotalInWords,
      enablePosSounds: enablePosSounds ?? this.enablePosSounds,
      primaryLanguage: primaryLanguage ?? this.primaryLanguage,
      totalInWordsLanguage: totalInWordsLanguage ?? this.totalInWordsLanguage,
      enableSecondaryLanguage:
          enableSecondaryLanguage ?? this.enableSecondaryLanguage,
      secondaryLanguage: secondaryLanguage ?? this.secondaryLanguage,
      invoiceHeading: invoiceHeading ?? this.invoiceHeading,
      sessionTimeoutMinutes:
          sessionTimeoutMinutes ?? this.sessionTimeoutMinutes,
      autoPrintReceipt: autoPrintReceipt ?? this.autoPrintReceipt,
      autoPrintKot: autoPrintKot ?? this.autoPrintKot,
      defaultPrinterId: defaultPrinterId ?? this.defaultPrinterId,
      defaultInvoiceLayoutId:
          defaultInvoiceLayoutId ?? this.defaultInvoiceLayoutId,
      autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
      backupFrequency: backupFrequency ?? this.backupFrequency,
      backupIntervalHours: backupIntervalHours ?? this.backupIntervalHours,
      backupRetentionCount: backupRetentionCount ?? this.backupRetentionCount,
      lastAutoBackupAt: lastAutoBackupAt ?? this.lastAutoBackupAt,
      customBackupDir: customBackupDir ?? this.customBackupDir,
      touchFriendlyMode: touchFriendlyMode ?? this.touchFriendlyMode,
      keyboardShortcutsJson:
          keyboardShortcutsJson ?? this.keyboardShortcutsJson,
      allowOverselling: allowOverselling ?? this.allowOverselling,
      showPosProductPanel: showPosProductPanel ?? this.showPosProductPanel,
      compactPosProductList:
          compactPosProductList ?? this.compactPosProductList,
      autoFocusBarcodeSearch:
          autoFocusBarcodeSearch ?? this.autoFocusBarcodeSearch,
      confirmBeforeCancelSale:
          confirmBeforeCancelSale ?? this.confirmBeforeCancelSale,
      confirmBeforeCashSale:
          confirmBeforeCashSale ?? this.confirmBeforeCashSale,
      enableCounterTokenQueue:
          enableCounterTokenQueue ?? this.enableCounterTokenQueue,
      enableBonusSystem: enableBonusSystem ?? this.enableBonusSystem,
      enableVoiceSearch: enableVoiceSearch ?? this.enableVoiceSearch,
      fiscalComplianceMode: fiscalComplianceMode ?? this.fiscalComplianceMode,
      fbrPosId: fbrPosId ?? this.fbrPosId,
      zatcaVatNumber: zatcaVatNumber ?? this.zatcaVatNumber,
      whatsappCloudToken: whatsappCloudToken ?? this.whatsappCloudToken,
      whatsappPhoneNumberId:
          whatsappPhoneNumberId ?? this.whatsappPhoneNumberId,
      autoSendWhatsAppReceipt:
          autoSendWhatsAppReceipt ?? this.autoSendWhatsAppReceipt,
      posDefaultPrintFormat:
          posDefaultPrintFormat ?? this.posDefaultPrintFormat,
      defaultBarcodeType: defaultBarcodeType ?? this.defaultBarcodeType,
      promptWalkinCustomerName:
          promptWalkinCustomerName ?? this.promptWalkinCustomerName,
      enableCardPayment: enableCardPayment ?? this.enableCardPayment,
      enableEasyPaisa: enableEasyPaisa ?? this.enableEasyPaisa,
      enableJazzCash: enableJazzCash ?? this.enableJazzCash,
      enableBankTransfer: enableBankTransfer ?? this.enableBankTransfer,
      enableCreditSale: enableCreditSale ?? this.enableCreditSale,
      enableChequePayment: enableChequePayment ?? this.enableChequePayment,
      enableTax: enableTax ?? this.enableTax,
      taxInclusivePricing: taxInclusivePricing ?? this.taxInclusivePricing,
      blindRegisterClosing: blindRegisterClosing ?? this.blindRegisterClosing,
      fiscalLockDate: fiscalLockDate ?? this.fiscalLockDate,
      urduFontFamily: urduFontFamily ?? this.urduFontFamily,
      secondaryFontScale: secondaryFontScale ?? this.secondaryFontScale,
      uiFontScale:
          (uiFontScale ?? this.uiFontScale).clamp(0.75, 1.35).toDouble(),
      autoUrduKeyboard: autoUrduKeyboard ?? this.autoUrduKeyboard,
      printConfigJson: printConfigJson ?? this.printConfigJson,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_name': businessName,
        'branch_name': branchName,
        'currency_symbol': currencySymbol,
        'currency_code': currencyCode,
        'default_tax_rate': defaultTaxRate,
        'phone': phone,
        'email': email,
        'address': address,
        'invoice_prefix': invoicePrefix,
        'receipt_footer': receiptFooter,
        'purchase_key': purchaseKey,
        'business_type': businessType,
        'drug_license_no': drugLicenseNo,
        'dl_warrantor': dlWarrantor,
        'time_zone': timeZone,
        'currency_placement': currencyPlacement,
        'financial_year_start_month': financialYearStartMonth,
        'stock_accounting_method': stockAccountingMethod,
        'transaction_edit_days': transactionEditDays,
        'date_format': dateFormat,
        'time_format': timeFormat,
        'currency_precision': currencyPrecision,
        'quantity_precision': quantityPrecision,
        'default_profit_percent': defaultProfitPercent,
        'start_date': startDate,
        'is_configured': isConfigured ? 1 : 0,
        'logo_path': logoPath,
        'trial_start_date': trialStartDate,
        'enabled_modules': enabledModules,
        'setup_disabled_modules': setupDisabledModules,
        'sync_mode': syncMode,
        'sync_server_url': syncServerUrl,
        'sync_api_key': syncApiKey,
        'sync_branch_id': syncBranchId,
        'sync_auto_interval_minutes': syncAutoIntervalMinutes,
        'last_sync_timestamp': lastSyncTimestamp,
        'login_banner_path': loginBannerPath,
        'login_side_title': loginSideTitle,
        'login_side_subtitle': loginSideSubtitle,
        'tax_number': taxNumber,
        'hardware_id': hardwareId,
        'deployment_mode': deploymentMode,
        'server_host': serverHost,
        'server_port': serverPort,
        'primary_db_type': primaryDbType,
        'auto_start_embedded_server': autoStartEmbeddedServer ? 1 : 0,
        'embedded_server_port': embeddedServerPort,
        'db_host': dbHost,
        'db_port': dbPort,
        'db_name': dbName,
        'db_user': dbUser,
        'db_password': dbPassword,
        'industry_presets': industryPresets,
        'receipt_paper_size': receiptPaperSize,
        'receipt_header_tagline': receiptHeaderTagline,
        'receipt_header_note': receiptHeaderNote,
        'receipt_return_policy': receiptReturnPolicy,
        'show_logo_on_receipt': showLogoOnReceipt ? 1 : 0,
        'show_barcode_on_receipt': showBarcodeOnReceipt ? 1 : 0,
        'show_qr_on_receipt': showQrOnReceipt ? 1 : 0,
        'show_customer_balance_on_receipt':
            showCustomerBalanceOnReceipt ? 1 : 0,
        'show_tax_breakdown_on_receipt': showTaxBreakdownOnReceipt ? 1 : 0,
        'show_cashier_name_on_receipt': showCashierNameOnReceipt ? 1 : 0,
        'invoice_print_copies': invoicePrintCopies,
        'multi_currency_enabled': multiCurrencyEnabled ? 1 : 0,
        'exchange_rates_json': exchangeRatesJson,
        'custom_rates_json': customRatesJson,
        'last_rates_sync': lastRatesSync,
        'invoice_layout_design': invoiceLayoutDesign,
        'show_batch_on_invoice': showBatchOnInvoice ? 1 : 0,
        'show_expiry_on_invoice': showExpiryOnInvoice ? 1 : 0,
        'show_brand_on_invoice': showBrandOnInvoice ? 1 : 0,
        'show_sku_on_invoice': showSkuOnInvoice ? 1 : 0,
        'show_warranty_on_invoice': showWarrantyOnInvoice ? 1 : 0,
        'show_total_in_words': showTotalInWords ? 1 : 0,
        'enable_pos_sounds': enablePosSounds ? 1 : 0,
        'primary_language': primaryLanguage,
        'total_in_words_language': totalInWordsLanguage,
        'enable_secondary_language': enableSecondaryLanguage ? 1 : 0,
        'secondary_language': secondaryLanguage,
        'invoice_heading': invoiceHeading,
        'session_timeout_minutes': sessionTimeoutMinutes,
        'auto_print_receipt': autoPrintReceipt ? 1 : 0,
        'auto_print_kot': autoPrintKot ? 1 : 0,
        'default_printer_id': defaultPrinterId,
        'default_invoice_layout_id': defaultInvoiceLayoutId,
        'auto_backup_enabled': autoBackupEnabled ? 1 : 0,
        'backup_frequency': backupFrequency,
        'backup_interval_hours': backupIntervalHours,
        'backup_retention_count': backupRetentionCount,
        'last_auto_backup_at': lastAutoBackupAt,
        'custom_backup_dir': customBackupDir,
        'touch_friendly_mode': touchFriendlyMode ? 1 : 0,
        'keyboard_shortcuts_json': keyboardShortcutsJson,
        'allow_overselling': allowOverselling ? 1 : 0,
        'show_pos_product_panel': showPosProductPanel ? 1 : 0,
        'compact_pos_product_list': compactPosProductList ? 1 : 0,
        'auto_focus_barcode_search': autoFocusBarcodeSearch ? 1 : 0,
        'confirm_before_cancel_sale': confirmBeforeCancelSale ? 1 : 0,
        'confirm_before_cash_sale': confirmBeforeCashSale ? 1 : 0,
        'enable_counter_token_queue': enableCounterTokenQueue ? 1 : 0,
        'enable_bonus_system': enableBonusSystem ? 1 : 0,
        'enable_voice_search': enableVoiceSearch ? 1 : 0,
        'fiscal_compliance_mode': fiscalComplianceMode,
        'fbr_pos_id': fbrPosId,
        'zatca_vat_number': zatcaVatNumber,
        'whatsapp_cloud_token': whatsappCloudToken,
        'whatsapp_phone_number_id': whatsappPhoneNumberId,
        'auto_send_whatsapp_receipt': autoSendWhatsAppReceipt ? 1 : 0,
        'pos_default_print_format': posDefaultPrintFormat,
        'default_barcode_type': defaultBarcodeType,
        'prompt_walkin_customer_name': promptWalkinCustomerName ? 1 : 0,
        'enable_card_payment': enableCardPayment ? 1 : 0,
        'enable_easypaisa': enableEasyPaisa ? 1 : 0,
        'enable_jazzcash': enableJazzCash ? 1 : 0,
        'enable_bank_transfer': enableBankTransfer ? 1 : 0,
        'enable_credit_sale': enableCreditSale ? 1 : 0,
        'enable_cheque_payment': enableChequePayment ? 1 : 0,
        'enable_tax': enableTax ? 1 : 0,
        'tax_inclusive_pricing': taxInclusivePricing ? 1 : 0,
        'blind_register_closing': blindRegisterClosing ? 1 : 0,
        'fiscal_lock_date': fiscalLockDate,
        'urdu_font_family': urduFontFamily,
        'secondary_font_scale': secondaryFontScale,
        'ui_font_scale': uiFontScale,
        'auto_urdu_keyboard': autoUrduKeyboard ? 1 : 0,
        'print_config_json': printConfigJson,
      };

  factory BusinessSettings.fromMap(Map<String, dynamic> map) =>
      BusinessSettings(
        id: modelAsInt(map['id'], 1),
        businessName: modelAsString(map['business_name'], 'Smart POS System'),
        branchName: modelAsString(map['branch_name'], 'Main Branch HQ'),
        currencySymbol: modelAsString(map['currency_symbol'], 'Rs'),
        currencyCode: modelAsString(map['currency_code'], 'PKR'),
        defaultTaxRate: modelAsDouble(map['default_tax_rate'], 5.0),
        phone: modelAsString(map['phone']),
        email: modelAsString(map['email']),
        address: modelAsString(map['address']),
        invoicePrefix: modelAsString(map['invoice_prefix'], 'INV-'),
        receiptFooter: modelAsString(map['receipt_footer']),
        purchaseKey: modelAsString(map['purchase_key']),
        businessType: modelAsString(map['business_type'], 'general'),
        drugLicenseNo: modelAsString(map['drug_license_no']),
        dlWarrantor: modelAsString(map['dl_warrantor']),
        timeZone: modelAsString(map['time_zone'], 'Asia/Karachi'),
        currencyPlacement: modelAsString(map['currency_placement'], 'before'),
        financialYearStartMonth:
            modelAsString(map['financial_year_start_month'], 'January'),
        stockAccountingMethod:
            modelAsString(map['stock_accounting_method'], 'FIFO'),
        transactionEditDays: modelAsInt(map['transaction_edit_days'], 30),
        dateFormat: modelAsString(map['date_format'], 'dd/mm/yyyy'),
        timeFormat: modelAsString(map['time_format'], '12 Hour'),
        currencyPrecision: modelAsInt(map['currency_precision'], 2),
        quantityPrecision: modelAsInt(map['quantity_precision'], 2),
        defaultProfitPercent:
            modelAsDouble(map['default_profit_percent'], 25.0),
        startDate:
            modelAsString(map['start_date'], '01/01/${DateTime.now().year}'),
        isConfigured: modelAsBool(map['is_configured'], false),
        logoPath: modelAsString(map['logo_path']),
        trialStartDate: modelAsString(map['trial_start_date']),
        enabledModules: modelAsString(map['enabled_modules']),
        setupDisabledModules: modelAsString(map['setup_disabled_modules']),
        syncMode: modelAsString(map['sync_mode'], 'offline'),
        syncServerUrl: modelAsString(map['sync_server_url']),
        syncApiKey: modelAsString(map['sync_api_key']),
        syncBranchId: modelAsInt(map['sync_branch_id'], 1),
        syncAutoIntervalMinutes:
            modelAsInt(map['sync_auto_interval_minutes'], 5),
        lastSyncTimestamp: modelAsString(map['last_sync_timestamp']),
        loginBannerPath: modelAsString(map['login_banner_path']),
        loginSideTitle: modelAsString(map['login_side_title']),
        loginSideSubtitle: modelAsString(map['login_side_subtitle']),
        taxNumber: modelAsString(map['tax_number']),
        hardwareId: modelAsString(map['hardware_id']),
        deploymentMode: modelAsString(map['deployment_mode'], 'offline_server'),
        serverHost: modelAsString(map['server_host'], '127.0.0.1'),
        serverPort: modelAsInt(map['server_port'], 8080),
        primaryDbType: modelAsString(map['primary_db_type'], 'mysql'),
        autoStartEmbeddedServer:
            modelAsBool(map['auto_start_embedded_server'], true),
        embeddedServerPort: modelAsInt(map['embedded_server_port'], 3307),
        dbHost: modelAsString(map['db_host'], 'localhost'),
        dbPort: modelAsInt(map['db_port'], 3307),
        dbName: modelAsString(map['db_name'], 'smartpos'),
        dbUser: modelAsString(map['db_user'], 'root'),
        dbPassword: modelAsString(map['db_password']),
        industryPresets:
            modelAsString(map['industry_presets'], 'retail_supermarket'),
        receiptPaperSize: modelAsString(map['receipt_paper_size'], '80mm'),
        receiptHeaderTagline: modelAsString(
            map['receipt_header_tagline'], 'Wholesale & Retail Distributor'),
        receiptHeaderNote:
            modelAsString(map['receipt_header_note'], 'Welcome to our store!'),
        receiptReturnPolicy: modelAsString(map['receipt_return_policy'],
            'Goods once sold can only be exchanged within 7 days with original receipt.'),
        showLogoOnReceipt: modelAsBool(map['show_logo_on_receipt'], true),
        showBarcodeOnReceipt: modelAsBool(map['show_barcode_on_receipt'], true),
        showQrOnReceipt: modelAsBool(map['show_qr_on_receipt'], true),
        showCustomerBalanceOnReceipt:
            modelAsBool(map['show_customer_balance_on_receipt'], true),
        showTaxBreakdownOnReceipt:
            modelAsBool(map['show_tax_breakdown_on_receipt'], true),
        showCashierNameOnReceipt:
            modelAsBool(map['show_cashier_name_on_receipt'], true),
        invoicePrintCopies: modelAsInt(map['invoice_print_copies'], 1),
        multiCurrencyEnabled: modelAsBool(map['multi_currency_enabled'], true),
        exchangeRatesJson: modelAsString(map['exchange_rates_json']),
        customRatesJson: modelAsString(map['custom_rates_json']),
        lastRatesSync: modelAsString(map['last_rates_sync']),
        invoiceLayoutDesign:
            modelAsString(map['invoice_layout_design'], 'detailed'),
        showBatchOnInvoice: modelAsBool(map['show_batch_on_invoice'], true),
        showExpiryOnInvoice: modelAsBool(map['show_expiry_on_invoice'], true),
        showBrandOnInvoice: modelAsBool(map['show_brand_on_invoice'], true),
        showSkuOnInvoice: modelAsBool(map['show_sku_on_invoice'], true),
        showWarrantyOnInvoice:
            modelAsBool(map['show_warranty_on_invoice'], true),
        showTotalInWords: modelAsBool(map['show_total_in_words'], true),
        enablePosSounds: modelAsBool(map['enable_pos_sounds'], true),
        primaryLanguage: modelAsString(map['primary_language'], 'en'),
        totalInWordsLanguage: modelAsString(
          map['total_in_words_language'],
          modelAsString(map['primary_language'], 'en'),
        ),
        enableSecondaryLanguage:
            modelAsBool(map['enable_secondary_language'], false),
        secondaryLanguage: modelAsString(map['secondary_language'], 'ur'),
        invoiceHeading: modelAsString(map['invoice_heading'], 'TAX INVOICE'),
        sessionTimeoutMinutes: modelAsInt(map['session_timeout_minutes'], 480),
        autoPrintReceipt: modelAsBool(map['auto_print_receipt'], false),
        autoPrintKot: modelAsBool(map['auto_print_kot'], false),
        defaultPrinterId: map['default_printer_id'] as int?,
        defaultInvoiceLayoutId: map['default_invoice_layout_id'] as int?,
        autoBackupEnabled: modelAsBool(map['auto_backup_enabled'], false),
        backupFrequency: modelAsString(map['backup_frequency'], 'daily'),
        backupIntervalHours: modelAsInt(map['backup_interval_hours'], 24),
        backupRetentionCount: modelAsInt(map['backup_retention_count'], 10),
        lastAutoBackupAt: modelAsString(map['last_auto_backup_at']),
        customBackupDir: modelAsString(map['custom_backup_dir']),
        touchFriendlyMode: modelAsBool(map['touch_friendly_mode'], false),
        keyboardShortcutsJson: modelAsString(map['keyboard_shortcuts_json']),
        allowOverselling: modelAsBool(map['allow_overselling'], false),
        showPosProductPanel: modelAsBool(map['show_pos_product_panel'], true),
        compactPosProductList:
            modelAsBool(map['compact_pos_product_list'], true),
        autoFocusBarcodeSearch:
            modelAsBool(map['auto_focus_barcode_search'], true),
        confirmBeforeCancelSale:
            modelAsBool(map['confirm_before_cancel_sale'], true),
        confirmBeforeCashSale:
            modelAsBool(map['confirm_before_cash_sale'], true),
        enableCounterTokenQueue:
            modelAsBool(map['enable_counter_token_queue'], false),
        enableBonusSystem: modelAsBool(map['enable_bonus_system'], true),
        enableVoiceSearch: modelAsBool(map['enable_voice_search'], false),
        fiscalComplianceMode:
            modelAsString(map['fiscal_compliance_mode'], 'none'),
        fbrPosId: modelAsString(map['fbr_pos_id']),
        zatcaVatNumber: modelAsString(map['zatca_vat_number']),
        whatsappCloudToken: modelAsString(map['whatsapp_cloud_token']),
        whatsappPhoneNumberId: modelAsString(map['whatsapp_phone_number_id']),
        autoSendWhatsAppReceipt:
            modelAsBool(map['auto_send_whatsapp_receipt'], false),
        posDefaultPrintFormat:
            modelAsString(map['pos_default_print_format'], 'thermal'),
        defaultBarcodeType:
            modelAsString(map['default_barcode_type'], 'Code 128 (C128)'),
        promptWalkinCustomerName:
            modelAsBool(map['prompt_walkin_customer_name'], false),
        enableCardPayment: modelAsBool(map['enable_card_payment'], false),
        enableEasyPaisa: modelAsBool(map['enable_easypaisa'], true),
        enableJazzCash: modelAsBool(map['enable_jazzcash'], true),
        enableBankTransfer: modelAsBool(map['enable_bank_transfer'], true),
        enableCreditSale: modelAsBool(map['enable_credit_sale'], true),
        enableChequePayment: modelAsBool(map['enable_cheque_payment'], true),
        enableTax: modelAsBool(map['enable_tax'], true),
        taxInclusivePricing: modelAsBool(map['tax_inclusive_pricing'], false),
        blindRegisterClosing: modelAsBool(map['blind_register_closing'], false),
        fiscalLockDate: modelAsString(map['fiscal_lock_date']),
        urduFontFamily: modelAsString(map['urdu_font_family'], 'system'),
        secondaryFontScale:
            modelAsDouble(map['secondary_font_scale'], 0.82).clamp(0.65, 1.0),
        uiFontScale: modelAsDouble(map['ui_font_scale'], 1.0)
            .clamp(0.75, 1.35)
            .toDouble(),
        autoUrduKeyboard: modelAsBool(map['auto_urdu_keyboard'], false),
        printConfigJson: modelAsString(map['print_config_json']),
      );

  /// Formats [amount] honoring [currencyPrecision] (`0..4`) and [currencyPlacement] (`before`/`after`).
  String formatCurrency(double amount, {String? currencyOverride}) {
    final sym = currencyOverride ?? currencySymbol;
    final prec = currencyPrecision.clamp(0, 4);
    final pattern = prec == 0 ? '#,##0' : '#,##0.${'0' * prec}';
    final fmt = NumberFormat(pattern, 'en_US').format(amount.abs());
    final sign = amount < 0 ? '-' : '';
    if (sym.isEmpty) return '$sign$fmt';
    if (currencyPlacement.trim().toLowerCase() == 'after') {
      return '$sign$fmt ${sym.trim()}';
    }
    return '$sign$sym$fmt';
  }

  /// Formats [dt] according to [dateFormat] (`dd/mm/yyyy`, `mm/dd/yyyy`, `yyyy-mm-dd`).
  String formatDate(DateTime dt) {
    switch (dateFormat.trim().toLowerCase()) {
      case 'mm/dd/yyyy':
        return DateFormat('MM/dd/yyyy').format(dt);
      case 'yyyy-mm-dd':
        return DateFormat('yyyy-MM-dd').format(dt);
      case 'dd-mm-yyyy':
        return DateFormat('dd-MM-yyyy').format(dt);
      case 'dd/mm/yyyy':
      default:
        return DateFormat('dd/MM/yyyy').format(dt);
    }
  }

  /// Formats time of [dt] according to [timeFormat] (`12 Hour` or `24 Hour`).
  String formatTime(DateTime dt) {
    final is24 = timeFormat.trim().toLowerCase().startsWith('24');
    return DateFormat(is24 ? 'HH:mm' : 'hh:mm a').format(dt);
  }

  /// Formats date and time of [dt] honoring both [dateFormat] and [timeFormat].
  String formatDateTime(DateTime dt) => '${formatDate(dt)} ${formatTime(dt)}';

  /// Parses a stored SQLite/ISO timestamp string (e.g. `2026-11-30 10:48:12`)
  /// and formats it using [dateFormat] and [timeFormat].
  /// Returns `raw` unchanged if parsing fails.
  String formatStoredDateTime(String raw, {bool multiline = false}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return raw;
    final dt = DateTime.tryParse(trimmed.replaceFirst(' ', 'T'));
    if (dt == null) return raw;
    if (trimmed.contains(':')) {
      return multiline
          ? '${formatDate(dt)}\n${formatTime(dt)}'
          : formatDateTime(dt);
    }
    return formatDate(dt);
  }

  /// Resolves the start date of the active fiscal year from [financialYearStartMonth].
  DateTime fiscalYearStartDate({DateTime? referenceDate}) {
    final ref = referenceDate ?? DateTime.now();
    const months = <String, int>{
      'january': 1,
      'february': 2,
      'march': 3,
      'april': 4,
      'may': 5,
      'june': 6,
      'july': 7,
      'august': 8,
      'september': 9,
      'october': 10,
      'november': 11,
      'december': 12,
    };
    final startMonth =
        months[financialYearStartMonth.trim().toLowerCase()] ?? 1;
    final fyYear = ref.month >= startMonth ? ref.year : ref.year - 1;
    return DateTime(fyYear, startMonth, 1);
  }
}

/// Canonical feature toggle registry matching UltimatePOS & SmartPOS modular SaaS tiers
class ModuleRegistry {
  ModuleRegistry._();

  static const String corePos = 'core_pos';
  static const String accounting = BusinessSettings.moduleAccountingCrm;
  static const String restaurant = BusinessSettings.moduleRestaurant;
  static const String pharmacy = BusinessSettings.moduleBatchExpiry;
  static const String repair = BusinessSettings.moduleRepair;
  static const String hotel = BusinessSettings.moduleHotel;
  static const String gym = BusinessSettings.moduleGym;
  static const String manufacturing = BusinessSettings.moduleManufacturing;
  static const String hrm = BusinessSettings.moduleHrm;
  static const String variations = BusinessSettings.moduleVariations;
  static const String stockTransfers = BusinessSettings.moduleStockTransfers;
  static const String returns = BusinessSettings.moduleReturns;
  static const String expenses = BusinessSettings.moduleExpenses;
  static const String stockAudit = BusinessSettings.moduleStockAudit;
  static const String fiscalClosing = BusinessSettings.moduleFiscalClosing;
  static const String wooCommerce = BusinessSettings.moduleWooCommerce;
  static const String fruitMandi = BusinessSettings.moduleFruitMandi;
  static const String poultry = BusinessSettings.modulePoultry;
  static const String cloudSync = BusinessSettings.moduleCloudSync;
  static const String lanMultiCounter = BusinessSettings.moduleLanMultiPc;
  static const String messaging = BusinessSettings.moduleMessaging;
  static const String cloudBackup = BusinessSettings.moduleCloudBackup;
  static const String fiscalTax = BusinessSettings.moduleFiscalTax;
  static const String multiCurrency = BusinessSettings.moduleMultiCurrency;
  static const String multiLanguage = BusinessSettings.moduleMultiLanguage;
  static const String wholesaleTools = BusinessSettings.moduleWholesaleTools;
  static const String printLabels = BusinessSettings.modulePrintLabels;
  static const String advancedReports = BusinessSettings.moduleReporting;

  static const List<String> allModules = [
    corePos,
    accounting,
    restaurant,
    pharmacy,
    repair,
    hotel,
    gym,
    manufacturing,
    hrm,
    variations,
    stockTransfers,
    returns,
    expenses,
    stockAudit,
    fiscalClosing,
    wooCommerce,
    fruitMandi,
    poultry,
    cloudSync,
    lanMultiCounter,
    messaging,
    cloudBackup,
    fiscalTax,
    multiCurrency,
    multiLanguage,
    wholesaleTools,
    printLabels,
    advancedReports,
  ];

  // ==========================================
  // DYNAMIC MODULAR SAAS TIER PRESETS
  // ==========================================
  static const starterRetailTier = SaasTierPreset(
    id: 'starter_retail',
    name: 'Starter Retail / Grocery Tier',
    subtitle: 'Core POS, Stock, Purchases & Khata (Minimalist & Ultra-Fast)',
    pricePerMonth: 'Rs 2,500 / month',
    industryPreset: BusinessSettings.presetRetailSuperStore,
    modules: [
      corePos,
      returns,
      expenses,
      stockTransfers,
      stockAudit,
    ],
  );

  static const pharmacyHealthTier = SaasTierPreset(
    id: 'pharmacy_health',
    name: 'Pharmacy & Healthcare Tier',
    subtitle: 'Batch & Expiry (FEFO), Drug Act Form 2A & Strip Pricing',
    pricePerMonth: 'Rs 5,000 / month',
    industryPreset: BusinessSettings.presetPharmacy,
    modules: [
      corePos,
      pharmacy,
      returns,
      expenses,
      stockTransfers,
      stockAudit,
    ],
  );

  static const restaurantCafeTier = SaasTierPreset(
    id: 'restaurant_cafe',
    name: 'Restaurant & Cafe Tier',
    subtitle: 'Table Layout, Live KDS Screen, KOT Printing & Modifiers',
    pricePerMonth: 'Rs 5,000 / month',
    industryPreset: BusinessSettings.presetRestaurantCafe,
    modules: [
      corePos,
      restaurant,
      hrm,
      returns,
      expenses,
    ],
  );

  static const serviceRepairTier = SaasTierPreset(
    id: 'service_repair',
    name: 'Service & Repair Center Tier',
    subtitle: 'Device Job Sheets, Spare Parts Inventory & Defect Checklists',
    pricePerMonth: 'Rs 5,000 / month',
    industryPreset: BusinessSettings.presetMobileElectronics,
    modules: [
      corePos,
      repair,
      variations,
      returns,
      expenses,
      stockTransfers,
    ],
  );

  static const enterpriseSuperstoreTier = SaasTierPreset(
    id: 'enterprise_superstore',
    name: 'Enterprise Superstore Tier',
    subtitle:
        'All Modules + Multi-Counter LAN Socket + Double-Entry Accounting + HRM',
    pricePerMonth: 'Rs 10,000 / month',
    industryPreset: BusinessSettings.presetRetailSuperStore,
    modules: [
      corePos,
      accounting,
      restaurant,
      pharmacy,
      repair,
      hotel,
      gym,
      manufacturing,
      hrm,
      variations,
      stockTransfers,
      returns,
      expenses,
      stockAudit,
      fiscalClosing,
      cloudSync,
      lanMultiCounter,
    ],
  );

  static const List<SaasTierPreset> tierPresets = [
    starterRetailTier,
    pharmacyHealthTier,
    restaurantCafeTier,
    serviceRepairTier,
    enterpriseSuperstoreTier,
  ];
}

extension BusinessSettingsPrintConfigExt on BusinessSettings {
  PrintDocumentConfig get printConfig =>
      PrintDocumentConfig.fromJson(printConfigJson);
}

/// Dynamic SaaS Tier Preset definition for commercial monetization and modular feature packaging
class SaasTierPreset {
  final String id;
  final String name;
  final String subtitle;
  final String pricePerMonth;
  final String industryPreset;
  final List<String> modules;

  const SaasTierPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.pricePerMonth,
    required this.industryPreset,
    required this.modules,
  });
}
