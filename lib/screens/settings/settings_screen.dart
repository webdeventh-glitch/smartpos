import 'dart:io';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import '../../models/models.dart';
import '../../navigation/app_routes.dart';
import '../../services/app_logger.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/theme_service.dart';
import '../../services/regional_data_service.dart';
import '../../services/currency_rate_service.dart';
import '../../services/pos_sound_service.dart';
import '../../services/qulop_service.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/barcode_type_badge.dart';
import '../../widgets/smart_menu_dropdown.dart';
import 'components/ai_settings_tab.dart';
import 'components/bill_customization_tab.dart';
import 'components/database_purge_tab.dart';
import 'components/invoice_schemes_tab.dart';
import 'components/license_management_tab.dart';
import 'components/locations_tab.dart';
import 'components/receipt_settings_controller.dart';
import 'components/software_update_backup_tab.dart';
import 'components/tax_rates_tab.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class SettingsScreen extends StatefulWidget {
  final BusinessSettings settings;
  final Function(BusinessSettings) onSettingsUpdated;

  const SettingsScreen(
      {super.key, required this.settings, required this.onSettingsUpdated});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _bizNameCtrl;
  late TextEditingController _branchCtrl;
  late TextEditingController _currencySymCtrl;
  late TextEditingController _currencyCodeCtrl;
  late TextEditingController _taxCtrl;
  bool _enableTax = true;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _footerCtrl;
  late TextEditingController _drugLicenseCtrl;
  late TextEditingController _dlWarrantorCtrl;
  late TextEditingController _startDateCtrl;
  late TextEditingController _defaultProfitPercentCtrl;
  late TextEditingController _transactionEditDaysCtrl;
  late TextEditingController _currencyPrecisionCtrl;
  late TextEditingController _quantityPrecisionCtrl;
  late TextEditingController _taxNumberCtrl;
  late TextEditingController _fiscalLockDateCtrl;
  bool _taxInclusivePricing = false;
  bool _blindRegisterClosing = false;
  late final bool _showDbMaintenanceTab;

  String _businessType = 'universal';
  String _currencyPlacement = 'before';
  String _timeZone = 'Asia/Karachi';
  String? _logoPath;
  bool _isPickingLogo = false;
  String _financialYearStartMonth = 'January';
  String _stockAccountingMethod = 'FIFO';
  String _dateFormat = 'dd/mm/yyyy';
  String _timeFormat = '12 Hour';
  int _sessionTimeoutMinutes = 480;
  bool _touchFriendlyMode = false;
  bool _showPosProductPanel = true;
  bool _compactPosProductList = true;
  bool _autoFocusBarcodeSearch = true;
  bool _confirmBeforeCancelSale = true;
  bool _confirmBeforeCashSale = true;
  bool _enableCounterTokenQueue = false;
  bool _enableBonusSystem = true;
  bool _enableVoiceSearch = false;
  bool _allowOverselling = false;
  bool _autoPrintReceipt = false;
  bool _autoPrintKot = false;
  String _posDefaultPrintFormat = 'thermal';
  String _defaultBarcodeType = BarcodeTypeBadge.code128;
  bool _promptWalkinCustomerName = false;
  bool _enableCardPayment = false;
  bool _enableEasyPaisa = true;
  bool _enableJazzCash = true;
  bool _enableBankTransfer = true;
  bool _enableCreditSale = true;
  bool _enableChequePayment = true;

  List<BusinessLocation> _locations = [];
  List<TaxRate> _taxRates = [];
  List<TaxGroup> _taxGroups = [];
  List<InvoiceScheme> _schemes = [];
  int _currencyClearVersion = 0;
  bool _isLoading = false;
  bool _isSaving = false;

  late ReceiptSettingsController _receiptCtrl;

  // Multi-Currency & Live Exchange Rates State
  bool _multiCurrencyEnabled = true;
  List<CurrencyRate> _ratesList = [];
  bool _isSyncingRates = false;
  String _lastRatesSync = '';
  CurrencyInfo? _selectedCurrencyInfo;

  @override
  void initState() {
    super.initState();
    final currentUser = AuthService.currentUser;
    _showDbMaintenanceTab =
        currentUser == null || currentUser.isSuperAdmin || currentUser.isAdmin;
    _tabController =
        TabController(length: _showDbMaintenanceTab ? 9 : 8, vsync: this);
    final s = widget.settings;
    _bizNameCtrl = TextEditingController(text: s.businessName);
    _branchCtrl = TextEditingController(text: s.branchName);
    _currencySymCtrl = TextEditingController(text: s.currencySymbol);
    _currencyCodeCtrl = TextEditingController(text: s.currencyCode);
    _taxCtrl = TextEditingController(text: s.defaultTaxRate.toString());
    _enableTax = s.enableTax;
    _phoneCtrl = TextEditingController(text: s.phone);
    _emailCtrl = TextEditingController(text: s.email);
    _addressCtrl = TextEditingController(text: s.address);
    _footerCtrl = TextEditingController(text: s.receiptFooter);
    _businessType = s.businessType.isNotEmpty ? s.businessType : 'universal';
    _drugLicenseCtrl = TextEditingController(text: s.drugLicenseNo);
    _dlWarrantorCtrl = TextEditingController(text: s.dlWarrantor);
    _startDateCtrl = TextEditingController(text: s.startDate);
    _defaultProfitPercentCtrl =
        TextEditingController(text: s.defaultProfitPercent.toString());
    _transactionEditDaysCtrl =
        TextEditingController(text: s.transactionEditDays.toString());
    _currencyPrecisionCtrl =
        TextEditingController(text: s.currencyPrecision.toString());
    _quantityPrecisionCtrl =
        TextEditingController(text: s.quantityPrecision.toString());
    _taxNumberCtrl = TextEditingController(text: s.taxNumber);
    _fiscalLockDateCtrl = TextEditingController(text: s.fiscalLockDate);
    _taxInclusivePricing = s.taxInclusivePricing;
    _blindRegisterClosing = s.blindRegisterClosing;
    _currencyPlacement = s.currencyPlacement;
    _timeZone = s.timeZone;
    _logoPath = s.logoPath;
    _financialYearStartMonth = s.financialYearStartMonth;
    _stockAccountingMethod = s.stockAccountingMethod;
    _dateFormat = s.dateFormat;
    _timeFormat = s.timeFormat;
    _sessionTimeoutMinutes = s.sessionTimeoutMinutes;
    _touchFriendlyMode = s.touchFriendlyMode;
    _showPosProductPanel = s.showPosProductPanel;
    _compactPosProductList = s.compactPosProductList;
    _autoFocusBarcodeSearch = s.autoFocusBarcodeSearch;
    _confirmBeforeCancelSale = s.confirmBeforeCancelSale;
    _confirmBeforeCashSale = s.confirmBeforeCashSale;
    _enableCounterTokenQueue = s.enableCounterTokenQueue;
    _enableBonusSystem = s.enableBonusSystem;
    _enableVoiceSearch = s.enableVoiceSearch;
    _allowOverselling = s.allowOverselling;
    _autoPrintReceipt = s.autoPrintReceipt;
    _autoPrintKot = s.autoPrintKot;
    _posDefaultPrintFormat = s.posDefaultPrintFormat;
    _defaultBarcodeType = BarcodeTypeBadge.normalize(s.defaultBarcodeType);
    _promptWalkinCustomerName = s.promptWalkinCustomerName;
    _enableCardPayment = s.enableCardPayment;
    _enableEasyPaisa = s.enableEasyPaisa;
    _enableJazzCash = s.enableJazzCash;
    _enableBankTransfer = s.enableBankTransfer;
    _enableCreditSale = s.enableCreditSale;
    _enableChequePayment = s.enableChequePayment;

    _receiptCtrl = ReceiptSettingsController(s);

    _multiCurrencyEnabled = s.multiCurrencyEnabled;
    _lastRatesSync = s.lastRatesSync;
    _ratesList =
        CurrencyRateService.parseRatesJson(s.exchangeRatesJson, s.currencyCode);
    _selectedCurrencyInfo = RegionalDataService.findCurrency(s.currencyCode) ??
        RegionalDataService.findCurrency('PKR');

    _loadSubData();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      final s = widget.settings;
      _bizNameCtrl.text = s.businessName;
      _branchCtrl.text = s.branchName;
      _currencySymCtrl.text = s.currencySymbol;
      _currencyCodeCtrl.text = s.currencyCode;
      _taxCtrl.text = s.defaultTaxRate.toString();
      _enableTax = s.enableTax;
      _phoneCtrl.text = s.phone;
      _emailCtrl.text = s.email;
      _addressCtrl.text = s.address;
      _footerCtrl.text = s.receiptFooter;
      _businessType = s.businessType.isNotEmpty ? s.businessType : 'universal';
      _drugLicenseCtrl.text = s.drugLicenseNo;
      _dlWarrantorCtrl.text = s.dlWarrantor;
      _startDateCtrl.text = s.startDate;
      _defaultProfitPercentCtrl.text = s.defaultProfitPercent.toString();
      _transactionEditDaysCtrl.text = s.transactionEditDays.toString();
      _currencyPrecisionCtrl.text = s.currencyPrecision.toString();
      _quantityPrecisionCtrl.text = s.quantityPrecision.toString();
      _currencyPlacement = s.currencyPlacement;
      _timeZone = s.timeZone;
      _logoPath = s.logoPath;
      _financialYearStartMonth = s.financialYearStartMonth;
      _stockAccountingMethod = s.stockAccountingMethod;
      _dateFormat = s.dateFormat;
      _timeFormat = s.timeFormat;

      _receiptCtrl.syncFrom(s);
      _sessionTimeoutMinutes = s.sessionTimeoutMinutes;
      _touchFriendlyMode = s.touchFriendlyMode;
      _showPosProductPanel = s.showPosProductPanel;
      _compactPosProductList = s.compactPosProductList;
      _autoFocusBarcodeSearch = s.autoFocusBarcodeSearch;
      _confirmBeforeCancelSale = s.confirmBeforeCancelSale;
      _confirmBeforeCashSale = s.confirmBeforeCashSale;
      _enableCounterTokenQueue = s.enableCounterTokenQueue;
      _enableBonusSystem = s.enableBonusSystem;
      _enableVoiceSearch = s.enableVoiceSearch;
      _allowOverselling = s.allowOverselling;
      _autoPrintReceipt = s.autoPrintReceipt;
      _autoPrintKot = s.autoPrintKot;
      _posDefaultPrintFormat = s.posDefaultPrintFormat;
      _defaultBarcodeType = BarcodeTypeBadge.normalize(s.defaultBarcodeType);
      _promptWalkinCustomerName = s.promptWalkinCustomerName;
      _enableCardPayment = s.enableCardPayment;
      _enableEasyPaisa = s.enableEasyPaisa;
      _enableJazzCash = s.enableJazzCash;
      _enableBankTransfer = s.enableBankTransfer;
      _enableCreditSale = s.enableCreditSale;
      _enableChequePayment = s.enableChequePayment;
      _taxNumberCtrl.text = s.taxNumber;
      _fiscalLockDateCtrl.text = s.fiscalLockDate;
      _taxInclusivePricing = s.taxInclusivePricing;
      _blindRegisterClosing = s.blindRegisterClosing;
      _multiCurrencyEnabled = s.multiCurrencyEnabled;
      _lastRatesSync = s.lastRatesSync;
      _ratesList = CurrencyRateService.parseRatesJson(
          s.exchangeRatesJson, s.currencyCode);
      _selectedCurrencyInfo =
          RegionalDataService.findCurrency(s.currencyCode) ??
              RegionalDataService.findCurrency('PKR');
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _bizNameCtrl.dispose();
    _branchCtrl.dispose();
    _currencySymCtrl.dispose();
    _currencyCodeCtrl.dispose();
    _taxCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _footerCtrl.dispose();
    _drugLicenseCtrl.dispose();
    _dlWarrantorCtrl.dispose();
    _startDateCtrl.dispose();
    _defaultProfitPercentCtrl.dispose();
    _transactionEditDaysCtrl.dispose();
    _currencyPrecisionCtrl.dispose();
    _quantityPrecisionCtrl.dispose();
    _taxNumberCtrl.dispose();
    _fiscalLockDateCtrl.dispose();
    _receiptCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSubData() async {
    setState(() => _isLoading = true);
    final db = await DatabaseService.initialize();
    final locs = await db.getBusinessLocations();
    final taxes = await db.getTaxRates();
    final taxGroups = await db.getTaxGroups();
    final scs = await db.getInvoiceSchemes();
    if (mounted) {
      setState(() {
        _locations = locs;
        _taxRates = taxes;
        _taxGroups = taxGroups;
        _schemes = scs;
        _isLoading = false;
      });
    }
  }

  String _getBusinessTypeName(String type) {
    switch (type.toLowerCase()) {
      case 'general_store':
      case 'kiryana':
        return '1. General Store / Kiryana';
      case 'supermarket':
        return '2. Supermarket / Departmental Store';
      case 'clothing':
      case 'garments':
        return '3. Garments / Shoes / Boutique';
      case 'mobile':
      case 'electronics':
        return '4. Mobile & Electronics Shop';
      case 'wholesale':
        return '5. Wholesale & Distribution';
      case 'pharmacy':
        return '6. Pharmacy / Medical Store';
      case 'restaurant':
      case 'cafe':
        return '7. Restaurant / Cafe';
      case 'repair':
      case 'service':
        return '8. Repairing Shop / Service Center';
      case 'hotel':
        return '9. Hotel Management';
      case 'gym':
        return '10. Gym / Fitness Center';
      case 'manufacturing':
        return '11. Manufacturing / Production';
      case 'woocommerce':
        return '12. Online Store / WooCommerce';
      case 'hrm':
        return '13. HR & Employee Management';
      case 'accounting_crm':
        return '14. Accounting & CRM';
      case 'fruit_wholesale':
        return '15. Fruit Wholesale / Mandi Arhat';
      case 'poultry':
        return '16. Poultry Farm & Trading';
      case 'solar':
        return 'Solar & Inverter Systems';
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

  void _openSwitchBusinessProfileDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.lock_rounded, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(PosLocalization.tr('Business Model Locked',
                  settings: widget.settings)),
            ),
          ],
        ),
        content: Text(
          PosLocalization.trParams(
            'Your active business model is "{business}". To ensure accounting accuracy and prevent corruption of unit conversion formulas, stock deductions, and customer/supplier khata ledgers, the business model is permanently locked upon initial installation.',
            {'business': _getBusinessTypeName(_businessType)},
            settings: widget.settings,
          ),
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: Text(
                PosLocalization.tr('Understood', settings: widget.settings)),
          ),
        ],
      ),
    );
  }

  bool _isModuleLicensed(String moduleKey) {
    final lic = QulopService.qulopNotifier.value;
    if (lic == null) return true;
    return lic.isFeatureLicensed(moduleKey);
  }

  BusinessSettings _buildFullSettingsSnapshot() {
    final allowTax = _isModuleLicensed(BusinessSettings.moduleFiscalTax);
    final allowMultiCurrency =
        _isModuleLicensed(BusinessSettings.moduleMultiCurrency);
    final effectiveTax = allowTax && _enableTax;
    final effectiveMultiCurrency = allowMultiCurrency && _multiCurrencyEnabled;

    final syncedModules = Set<String>.from(widget.settings.activeModules);
    if (effectiveTax) {
      syncedModules.add(BusinessSettings.moduleFiscalTax);
    } else {
      syncedModules.remove(BusinessSettings.moduleFiscalTax);
    }
    if (effectiveMultiCurrency) {
      syncedModules.add(BusinessSettings.moduleMultiCurrency);
    } else {
      syncedModules.remove(BusinessSettings.moduleMultiCurrency);
    }
    final baseSnapshot = _receiptCtrl.applyTo(widget.settings.copyWith(
      enabledModules: syncedModules.join(','),
      businessName: InputValidators.toTitleCase(_bizNameCtrl.text),
      branchName: InputValidators.toTitleCase(_branchCtrl.text),
      currencySymbol: _currencySymCtrl.text.trim(),
      currencyCode: _currencyCodeCtrl.text.trim(),
      enableTax: effectiveTax,
      defaultTaxRate: effectiveTax
          ? (double.tryParse(_taxCtrl.text.trim()) ?? 5.0)
              .clamp(0.0, 100.0)
              .toDouble()
          : 0.0,
      showTaxBreakdownOnReceipt:
          effectiveTax ? _receiptCtrl.showTaxBreakdownOnReceipt : false,
      taxInclusivePricing: effectiveTax ? _taxInclusivePricing : false,
      blindRegisterClosing: _blindRegisterClosing,
      taxNumber: _taxNumberCtrl.text.trim(),
      fiscalLockDate: _fiscalLockDateCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      address: _addressCtrl.text.trim(),
      receiptFooter: _footerCtrl.text.trim(),
      // Preserve verified license key; license changes must go through _activatePurchaseKey()
      purchaseKey: widget.settings.purchaseKey,
      businessType: _businessType,
      drugLicenseNo: _drugLicenseCtrl.text.trim(),
      dlWarrantor: _dlWarrantorCtrl.text.trim(),
      timeZone: _timeZone,
      currencyPlacement: _currencyPlacement,
      financialYearStartMonth: _financialYearStartMonth,
      stockAccountingMethod: _stockAccountingMethod,
      transactionEditDays:
          (int.tryParse(_transactionEditDaysCtrl.text.trim()) ?? 30)
              .clamp(0, 3650),
      dateFormat: _dateFormat,
      timeFormat: _timeFormat,
      currencyPrecision:
          (int.tryParse(_currencyPrecisionCtrl.text.trim()) ?? 2).clamp(0, 4),
      quantityPrecision:
          (int.tryParse(_quantityPrecisionCtrl.text.trim()) ?? 2).clamp(0, 4),
      defaultProfitPercent: _defaultProfitPercentCtrl.text.trim().isEmpty
          ? 25.0
          : InputValidators.parseAmount(_defaultProfitPercentCtrl.text)
              .clamp(0.0, 1000.0)
              .toDouble(),
      startDate: _startDateCtrl.text.trim(),
      logoPath: _logoPath ?? '',
      isConfigured: true,
      multiCurrencyEnabled: effectiveMultiCurrency,
      exchangeRatesJson: CurrencyRateService.encodeRatesJson(_ratesList),
      lastRatesSync: _lastRatesSync,
      sessionTimeoutMinutes: _sessionTimeoutMinutes,
      touchFriendlyMode: _touchFriendlyMode,
      showPosProductPanel: _showPosProductPanel,
      compactPosProductList: _compactPosProductList,
      autoFocusBarcodeSearch: _autoFocusBarcodeSearch,
      confirmBeforeCancelSale: _confirmBeforeCancelSale,
      confirmBeforeCashSale: _confirmBeforeCashSale,
      enableCounterTokenQueue: _enableCounterTokenQueue,
      enableBonusSystem: _enableBonusSystem,
      enableVoiceSearch: _enableVoiceSearch,
      allowOverselling: _allowOverselling,
      autoPrintReceipt: _autoPrintReceipt,
      autoPrintKot: _autoPrintKot,
      posDefaultPrintFormat: _posDefaultPrintFormat,
      defaultBarcodeType: _defaultBarcodeType,
      promptWalkinCustomerName: _promptWalkinCustomerName,
      enableCardPayment: _enableCardPayment,
      enableEasyPaisa: _enableEasyPaisa,
      enableJazzCash: _enableJazzCash,
      enableBankTransfer: _enableBankTransfer,
      enableCreditSale: _enableCreditSale,
      enableChequePayment: _enableChequePayment,
    ));
    final lic = QulopService.qulopNotifier.value;
    if (lic != null && lic.isValid) {
      return QulopService.applyLicenseToSettings(baseSnapshot, lic);
    }
    return baseSnapshot;
  }

  Future<void> _saveGeneralSettings() async {
    if (_isSaving) return;
    final formState = _formKey.currentState;
    if (formState != null) {
      if (!formState.validate()) return;
    } else if (_bizNameCtrl.text.trim().isEmpty) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content: Text('Business Name cannot be empty.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    final phoneErr = InputValidators.phone(_phoneCtrl.text);
    final emailErr = InputValidators.email(_emailCtrl.text);
    final contactErr = phoneErr ?? emailErr;
    if (contactErr != null) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(contactErr),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    if (_enableTax) {
      final parsedTax = double.tryParse(_taxCtrl.text.trim());
      if (parsedTax == null || parsedTax < 0 || parsedTax > 100) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            const SnackBar(
              content: Text('Default Tax Rate must be between 0% and 100%.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
    }
    final curPrec = int.tryParse(_currencyPrecisionCtrl.text.trim());
    final qtyPrec = int.tryParse(_quantityPrecisionCtrl.text.trim());
    if (curPrec == null ||
        curPrec < 0 ||
        curPrec > 4 ||
        qtyPrec == null ||
        qtyPrec < 0 ||
        qtyPrec > 4) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Currency and Quantity precision must be between 0 and 4.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    final lockText = _fiscalLockDateCtrl.text.trim();
    if (lockText.isNotEmpty && DateTime.tryParse(lockText) == null) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content: Text('Fiscal Lock Date must be in YYYY-MM-DD format.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    setState(() => _isSaving = true);

    try {
      final updated = _buildFullSettingsSnapshot();

      ThemeService.setTouchFriendly(_touchFriendlyMode);
      AuthService.configureSessionTimeout(_sessionTimeoutMinutes);
      final db = await DatabaseService.initialize();
      await db.updateBusinessSettings(updated);
      PosLocalization.setActiveSettings(updated);
      widget.onSettingsUpdated(updated);

      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.tr('Settings saved successfully!',
                settings: updated)),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              content: Text('Error saving settings: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _syncLiveRates() async {
    setState(() => _isSyncingRates = true);
    try {
      final base = _currencyCodeCtrl.text.trim().isNotEmpty
          ? _currencyCodeCtrl.text.trim()
          : 'PKR';
      final result = await CurrencyRateService.fetchLiveRates(
        baseCurrency: base,
        existingRates: _ratesList,
      );
      if (mounted) {
        if (result.success) {
          setState(() {
            _ratesList = result.rates;
            _lastRatesSync = result.timestamp;
          });
          // Also persist immediately using full snapshot so unsaved edits are preserved
          final updated = _buildFullSettingsSnapshot().copyWith(
            exchangeRatesJson: CurrencyRateService.encodeRatesJson(_ratesList),
            lastRatesSync: _lastRatesSync,
          );
          final db = await DatabaseService.initialize();
          await db.updateBusinessSettings(updated);
          widget.onSettingsUpdated(updated);

          if (!mounted) return;
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Text(
                      '${PosLocalization.tr("Live exchange rates synced successfully!", primaryOverride: _receiptCtrl.primaryLanguage, secondaryOverride: _receiptCtrl.secondaryLanguage, enableSecondaryOverride: _receiptCtrl.enableSecondaryLanguage)} (${result.rates.length} currencies synced)'),
                ],
              ),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        } else {
          AppToast.of(context).showSnackBar(
            SnackBar(
                content: Text(result.message), backgroundColor: Colors.orange),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  '${PosLocalization.tr("Error fetching exchange rates:", primaryOverride: _receiptCtrl.primaryLanguage, secondaryOverride: _receiptCtrl.secondaryLanguage, enableSecondaryOverride: _receiptCtrl.enableSecondaryLanguage)} $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingRates = false);
    }
  }

  Future<void> _pickBusinessLogo() async {
    if (_isPickingLogo) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isPickingLogo = true);
    try {
      final picked = await NativeFileHelper.pickBusinessLogo();
      if (!mounted) return;
      if (picked != null) {
        setState(() => _logoPath = picked);
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingLogo = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor =
        isDark ? const Color(0xFF818CF8) : const Color(0xFF0038B8);

    final currentUser = AuthService.currentUser;
    if (!RoutePermissions.canAccess(currentUser, AppRoute.settings)) {
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        appBar: AppBar(
          title: Text(
              PosLocalization.tr('System Settings', settings: widget.settings)),
          elevation: 0,
        ),
        body: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 480),
            padding: const EdgeInsets.all(28),
            margin: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_rounded,
                      size: 48, color: Colors.red),
                ),
                const SizedBox(height: 16),
                Text(
                  PosLocalization.tr('Access Denied',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.red),
                ),
                const SizedBox(height: 8),
                Text(
                  PosLocalization.tr(
                      'Only the Super Admin (Owner) has authorization to view or modify business settings and system configurations.',
                      settings: widget.settings),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (!_isSaving) _saveGeneralSettings();
        },
      },
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          elevation: 1,
          titleSpacing: 24,
          title: Text(
            PosLocalization.tr('Smart POS Configuration & Settings',
                settings: widget.settings),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
            ),
          ),
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: primaryColor,
            unselectedLabelColor:
                isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            indicatorColor: primaryColor,
            indicatorWeight: 3,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            tabs: [
              Tab(
                  icon: const Icon(Icons.storefront, size: 18),
                  text: PosLocalization.tr('Store & Business Profile',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.location_city, size: 18),
                  text: PosLocalization.tr('Business Locations',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.percent, size: 18),
                  text: PosLocalization.tr('Tax Rates',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.receipt_long, size: 18),
                  text: PosLocalization.tr('Invoice Schemes & Layouts',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.vpn_key_rounded, size: 18),
                  text: PosLocalization.tr('License & Activation',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                  text: PosLocalization.tr('Software Update & Backup',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.print_rounded, size: 18),
                  text: PosLocalization.tr('Bill Customization & Printing',
                      settings: widget.settings)),
              Tab(
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  text: PosLocalization.tr('AI Business Advisor',
                      settings: widget.settings)),
              if (_showDbMaintenanceTab)
                Tab(
                    icon: const Icon(Icons.storage_rounded, size: 18),
                    text: PosLocalization.tr('Database & Maintenance',
                        settings: widget.settings)),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            // Tab 0: Store Profile
            SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Material(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Application Theme & Appearance Mode
                        Padding(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Material(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF8FAFC),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.palette_outlined,
                                          size: 20, color: primaryColor),
                                      const SizedBox(width: 8),
                                      Text(
                                        PosLocalization.tr(
                                            'Application Display & Theme Mode',
                                            settings: widget.settings),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F172A),
                                        ),
                                      ),
                                      const Spacer(),
                                      ValueListenableBuilder<ThemeMode>(
                                        valueListenable:
                                            ThemeService.themeModeNotifier,
                                        builder: (context, currentMode, _) {
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF312E81)
                                                  : const Color(0xFFEEF2FF),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              currentMode == ThemeMode.dark
                                                  ? PosLocalization.tr(
                                                      'Dark Mode Active',
                                                      settings: widget.settings)
                                                  : PosLocalization.tr(
                                                      'Light Mode Active',
                                                      settings:
                                                          widget.settings),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isDark
                                                    ? const Color(0xFFA5B4FC)
                                                    : const Color(0xFF4F46E5),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    PosLocalization.tr(
                                        'Choose your preferred visual appearance. Dark theme reduces eye strain during long cashier and store shifts.',
                                        settings: widget.settings),
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B)),
                                  ),
                                  const SizedBox(height: 14),
                                  ValueListenableBuilder<ThemeMode>(
                                    valueListenable:
                                        ThemeService.themeModeNotifier,
                                    builder: (context, currentMode, _) {
                                      return Row(
                                        children: [
                                          Expanded(
                                            child: InkWell(
                                              onTap: () => ThemeService.setMode(
                                                  ThemeMode.light),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(14),
                                                decoration: BoxDecoration(
                                                  color: currentMode ==
                                                          ThemeMode.light
                                                      ? (isDark
                                                          ? const Color(
                                                              0xFF1E293B)
                                                          : Colors.white)
                                                      : (isDark
                                                          ? const Color(
                                                                  0xFF1E293B)
                                                              .withValues(
                                                                  alpha: 0.4)
                                                          : const Color(
                                                              0xFFF1F5F9)),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                  border: Border.all(
                                                    color: currentMode ==
                                                            ThemeMode.light
                                                        ? const Color(
                                                            0xFF4F46E5)
                                                        : (isDark
                                                            ? const Color(
                                                                0xFF334155)
                                                            : const Color(
                                                                0xFFE2E8F0)),
                                                    width: currentMode ==
                                                            ThemeMode.light
                                                        ? 2.0
                                                        : 1.0,
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              8),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                            0xFFFEF3C7),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                      ),
                                                      child: const Icon(
                                                          Icons
                                                              .wb_sunny_rounded,
                                                          color:
                                                              Color(0xFFD97706),
                                                          size: 20),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            PosLocalization.tr(
                                                                'Light Daylight Theme',
                                                                settings: widget
                                                                    .settings),
                                                            style: TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 13,
                                                              color: isDark
                                                                  ? Colors.white
                                                                  : const Color(
                                                                      0xFF0F172A),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              height: 2),
                                                          Text(
                                                            PosLocalization.tr(
                                                                'Crisp high contrast for daytime',
                                                                settings: widget
                                                                    .settings),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: isDark
                                                                    ? const Color(
                                                                        0xFF94A3B8)
                                                                    : const Color(
                                                                        0xFF64748B)),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (currentMode ==
                                                        ThemeMode.light)
                                                      const Icon(
                                                          Icons.check_circle,
                                                          color:
                                                              Color(0xFF4F46E5),
                                                          size: 20),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: InkWell(
                                              onTap: () => ThemeService.setMode(
                                                  ThemeMode.dark),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(14),
                                                decoration: BoxDecoration(
                                                  color: currentMode ==
                                                          ThemeMode.dark
                                                      ? const Color(0xFF0F172A)
                                                      : (isDark
                                                          ? const Color(
                                                                  0xFF1E293B)
                                                              .withValues(
                                                                  alpha: 0.4)
                                                          : const Color(
                                                              0xFFF1F5F9)),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                  border: Border.all(
                                                    color: currentMode ==
                                                            ThemeMode.dark
                                                        ? const Color(
                                                            0xFF6366F1)
                                                        : (isDark
                                                            ? const Color(
                                                                0xFF334155)
                                                            : const Color(
                                                                0xFFE2E8F0)),
                                                    width: currentMode ==
                                                            ThemeMode.dark
                                                        ? 2.0
                                                        : 1.0,
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              8),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                            0xFF312E81),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                      ),
                                                      child: const Icon(
                                                          Icons
                                                              .nightlight_round,
                                                          color:
                                                              Color(0xFFA5B4FC),
                                                          size: 20),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            PosLocalization.tr(
                                                                'Dark Midnight Theme',
                                                                settings: widget
                                                                    .settings),
                                                            style: TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 13,
                                                              color: isDark
                                                                  ? Colors.white
                                                                  : const Color(
                                                                      0xFF0F172A),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              height: 2),
                                                          Text(
                                                            PosLocalization.tr(
                                                                'Deep slate background, easy on eyes',
                                                                settings: widget
                                                                    .settings),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: isDark
                                                                    ? const Color(
                                                                        0xFF94A3B8)
                                                                    : const Color(
                                                                        0xFF64748B)),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (currentMode ==
                                                        ThemeMode.dark)
                                                      const Icon(
                                                          Icons.check_circle,
                                                          color:
                                                              Color(0xFF6366F1),
                                                          size: 20),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 12),
                                  ValueListenableBuilder<bool>(
                                    valueListenable:
                                        ThemeService.touchFriendlyNotifier,
                                    builder: (context, touchEnabled, _) {
                                      return SwitchListTile(
                                        contentPadding: EdgeInsets.zero,
                                        value: touchEnabled,
                                        onChanged: (val) async {
                                          final prev = _touchFriendlyMode;
                                          final messenger =
                                              AppToast.of(context);
                                          setState(
                                              () => _touchFriendlyMode = val);
                                          ThemeService.setTouchFriendly(val);
                                          try {
                                            final updated =
                                                _buildFullSettingsSnapshot()
                                                    .copyWith(
                                                        touchFriendlyMode: val);
                                            final db = await DatabaseService
                                                .initialize();
                                            await db.updateBusinessSettings(
                                                updated);
                                            widget.onSettingsUpdated(updated);
                                          } catch (e) {
                                            ThemeService.setTouchFriendly(prev);
                                            if (mounted) {
                                              setState(() =>
                                                  _touchFriendlyMode = prev);
                                              messenger.showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                      'Error saving settings: $e'),
                                                  backgroundColor: Colors.red,
                                                ),
                                              );
                                            }
                                          }
                                        },
                                        title: Text(
                                          PosLocalization.tr(
                                              'Touch-Friendly POS & Form Mode',
                                              settings: widget.settings),
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF0F172A),
                                          ),
                                        ),
                                        subtitle: Text(
                                          PosLocalization.tr(
                                              'Increases tap target sizes and button padding for touchscreens & tablets',
                                              settings: widget.settings),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: isDark
                                                ? const Color(0xFF94A3B8)
                                                : const Color(0xFF64748B),
                                          ),
                                        ),
                                        secondary: const Icon(
                                            Icons.touch_app_rounded,
                                            color: Color(0xFF4F46E5)),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    value: _receiptCtrl.enablePosSounds,
                                    onChanged: (val) async {
                                      final prev = _receiptCtrl.enablePosSounds;
                                      final messenger = AppToast.of(context);
                                      setState(() =>
                                          _receiptCtrl.enablePosSounds = val);
                                      try {
                                        final updated =
                                            _buildFullSettingsSnapshot()
                                                .copyWith(enablePosSounds: val);
                                        final db =
                                            await DatabaseService.initialize();
                                        await db
                                            .updateBusinessSettings(updated);
                                        widget.onSettingsUpdated(updated);
                                        if (val) {
                                          PosSoundService.playAddProduct(
                                              enabled: true);
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          setState(() => _receiptCtrl
                                              .enablePosSounds = prev);
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  'Error saving settings: $e'),
                                              backgroundColor: Colors.red,
                                            ),
                                          );
                                        }
                                      }
                                    },
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            PosLocalization.tr(
                                                'POS Sound Effects (Sale, Add Product, Cancel)',
                                                settings: widget.settings),
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A),
                                            ),
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed:
                                              _receiptCtrl.enablePosSounds
                                                  ? () => PosSoundService
                                                      .playSaleComplete(
                                                          enabled: true)
                                                  : null,
                                          icon: const Icon(
                                              Icons.volume_up_rounded,
                                              size: 16),
                                          label: Text(
                                              PosLocalization.tr('Test',
                                                  settings: widget.settings),
                                              style: const TextStyle(
                                                  fontSize: 12)),
                                        ),
                                      ],
                                    ),
                                    subtitle: Text(
                                      PosLocalization.tr(
                                          'Play pleasant audio chimes when adding items, completing sales, or cancelling cart (turn off to mute)',
                                          settings: widget.settings),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                    secondary: Icon(
                                      _receiptCtrl.enablePosSounds
                                          ? Icons.volume_up_rounded
                                          : Icons.volume_off_rounded,
                                      color: _receiptCtrl.enablePosSounds
                                          ? const Color(0xFF4F46E5)
                                          : const Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        Text(
                          PosLocalization.tr(
                              'Store Identification & Industry Model',
                              settings: widget.settings),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: isDark
                                ? const Color(0xFFF8FAFC)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Business Logo Box
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 130,
                                  height: 110,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF1E293B)
                                        : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: (_logoPath != null &&
                                          _logoPath!.isNotEmpty &&
                                          File(_logoPath!).existsSync())
                                      ? Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                child: Image.file(
                                                  File(_logoPath!),
                                                  fit: BoxFit.contain,
                                                  width: 120,
                                                  height: 100,
                                                  cacheWidth: 280,
                                                  errorBuilder: (_, __, ___) =>
                                                      const Icon(
                                                    Icons.broken_image_outlined,
                                                    size: 32,
                                                    color: Colors.grey,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Positioned(
                                              top: 2,
                                              right: 2,
                                              child: InkWell(
                                                onTap: () => setState(
                                                    () => _logoPath = null),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.all(3),
                                                  decoration:
                                                      const BoxDecoration(
                                                          color:
                                                              Colors.redAccent,
                                                          shape:
                                                              BoxShape.circle),
                                                  child: const Icon(Icons.close,
                                                      size: 12,
                                                      color: Colors.white),
                                                ),
                                              ),
                                            ),
                                          ],
                                        )
                                      : InkWell(
                                          onTap: _isPickingLogo
                                              ? null
                                              : _pickBusinessLogo,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                  Icons
                                                      .add_photo_alternate_outlined,
                                                  size: 32,
                                                  color: isDark
                                                      ? const Color(0xFF64748B)
                                                      : const Color(
                                                          0xFF94A3B8)),
                                              const SizedBox(height: 4),
                                              Text(
                                                PosLocalization.tr(
                                                    'Upload Logo',
                                                    settings: widget.settings),
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF4F46E5)),
                                              ),
                                              Text(
                                                'PNG, JPG, WEBP',
                                                style: TextStyle(
                                                    fontSize: 9,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF64748B)
                                                        : const Color(
                                                            0xFF94A3B8)),
                                              ),
                                            ],
                                          ),
                                        ),
                                ),
                                if (_logoPath != null &&
                                    _logoPath!.isNotEmpty &&
                                    File(_logoPath!).existsSync()) ...[
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      TextButton.icon(
                                        onPressed: _isPickingLogo
                                            ? null
                                            : _pickBusinessLogo,
                                        icon: const Icon(Icons.edit, size: 11),
                                        label: Text(
                                            PosLocalization.tr('Change',
                                                settings: widget.settings),
                                            style:
                                                const TextStyle(fontSize: 10)),
                                        style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero),
                                      ),
                                      const SizedBox(width: 4),
                                      TextButton.icon(
                                        onPressed: () =>
                                            setState(() => _logoPath = null),
                                        icon: const Icon(Icons.delete_outline,
                                            size: 11, color: Colors.redAccent),
                                        label: Text(
                                            PosLocalization.tr('Remove',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.redAccent)),
                                        style: TextButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(width: 16),

                            // Business Name and Branch
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        flex: 3,
                                        child: TextFormField(
                                          controller: _bizNameCtrl,
                                          decoration: InputDecoration(
                                              labelText: PosLocalization.tr(
                                                  'Business Name *',
                                                  settings: widget.settings),
                                              isDense: true),
                                          validator: (v) =>
                                              v == null || v.isEmpty
                                                  ? PosLocalization.tr(
                                                      'Business name required',
                                                      settings: widget.settings)
                                                  : null,
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        flex: 2,
                                        child: TextFormField(
                                          controller: _branchCtrl,
                                          decoration: InputDecoration(
                                              labelText: PosLocalization.tr(
                                                  'Default Branch Name *',
                                                  settings: widget.settings),
                                              isDense: true),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E293B)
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
                                    Container(
                                      padding: const EdgeInsets.all(9),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEEF2FF),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(
                                          Icons.business_center_rounded,
                                          size: 20,
                                          color: Color(0xFF4F46E5)),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  PosLocalization.tr(
                                                      'Active Business Domain Profile',
                                                      settings:
                                                          widget.settings),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF94A3B8)
                                                        : const Color(
                                                            0xFF64748B),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFECFDF5),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  border: Border.all(
                                                      color: const Color(
                                                          0xFFA7F3D0),
                                                      width: 0.5),
                                                ),
                                                child: Text(
                                                  PosLocalization.tr(
                                                      'ACTIVE PROFILE',
                                                      settings:
                                                          widget.settings),
                                                  style: const TextStyle(
                                                    fontSize: 8.5,
                                                    fontWeight: FontWeight.w900,
                                                    color: Color(0xFF047857),
                                                    letterSpacing: 0.5,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            PosLocalization.tr(
                                                _getBusinessTypeName(
                                                    _businessType),
                                                settings: widget.settings),
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            PosLocalization.tr(
                                                'Adapt software units, categories, precision & POS to your business',
                                                settings: widget.settings),
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              color: isDark
                                                  ? const Color(0xFF64748B)
                                                  : const Color(0xFF94A3B8),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    ElevatedButton.icon(
                                      onPressed:
                                          _openSwitchBusinessProfileDialog,
                                      icon: const Icon(Icons.lock_rounded,
                                          size: 14),
                                      label: Text(PosLocalization.tr(
                                          'Locked Profile',
                                          settings: widget.settings)),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF4F46E5),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 10),
                                        textStyle: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(8)),
                                        elevation: 0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Industry Specific Options: Drug Act 1976 compliance for Pharmacy
                        if (_businessType == 'pharmacy') ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF064E3B)
                                      .withValues(alpha: 0.25)
                                  : const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF065F46)
                                      : const Color(0xFFBBF7D0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.verified,
                                        color: isDark
                                            ? const Color(0xFF34D399)
                                            : const Color(0xFF16A34A),
                                        size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Pharmaceutical & Drug Act 1976 Compliance Configuration',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: isDark
                                                ? const Color(0xFF6EE7B7)
                                                : const Color(0xFF166534)),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextFormField(
                                        controller: _drugLicenseCtrl,
                                        decoration: InputDecoration(
                                          labelText:
                                              'Drug License Number (e.g. DL-KZD-8891)',
                                          isDense: true,
                                          filled: true,
                                          fillColor: isDark
                                              ? const Color(0xFF0F172A)
                                              : Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: TextFormField(
                                        controller: _dlWarrantorCtrl,
                                        decoration: InputDecoration(
                                          labelText:
                                              'Form 2A Warrantor / Qualified Person',
                                          isDense: true,
                                          filled: true,
                                          fillColor: isDark
                                              ? const Color(0xFF0F172A)
                                              : Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Enables Form 2A Drug Act 1976 legal warranty, Section 236H tax calculations, Expiry dates, Batch numbers, and Bonus quantities across POS Terminal and Invoices.',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? const Color(0xFFA7F3D0)
                                          : const Color(0xFF15803D)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        const SizedBox(height: 16),

                        // 1. Official Base Currency Selector Card
                        Material(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF8FAFC),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF4F46E5)
                                                  .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const FaIcon(
                                                FontAwesomeIcons.coins,
                                                color: Color(0xFF4F46E5),
                                                size: 16),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  PosLocalization.tr(
                                                      'Official Business Base Currency',
                                                      settings:
                                                          widget.settings),
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 15),
                                                ),
                                                Text(
                                                  PosLocalization.tr(
                                                      'All ledger accounts, stock inventory valuation, and profit & loss reports are recorded in this base currency',
                                                      settings:
                                                          widget.settings),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF94A3B8)
                                                        : const Color(
                                                            0xFF64748B),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    ElevatedButton.icon(
                                      onPressed: () {
                                        showDialog(
                                          context: context,
                                          builder: (_) => CurrencySearchDialog(
                                            initialCode: _currencyCodeCtrl.text,
                                            onSelected: (info) {
                                              setState(() {
                                                _selectedCurrencyInfo = info;
                                                _currencySymCtrl.text =
                                                    info.symbol;
                                                _currencyCodeCtrl.text =
                                                    info.code;
                                                _ratesList = CurrencyRateService
                                                    .defaultRatesForBase(
                                                        info.code);
                                              });
                                            },
                                          ),
                                        );
                                      },
                                      icon: const Icon(Icons.search_rounded,
                                          size: 16),
                                      label: Text(
                                          PosLocalization.tr(
                                              'Search 140+ Currencies',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold)),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF4F46E5),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 10),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),

                                // Clickable Current Currency Banner
                                InkWell(
                                  onTap: () {
                                    showDialog(
                                      context: context,
                                      builder: (_) => CurrencySearchDialog(
                                        initialCode: _currencyCodeCtrl.text,
                                        onSelected: (info) {
                                          setState(() {
                                            _selectedCurrencyInfo = info;
                                            _currencySymCtrl.text = info.symbol;
                                            _currencyCodeCtrl.text = info.code;
                                            _ratesList = CurrencyRateService
                                                .defaultRatesForBase(info.code);
                                          });
                                        },
                                      ),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF0F172A)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                          color: const Color(0xFF4F46E5)
                                              .withValues(alpha: 0.4),
                                          width: 1.5),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF4F46E5),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            _currencyCodeCtrl.text.isNotEmpty
                                                ? _currencyCodeCtrl.text
                                                : 'PKR',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w900,
                                                fontSize: 13),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                _selectedCurrencyInfo != null
                                                    ? '${_selectedCurrencyInfo!.name} (${_selectedCurrencyInfo!.country})'
                                                    : 'Pakistani Rupee (Pakistan)',
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark
                                                      ? Colors.white
                                                      : const Color(0xFF0F172A),
                                                ),
                                              ),
                                              Text(
                                                'Symbol: ${_currencySymCtrl.text.isNotEmpty ? _currencySymCtrl.text : "Rs"}  •  Click to search and change currency',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isDark
                                                      ? const Color(0xFF94A3B8)
                                                      : const Color(0xFF64748B),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(
                                            Icons
                                                .arrow_drop_down_circle_outlined,
                                            color: Color(0xFF4F46E5)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Quick Regional Presets
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final preset in const [
                                      (
                                        code: 'PKR',
                                        symbol: 'Rs',
                                        label: 'Pakistani Rupee (Rs / PKR)',
                                        icon: FontAwesomeIcons.coins,
                                        accent: Color(0xFF4F46E5),
                                        lightBg: Color(0xFFEEF2FF),
                                      ),
                                      (
                                        code: 'SAR',
                                        symbol: 'SAR',
                                        label: 'Saudi Riyal (SAR)',
                                        icon: FontAwesomeIcons.coins,
                                        accent: Color(0xFFD97706),
                                        lightBg: Color(0xFFFEF3C7),
                                      ),
                                      (
                                        code: 'AED',
                                        symbol: 'AED',
                                        label: 'UAE Dirham (AED)',
                                        icon: FontAwesomeIcons.coins,
                                        accent: Color(0xFF0284C7),
                                        lightBg: Color(0xFFE0F2FE),
                                      ),
                                      (
                                        code: 'USD',
                                        symbol: '\$',
                                        label: 'US Dollar (\$ / USD)',
                                        icon: FontAwesomeIcons.dollarSign,
                                        accent: Color(0xFF10B981),
                                        lightBg: Color(0xFFD1FAE5),
                                      ),
                                      (
                                        code: 'GBP',
                                        symbol: '£',
                                        label: 'British Pound (£ / GBP)',
                                        icon: FontAwesomeIcons.sterlingSign,
                                        accent: Color(0xFF7C3AED),
                                        lightBg: Color(0xFFEDE9FE),
                                      ),
                                      (
                                        code: 'EUR',
                                        symbol: '€',
                                        label: 'Euro (€ / EUR)',
                                        icon: FontAwesomeIcons.euroSign,
                                        accent: Color(0xFF0D9488),
                                        lightBg: Color(0xFFCCFBF1),
                                      ),
                                    ])
                                      ActionChip(
                                        avatar: FaIcon(
                                          preset.icon,
                                          size: 11,
                                          color: (_currencyCodeCtrl.text ==
                                                      preset.code &&
                                                  isDark)
                                              ? Colors.white
                                              : preset.accent,
                                        ),
                                        label: Text(
                                          preset.label,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: _currencyCodeCtrl.text ==
                                                    preset.code
                                                ? (isDark
                                                    ? Colors.white
                                                    : const Color(0xFF0F172A))
                                                : (isDark
                                                    ? const Color(0xFFE2E8F0)
                                                    : const Color(0xFF334155)),
                                          ),
                                        ),
                                        backgroundColor:
                                            _currencyCodeCtrl.text ==
                                                    preset.code
                                                ? (isDark
                                                    ? preset.accent
                                                        .withValues(alpha: 0.26)
                                                    : preset.lightBg)
                                                : (isDark
                                                    ? const Color(0xFF0F172A)
                                                    : const Color(0xFFF1F5F9)),
                                        side: BorderSide(
                                          color: _currencyCodeCtrl.text ==
                                                  preset.code
                                              ? preset.accent
                                              : (isDark
                                                  ? const Color(0xFF334155)
                                                  : Colors.transparent),
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _currencySymCtrl.text =
                                                preset.symbol;
                                            _currencyCodeCtrl.text =
                                                preset.code;
                                            _selectedCurrencyInfo =
                                                RegionalDataService
                                                    .findCurrency(preset.code);
                                            _ratesList = CurrencyRateService
                                                .defaultRatesForBase(
                                                    preset.code);
                                          });
                                        },
                                      ),
                                  ],
                                ),
                                if (_isModuleLicensed(
                                    BusinessSettings.moduleFiscalTax)) ...[
                                  const SizedBox(height: 14),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      PosLocalization.tr('Enable Tax / GST',
                                          settings: widget.settings),
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      PosLocalization.tr(
                                          'Turn off to disable tax controls across POS, Purchases, and Bills',
                                          settings: widget.settings),
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    value: _enableTax,
                                    onChanged: (val) {
                                      setState(() {
                                        _enableTax = val;
                                        if (!val) {
                                          _taxCtrl.text = '0.0';
                                          _receiptCtrl
                                                  .showTaxBreakdownOnReceipt =
                                              false;
                                        }
                                      });
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 320),
                                    child: TextFormField(
                                      controller: _taxCtrl,
                                      enabled: _enableTax,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: InputDecoration(
                                        labelText: PosLocalization.tr(
                                            'Default Tax Rate (%)',
                                            settings: widget.settings),
                                        isDense: true,
                                        prefixIcon: const Icon(
                                            Icons.percent_rounded,
                                            size: 18),
                                        helperText: PosLocalization.tr(
                                            'Default sales tax / GST applied at checkout',
                                            settings: widget.settings),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 2. Multi-Currency Counter Sales & Free Live API Engine Section (Only when licensed)
                        if (_isModuleLicensed(
                            BusinessSettings.moduleMultiCurrency)) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFF86EFAC)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF16A34A)
                                                  .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Icon(
                                                Icons.currency_exchange_rounded,
                                                color: Color(0xFF16A34A),
                                                size: 22),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 4,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    Text(
                                                      PosLocalization.tr(
                                                          'Multi-Currency Sales & Live Exchange Rates',
                                                          settings:
                                                              widget.settings),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 14),
                                                    ),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                                0xFF16A34A)
                                                            .withValues(
                                                                alpha: 0.2),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                      ),
                                                      child: const Text(
                                                          'FREE API • 0 COST',
                                                          style: TextStyle(
                                                              fontSize: 9,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              color: Color(
                                                                  0xFF16A34A))),
                                                    ),
                                                  ],
                                                ),
                                                Text(
                                                  PosLocalization.tr(
                                                      'Automatically convert sales if customers tender in foreign currencies (USD, SAR, AED)',
                                                      settings:
                                                          widget.settings),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF94A3B8)
                                                        : const Color(
                                                            0xFF15803D),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Row(
                                      children: [
                                        Text(
                                          _multiCurrencyEnabled
                                              ? PosLocalization.tr('Active',
                                                  settings: widget.settings)
                                              : PosLocalization.tr('Disabled',
                                                  settings: widget.settings),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: _multiCurrencyEnabled
                                                ? const Color(0xFF16A34A)
                                                : Colors.grey,
                                          ),
                                        ),
                                        Switch(
                                          value: _multiCurrencyEnabled,
                                          activeThumbColor:
                                              const Color(0xFF16A34A),
                                          onChanged: (val) => setState(() =>
                                              _multiCurrencyEnabled = val),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (_multiCurrencyEnabled) ...[
                                  const SizedBox(height: 12),
                                  const Divider(height: 1),
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                              PosLocalization.tr(
                                                  'Foreign Currency Exchange Rates Table',
                                                  settings: widget.settings),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                          Text(
                                            _lastRatesSync.isNotEmpty
                                                ? PosLocalization.trParams(
                                                    'Last updated: {date}',
                                                    {
                                                      'date': _lastRatesSync
                                                          .split("T")
                                                          .first
                                                    },
                                                    settings: widget.settings,
                                                  )
                                                : PosLocalization.tr(
                                                    'Offline baseline rates active (Not yet synced online)',
                                                    settings: widget.settings),
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                color: isDark
                                                    ? const Color(0xFF94A3B8)
                                                    : const Color(0xFF64748B)),
                                          ),
                                        ],
                                      ),
                                      ElevatedButton.icon(
                                        onPressed: _isSyncingRates
                                            ? null
                                            : _syncLiveRates,
                                        icon: _isSyncingRates
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white))
                                            : const Icon(Icons.sync_rounded,
                                                size: 16),
                                        label: Text(
                                          _isSyncingRates
                                              ? PosLocalization.tr('Syncing...',
                                                  settings: widget.settings)
                                              : PosLocalization.tr(
                                                  'Sync Live Rates Now',
                                                  settings: widget.settings),
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFF16A34A),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 10),
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8)),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  // Rate rows
                                  ..._ratesList.map((rate) =>
                                      _buildCurrencyRateRow(rate, isDark)),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.info_outline,
                                            size: 16, color: Color(0xFF4F46E5)),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'All ledgers, inventory valuation, and profit & loss remain recorded in your base currency (${_currencyCodeCtrl.text}). When foreign currency is tendered at POS, automatic exchange rate conversion and local change calculations are applied.',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: isDark
                                                    ? const Color(0xFFCBD5E1)
                                                    : const Color(0xFF334155),
                                                height: 1.3),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        Text(
                            PosLocalization.tr(
                                'Business Parameters & Financial Year',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _startDateCtrl,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Business Start Date (dd/mm/yyyy) *',
                                      settings: widget.settings),
                                  isDense: true,
                                  prefixIcon: const Icon(Icons.calendar_today,
                                      size: 18),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextFormField(
                                controller: _defaultProfitPercentCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Default Profit Margin (%) *',
                                      settings: widget.settings),
                                  isDense: true,
                                  prefixIcon:
                                      const Icon(Icons.trending_up, size: 18),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: SmartMenuDropdown<String>(
                                value: _financialYearStartMonth,
                                items: const [
                                  'January',
                                  'February',
                                  'March',
                                  'April',
                                  'May',
                                  'June',
                                  'July',
                                  'August',
                                  'September',
                                  'October',
                                  'November',
                                  'December',
                                ],
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'Financial Year Start Month *',
                                        settings: widget.settings),
                                    isDense: true),
                                labelBuilder: (m) => PosLocalization.tr(m,
                                    settings: widget.settings),
                                onChanged: (val) => setState(
                                    () => _financialYearStartMonth = val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: SmartMenuDropdown<String>(
                                value: _stockAccountingMethod,
                                items: const ['FIFO', 'LIFO', 'AVCO'],
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'Stock Accounting Method *',
                                        settings: widget.settings),
                                    isDense: true),
                                labelBuilder: (val) => switch (val) {
                                  'LIFO' => PosLocalization.tr(
                                      'LIFO (Last In First Out)',
                                      settings: widget.settings),
                                  'AVCO' => PosLocalization.tr(
                                      'AVCO (Weighted Average)',
                                      settings: widget.settings),
                                  _ => PosLocalization.tr(
                                      'FIFO (First In First Out)',
                                      settings: widget.settings),
                                },
                                onChanged: (val) => setState(
                                    () => _stockAccountingMethod = val),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextFormField(
                                controller: _transactionEditDaysCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Transaction Edit Window (Days)',
                                      settings: widget.settings),
                                  hintText: 'e.g. 30',
                                  isDense: true,
                                  prefixIcon: const Icon(
                                      Icons.edit_calendar_rounded,
                                      size: 18),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        SmartMenuDropdown<int>(
                          value: [0, 30, 60, 240, 480, 720, 1440]
                                  .contains(_sessionTimeoutMinutes)
                              ? _sessionTimeoutMinutes
                              : 480,
                          items: const [30, 60, 240, 480, 720, 1440, 0],
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr(
                                'Session Inactivity Timeout (Security)',
                                settings: widget.settings),
                            isDense: true,
                            prefixIcon:
                                const Icon(Icons.timer_outlined, size: 18),
                          ),
                          labelBuilder: (val) => switch (val) {
                            30 => PosLocalization.tr(
                                '30 Minutes (High Security)',
                                settings: widget.settings),
                            60 => PosLocalization.tr('1 Hour',
                                settings: widget.settings),
                            240 => PosLocalization.tr('4 Hours',
                                settings: widget.settings),
                            480 => PosLocalization.tr('8 Hours (Default)',
                                settings: widget.settings),
                            720 => PosLocalization.tr('12 Hours',
                                settings: widget.settings),
                            1440 => PosLocalization.tr('24 Hours',
                                settings: widget.settings),
                            _ => PosLocalization.tr('Disabled (Never Timeout)',
                                settings: widget.settings),
                          },
                          onChanged: (val) =>
                              setState(() => _sessionTimeoutMinutes = val),
                        ),
                        const SizedBox(height: 16),

                        Text(
                            PosLocalization.tr(
                                'Currency Placement & Numerical Precision',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: SmartMenuDropdown<String>(
                                value: _currencyPlacement,
                                items: const ['before', 'after'],
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'Currency Symbol Placement',
                                        settings: widget.settings),
                                    isDense: true),
                                labelBuilder: (val) => val == 'after'
                                    ? PosLocalization.tr(
                                        'After Amount (e.g. 500 Rs)',
                                        settings: widget.settings)
                                    : PosLocalization.tr(
                                        'Before Amount (e.g. Rs 500)',
                                        settings: widget.settings),
                                onChanged: (val) =>
                                    setState(() => _currencyPlacement = val),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextFormField(
                                controller: _currencyPrecisionCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Currency Precision (Decimals: 0-4)',
                                      settings: widget.settings),
                                  hintText: '2',
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextFormField(
                                controller: _quantityPrecisionCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Quantity Precision (Decimals: 0-4)',
                                      settings: widget.settings),
                                  hintText: '2',
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                                PosLocalization.tr(
                                    'Regional Timezone & Formatting',
                                    settings: widget.settings),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 16)),
                            TextButton.icon(
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => TimeZoneSearchDialog(
                                    initialId: _timeZone,
                                    onSelected: (tz) {
                                      setState(() => _timeZone = tz.id);
                                    },
                                  ),
                                );
                              },
                              icon: const Icon(Icons.search,
                                  size: 16, color: Color(0xFF0284C7)),
                              label: Text(
                                PosLocalization.tr('Search 80+ Timezones',
                                    settings: widget.settings),
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0284C7)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () {
                                  showDialog(
                                    context: context,
                                    builder: (_) => TimeZoneSearchDialog(
                                      initialId: _timeZone,
                                      onSelected: (tz) {
                                        setState(() => _timeZone = tz.id);
                                      },
                                    ),
                                  );
                                },
                                child: InputDecorator(
                                  decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'System Time Zone * (Click to search)',
                                        settings: widget.settings),
                                    isDense: true,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.schedule,
                                          size: 18, color: Color(0xFF0284C7)),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          RegionalDataService.findTimeZone(
                                                      _timeZone)
                                                  ?.label ??
                                              _timeZone,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF0F172A),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const Icon(Icons.arrow_drop_down,
                                          color: Color(0xFF0284C7)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: SmartMenuDropdown<String>(
                                value: _dateFormat,
                                items: const [
                                  'dd/mm/yyyy',
                                  'mm/dd/yyyy',
                                  'yyyy-mm-dd',
                                  'dd-mm-yyyy',
                                ],
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'Date Display Format',
                                        settings: widget.settings),
                                    isDense: true),
                                labelBuilder: (val) => switch (val) {
                                  'mm/dd/yyyy' => 'mm/dd/yyyy (10/21/2026)',
                                  'yyyy-mm-dd' => 'yyyy-mm-dd (2026-10-21)',
                                  'dd-mm-yyyy' => 'dd-mm-yyyy (21-10-2026)',
                                  _ => 'dd/mm/yyyy (21/10/2026)',
                                },
                                onChanged: (val) =>
                                    setState(() => _dateFormat = val),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: SmartMenuDropdown<String>(
                                value: _timeFormat,
                                items: const ['12 Hour', '24 Hour'],
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr('Time Format',
                                        settings: widget.settings),
                                    isDense: true),
                                labelBuilder: (val) => val == '24 Hour'
                                    ? PosLocalization.tr('24 Hour (e.g. 14:45)',
                                        settings: widget.settings)
                                    : PosLocalization.tr(
                                        '12 Hour (e.g. 02:45 PM)',
                                        settings: widget.settings),
                                onChanged: (val) =>
                                    setState(() => _timeFormat = val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        Text(
                            PosLocalization.tr('Contact Information',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _phoneCtrl,
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr('Phone',
                                        settings: widget.settings),
                                    isDense: true),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextFormField(
                                controller: _emailCtrl,
                                decoration: InputDecoration(
                                    labelText: PosLocalization.tr('Email',
                                        settings: widget.settings),
                                    isDense: true),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _addressCtrl,
                          decoration: InputDecoration(
                              labelText: PosLocalization.tr(
                                  'Store Physical Address',
                                  settings: widget.settings),
                              isDense: true),
                        ),
                        const SizedBox(height: 16),

                        Text(
                            PosLocalization.tr('Thermal Receipt Footer',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _footerCtrl,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr(
                                'Receipt Footer Message',
                                settings: widget.settings),
                            hintText: PosLocalization.tr(
                                'e.g. Thank you for shopping with us! Please come again.',
                                settings: widget.settings),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 22),

                        // Fiscal, Tax Registration & Register Closing Controls
                        Text(
                            PosLocalization.tr(
                                'Fiscal Compliance & Register Controls',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            if (_isModuleLicensed(
                                BusinessSettings.moduleFiscalTax)) ...[
                              Expanded(
                                child: TextFormField(
                                  controller: _taxNumberCtrl,
                                  decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'Tax Registration / NTN / STRN',
                                        settings: widget.settings),
                                    hintText: 'e.g. NTN-1234567-8',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                            ],
                            Expanded(
                              child: TextFormField(
                                controller: _fiscalLockDateCtrl,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Fiscal Lock Date (YYYY-MM-DD)',
                                      settings: widget.settings),
                                  hintText: PosLocalization.tr(
                                      'Leave blank to unlock',
                                      settings: widget.settings),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_isModuleLicensed(BusinessSettings.moduleFiscalTax))
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _enableTax && _taxInclusivePricing,
                            onChanged: _enableTax
                                ? (val) =>
                                    setState(() => _taxInclusivePricing = val)
                                : null,
                            title: Text(
                              PosLocalization.tr(
                                  'Tax-Inclusive Product Pricing',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13.5),
                            ),
                            subtitle: Text(
                              PosLocalization.tr(
                                  'Treat product selling prices as already including tax',
                                  settings: widget.settings),
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _blindRegisterClosing,
                          onChanged: (val) =>
                              setState(() => _blindRegisterClosing = val),
                          title: Text(
                            PosLocalization.tr('Blind Cash Register Closing',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.w600, fontSize: 13.5),
                          ),
                          subtitle: Text(
                            PosLocalization.tr(
                                'Hide expected cash balance until cashier submits counted cash',
                                settings: widget.settings),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                        const SizedBox(height: 18),

                        _buildPosTerminalTogglesCard(isDark),
                        const SizedBox(height: 24),

                        Align(
                          alignment: Alignment.centerRight,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0038B8),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 28, vertical: 14),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.save, size: 20),
                            label: Text(
                                _isSaving
                                    ? PosLocalization.tr('Saving...',
                                        settings: widget.settings)
                                    : PosLocalization.tr('Save Store Profile',
                                        settings: widget.settings),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            onPressed: _isSaving ? null : _saveGeneralSettings,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Tab 1: Business Locations (Branches)
            LocationsTab(
              locations: _locations,
              isLoading: _isLoading,
              onLocationsChanged: _loadSubData,
            ),

            // Tab 2: Tax Rates
            TaxRatesTab(
              settings: widget.settings,
              taxRates: _taxRates,
              taxGroups: _taxGroups,
              isLoading: _isLoading,
              onTaxesChanged: _loadSubData,
              onSettingsUpdated: widget.onSettingsUpdated,
            ),

            // Tab 3: Invoice Schemes & Layouts
            InvoiceSchemesTab(
              settings: widget.settings,
              schemes: _schemes,
              isLoading: _isLoading,
              receiptController: _receiptCtrl,
              buildFullSnapshot: _buildFullSettingsSnapshot,
              onSettingsUpdated: widget.onSettingsUpdated,
              onSchemesChanged: _loadSubData,
              currencySymbol: _currencySymCtrl.text.trim(),
              currencyCode: _currencyCodeCtrl.text.trim(),
            ),

            // Tab 4: License & MAC Key Management System
            LicenseManagementTab(
              settings: widget.settings,
              buildSettingsSnapshot: _buildFullSettingsSnapshot,
              onSettingsUpdated: widget.onSettingsUpdated,
            ),

            // Tab 5: Software Update & Backup Center
            SoftwareUpdateBackupTab(
              settings: widget.settings,
              onSettingsUpdated: widget.onSettingsUpdated,
            ),

            // Tab 7: Bill Customization & Universal Printing Setup
            BillCustomizationTab(
              controller: _receiptCtrl,
              settings: widget.settings,
              buildFullSnapshot: _buildFullSettingsSnapshot,
              onSettingsUpdated: widget.onSettingsUpdated,
              currencySymbol: _currencySymCtrl.text,
            ),

            // Tab 8: AI Business Advisor (BYO Gemini / OpenAI)
            AiSettingsTab(settings: widget.settings),

            // Tab 9 (Admin-only): Database Engine, Embedded Server & Maintenance
            if (_showDbMaintenanceTab)
              DatabasePurgeTab(
                settings: widget.settings,
                onSettingsUpdated: widget.onSettingsUpdated,
              ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // INVOICE LAYOUTS & DETAILED A4 CUSTOMIZATION (Ultimate POS Style)
  // ==========================================

  Widget _buildCurrencyRateRow(CurrencyRate rate, bool isDark) {
    final baseCode =
        _currencyCodeCtrl.text.isNotEmpty ? _currencyCodeCtrl.text : 'PKR';
    final effective = rate.effectiveRate;
    final isCustom = rate.customRate != null && rate.customRate! > 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: rate.isEnabled
              ? (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1))
              : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
        ),
      ),
      child: Row(
        children: [
          // Currency Badge
          Container(
            width: 72,
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            decoration: BoxDecoration(
              color: rate.isEnabled
                  ? const Color(0xFF4F46E5).withValues(alpha: 0.12)
                  : Colors.grey.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: Text(
              '${rate.symbol} ${rate.code}',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 12,
                color: rate.isEnabled ? const Color(0xFF4F46E5) : Colors.grey,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Name & Country
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rate.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: rate.isEnabled ? null : Colors.grey,
                  ),
                ),
                Text(
                  rate.country,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          // Live API Rate Info
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: const Text('API LIVE',
                          style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF10B981))),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '1 ${rate.code} = $baseCode ${rate.liveRate.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Counter Rate: 1 ${rate.code} = $baseCode ${effective.toStringAsFixed(2)} ${isCustom ? "(Custom)" : ""}',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: isCustom ? FontWeight.bold : FontWeight.normal,
                    color: isCustom
                        ? const Color(0xFFD97706)
                        : (isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                ),
              ],
            ),
          ),
          // Custom Rate Input
          SizedBox(
            width: 130,
            child: TextFormField(
              key: ValueKey('currency_${rate.code}_$_currencyClearVersion'),
              initialValue: rate.customRate != null
                  ? rate.customRate!.toStringAsFixed(2)
                  : '',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Merchant Rate',
                hintText: rate.liveRate.toStringAsFixed(2),
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                suffixIcon: rate.customRate != null
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 14),
                        onPressed: () {
                          setState(() {
                            final idx = _ratesList
                                .indexWhere((r) => r.code == rate.code);
                            if (idx != -1) {
                              _ratesList[idx] = _ratesList[idx]
                                  .copyWith(clearCustomRate: true);
                              _currencyClearVersion++;
                            }
                          });
                        },
                      )
                    : null,
              ),
              onChanged: (val) {
                final trimmed = val.trim();
                final parsed = trimmed.isEmpty
                    ? null
                    : double.tryParse(trimmed.replaceAll(',', ''));
                final validRate =
                    (parsed != null && parsed.isFinite && parsed > 0)
                        ? parsed
                        : null;
                final idx = _ratesList.indexWhere((r) => r.code == rate.code);
                if (idx != -1) {
                  _ratesList[idx] = validRate == null
                      ? _ratesList[idx].copyWith(clearCustomRate: true)
                      : _ratesList[idx].copyWith(customRate: validRate);
                }
              },
            ),
          ),
          const SizedBox(width: 12),
          // Toggle Active at POS
          Tooltip(
            message: rate.isEnabled
                ? 'Disable at POS checkout'
                : 'Enable at POS checkout',
            child: Switch(
              value: rate.isEnabled,
              activeThumbColor: const Color(0xFF4F46E5),
              onChanged: (val) {
                setState(() {
                  final idx = _ratesList.indexWhere((r) => r.code == rate.code);
                  if (idx != -1) {
                    _ratesList[idx] = _ratesList[idx].copyWith(isEnabled: val);
                  }
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _applyPosToggle(
      BusinessSettings Function(BusinessSettings) updater) async {
    final current = _buildFullSettingsSnapshot();
    final updated = updater(current);
    try {
      final db = await DatabaseService.initialize();
      await db.updateBusinessSettings(updated);
      PosLocalization.setActiveSettings(updated);
      widget.onSettingsUpdated(updated);
    } catch (e, st) {
      AppLogger.warning(
          'SettingsScreen', 'Failed updating POS toggle setting', e, st);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving settings: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _posToggleRow({
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      secondary: Icon(icon, size: 20, color: const Color(0xFF4F46E5)),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: isDark ? Colors.white : const Color(0xFF0F172A),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 11.5,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
      ),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _buildPosTerminalTogglesCard(bool isDark) {
    return Material(
      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.tune_rounded,
                    size: 18, color: Color(0xFF4F46E5)),
                const SizedBox(width: 8),
                Text(
                  PosLocalization.tr('POS Terminal & Super Store Toggles',
                      settings: widget.settings),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              PosLocalization.tr(
                  'Turn product grid/list panel ON/OFF for barcode-first superstores, and control billing behavior.',
                  settings: widget.settings),
              style: TextStyle(
                fontSize: 11.5,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 8),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.view_sidebar_rounded,
              title: PosLocalization.tr(
                  'Show Product Grid / Catalog Panel on POS',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Turn OFF for barcode-only superstores so Cart gets 100% full width (can also toggle quickly from POS top bar).',
                  settings: widget.settings),
              value: _showPosProductPanel,
              onChanged: (val) {
                setState(() => _showPosProductPanel = val);
                _applyPosToggle((s) => s.copyWith(showPosProductPanel: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.compress_rounded,
              title: PosLocalization.tr('Compact Product List Rows',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Shrinks right-side catalog width & row padding so more cart & product items fit cleanly on screen.',
                  settings: widget.settings),
              value: _compactPosProductList,
              onChanged: (val) {
                setState(() => _compactPosProductList = val);
                _applyPosToggle((s) => s.copyWith(compactPosProductList: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.qr_code_scanner_rounded,
              title: PosLocalization.tr('Auto-Focus Barcode Scanner Input',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Automatically keeps cursor inside barcode search box after scanning items or completing bills.',
                  settings: widget.settings),
              value: _autoFocusBarcodeSearch,
              onChanged: (val) {
                setState(() => _autoFocusBarcodeSearch = val);
                _applyPosToggle((s) => s.copyWith(autoFocusBarcodeSearch: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.confirmation_number_outlined,
              title: PosLocalization.tr(
                  'Enable Salesman Counter Token Queue (LAN)',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Allows salesman counters to send bills/tokens directly to Main Cash Counter in real time.',
                  settings: widget.settings),
              value: _enableCounterTokenQueue,
              onChanged: (val) {
                setState(() => _enableCounterTokenQueue = val);
                _applyPosToggle(
                    (s) => s.copyWith(enableCounterTokenQueue: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.card_giftcard_rounded,
              title: PosLocalization.tr(
                  'Enable Product Bonus System (Free Qty)',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Enables per-product free bonus schemes and manual bonus quantity overrides in POS.',
                  settings: widget.settings),
              value: _enableBonusSystem,
              onChanged: (val) {
                setState(() => _enableBonusSystem = val);
                _applyPosToggle((s) => s.copyWith(enableBonusSystem: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.mic_none_rounded,
              title: PosLocalization.tr(
                  'Enable Offline Voice Product Search (Beta)',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Adds a microphone button [Ctrl+M] in POS search using built-in Windows Speech recognition.',
                  settings: widget.settings),
              value: _enableVoiceSearch,
              onChanged: (val) {
                setState(() => _enableVoiceSearch = val);
                _applyPosToggle((s) => s.copyWith(enableVoiceSearch: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.warning_amber_rounded,
              title: PosLocalization.tr('Confirm Before Cancel / Clear Cart',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Shows a confirmation dialog before clearing active items from POS cart.',
                  settings: widget.settings),
              value: _confirmBeforeCancelSale,
              onChanged: (val) {
                setState(() => _confirmBeforeCancelSale = val);
                _applyPosToggle(
                    (s) => s.copyWith(confirmBeforeCancelSale: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.verified_outlined,
              title: PosLocalization.tr(
                  'Confirm Cash Sale Before Finalizing [F2]',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Opens a quick cash confirmation & change calculator before completing [F2] Cash checkout.',
                  settings: widget.settings),
              value: _confirmBeforeCashSale,
              onChanged: (val) {
                setState(() => _confirmBeforeCashSale = val);
                _applyPosToggle((s) => s.copyWith(confirmBeforeCashSale: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.inventory_2_outlined,
              title: PosLocalization.tr(
                  'Allow Overselling (Sell Zero / Negative Stock)',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'When OFF (recommended), prevents adding or selling quantities above available stock.',
                  settings: widget.settings),
              value: _allowOverselling,
              onChanged: (val) {
                setState(() => _allowOverselling = val);
                _applyPosToggle((s) => s.copyWith(allowOverselling: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.print_rounded,
              title: PosLocalization.tr(
                  'Auto-Print Thermal Receipt After Checkout',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Automatically dispatches bill to default thermal printer immediately when Cash/Card sale finishes.',
                  settings: widget.settings),
              value: _autoPrintReceipt,
              onChanged: (val) {
                setState(() => _autoPrintReceipt = val);
                _applyPosToggle((s) => s.copyWith(autoPrintReceipt: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.soup_kitchen_outlined,
              title: PosLocalization.tr(
                  'Auto-Print KOT Ticket (Restaurant / Cafe)',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Automatically sends kitchen order tickets on checkout when Restaurant/Cafe mode is active.',
                  settings: widget.settings),
              value: _autoPrintKot,
              onChanged: (val) {
                setState(() => _autoPrintKot = val);
                _applyPosToggle((s) => s.copyWith(autoPrintKot: val));
              },
            ),
            _posToggleRow(
              isDark: isDark,
              icon: Icons.person_pin_outlined,
              title: PosLocalization.tr(
                  'Prompt / Allow Customer Name on Walk-in Sales',
                  settings: widget.settings),
              subtitle: PosLocalization.tr(
                  'Allows typing customer name on cash walk-in bills without registering an account. Prints on invoice and enables 1-click transfer to customer ledger later.',
                  settings: widget.settings),
              value: _promptWalkinCustomerName,
              onChanged: (val) {
                setState(() => _promptWalkinCustomerName = val);
                _applyPosToggle(
                    (s) => s.copyWith(promptWalkinCustomerName: val));
              },
            ),
            const SizedBox(height: 12),
            // POS Default Print Format Selector
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.print_outlined,
                          size: 18, color: Color(0xFF0284C7)),
                      const SizedBox(width: 8),
                      Text(
                        PosLocalization.tr('Default POS Print Format',
                            settings: widget.settings),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    PosLocalization.tr(
                        'Grocery/Kiryana stores use Thermal receipts. Solar agencies and Medicine distribution agencies use Standard A4/A5 Bills. (Reports always print A4).',
                        settings: widget.settings),
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() => _posDefaultPrintFormat = 'thermal');
                            _applyPosToggle((s) =>
                                s.copyWith(posDefaultPrintFormat: 'thermal'));
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                vertical: 10, horizontal: 12),
                            decoration: BoxDecoration(
                              color: _posDefaultPrintFormat == 'thermal'
                                  ? const Color(0xFF0284C7)
                                      .withValues(alpha: 0.15)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _posDefaultPrintFormat == 'thermal'
                                    ? const Color(0xFF0284C7)
                                    : (isDark
                                        ? const Color(0xFF475569)
                                        : const Color(0xFFCBD5E1)),
                                width:
                                    _posDefaultPrintFormat == 'thermal' ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.receipt_long,
                                  size: 16,
                                  color: _posDefaultPrintFormat == 'thermal'
                                      ? const Color(0xFF0284C7)
                                      : (isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B)),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    PosLocalization.tr(
                                        'Thermal Receipt (80mm/58mm)',
                                        settings: widget.settings),
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight:
                                          _posDefaultPrintFormat == 'thermal'
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                      color: _posDefaultPrintFormat == 'thermal'
                                          ? (isDark
                                              ? Colors.white
                                              : const Color(0xFF0284C7))
                                          : (isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF475569)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() => _posDefaultPrintFormat = 'a4');
                            _applyPosToggle(
                                (s) => s.copyWith(posDefaultPrintFormat: 'a4'));
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                vertical: 10, horizontal: 12),
                            decoration: BoxDecoration(
                              color: _posDefaultPrintFormat == 'a4'
                                  ? const Color(0xFF10B981)
                                      .withValues(alpha: 0.15)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _posDefaultPrintFormat == 'a4'
                                    ? const Color(0xFF10B981)
                                    : (isDark
                                        ? const Color(0xFF475569)
                                        : const Color(0xFFCBD5E1)),
                                width: _posDefaultPrintFormat == 'a4' ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.description,
                                  size: 16,
                                  color: _posDefaultPrintFormat == 'a4'
                                      ? const Color(0xFF10B981)
                                      : (isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B)),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    PosLocalization.tr(
                                        'Standard Tax Invoice (A4/A5 Bill)',
                                        settings: widget.settings),
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _posDefaultPrintFormat == 'a4'
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: _posDefaultPrintFormat == 'a4'
                                          ? (isDark
                                              ? Colors.white
                                              : const Color(0xFF047857))
                                          : (isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF475569)),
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
                ],
              ),
            ),
            const SizedBox(height: 14),
            // Default Product Barcode Type Selector
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.qr_code_2_rounded,
                          size: 18, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          PosLocalization.tr('Default Product Barcode Type',
                              settings: widget.settings),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    PosLocalization.tr(
                        'Automatically pre-selected when adding new products or printing labels. You can still override per product.',
                        settings: widget.settings),
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 10),
                  BarcodeTypeDropdown(
                    value: _defaultBarcodeType,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor:
                          isDark ? const Color(0xFF0F172A) : Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onChanged: (val) {
                      setState(() => _defaultBarcodeType = val);
                      _applyPosToggle(
                          (s) => s.copyWith(defaultBarcodeType: val));
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            // Pakistan Payment Methods Toggles Card
            Material(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.account_balance_wallet_rounded,
                            size: 18, color: Color(0xFF10B981)),
                        const SizedBox(width: 8),
                        Text(
                          PosLocalization.tr('Pakistan POS Payment Methods',
                              settings: widget.settings),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      PosLocalization.tr(
                          'Toggle which payment tender buttons appear at POS checkout. Cash is always available. Disable card if not using card swipe machines.',
                          settings: widget.settings),
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _posToggleRow(
                      isDark: isDark,
                      icon: Icons.credit_card_outlined,
                      title:
                          '${PosLocalization.tr('Debit / Credit Card Payment', settings: widget.settings)} [F8]',
                      subtitle: PosLocalization.tr(
                          'Show Card checkout button (rarely used in local PK retail; off by default).',
                          settings: widget.settings),
                      value: _enableCardPayment,
                      onChanged: (val) {
                        setState(() => _enableCardPayment = val);
                        _applyPosToggle(
                            (s) => s.copyWith(enableCardPayment: val));
                      },
                    ),
                    _posToggleRow(
                      isDark: isDark,
                      icon: Icons.phone_android_rounded,
                      title: PosLocalization.tr('EasyPaisa Mobile Account',
                          settings: widget.settings),
                      subtitle: PosLocalization.tr(
                          'Enable EasyPaisa tender button and QR in Payment Modal.',
                          settings: widget.settings),
                      value: _enableEasyPaisa,
                      onChanged: (val) {
                        setState(() => _enableEasyPaisa = val);
                        _applyPosToggle(
                            (s) => s.copyWith(enableEasyPaisa: val));
                      },
                    ),
                    _posToggleRow(
                      isDark: isDark,
                      icon: Icons.account_balance_wallet_outlined,
                      title: PosLocalization.tr('JazzCash Mobile Account',
                          settings: widget.settings),
                      subtitle: PosLocalization.tr(
                          'Enable JazzCash tender button and QR in Payment Modal.',
                          settings: widget.settings),
                      value: _enableJazzCash,
                      onChanged: (val) {
                        setState(() => _enableJazzCash = val);
                        _applyPosToggle((s) => s.copyWith(enableJazzCash: val));
                      },
                    ),
                    _posToggleRow(
                      isDark: isDark,
                      icon: Icons.account_balance_outlined,
                      title: PosLocalization.tr(
                          'Direct Bank Transfer / IBFT / Raast',
                          settings: widget.settings),
                      subtitle: PosLocalization.tr(
                          'Enable direct bank account & Raast payment tender option.',
                          settings: widget.settings),
                      value: _enableBankTransfer,
                      onChanged: (val) {
                        setState(() => _enableBankTransfer = val);
                        _applyPosToggle(
                            (s) => s.copyWith(enableBankTransfer: val));
                      },
                    ),
                    _posToggleRow(
                      isDark: isDark,
                      icon: Icons.article_outlined,
                      title: PosLocalization.tr('Cheque Payment Clearing',
                          settings: widget.settings),
                      subtitle: PosLocalization.tr(
                          'Enable Cheque payment with cheque number and clearing date.',
                          settings: widget.settings),
                      value: _enableChequePayment,
                      onChanged: (val) {
                        setState(() => _enableChequePayment = val);
                        _applyPosToggle(
                            (s) => s.copyWith(enableChequePayment: val));
                      },
                    ),
                    _posToggleRow(
                      isDark: isDark,
                      icon: Icons.menu_book_rounded,
                      title:
                          '${PosLocalization.tr('Credit / Khata / Udhaar Sale', settings: widget.settings)} [F6]',
                      subtitle: PosLocalization.tr(
                          'Enable due/credit sale for registered customers.',
                          settings: widget.settings),
                      value: _enableCreditSale,
                      onChanged: (val) {
                        setState(() => _enableCreditSale = val);
                        _applyPosToggle(
                            (s) => s.copyWith(enableCreditSale: val));
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
