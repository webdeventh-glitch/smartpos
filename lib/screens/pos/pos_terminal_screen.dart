import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../../services/app_logger.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../services/keyboard_shortcuts_service.dart';
import '../../services/lan_realtime_service.dart';
import '../../services/local_api_service.dart';
import '../../services/theme_service.dart';
import '../../services/pos_sound_service.dart';
import '../../services/pos_voice_search_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/smart_menu_dropdown.dart';
import 'quick_customer_dialog.dart';
import 'customer_search_dialog.dart';
import 'payment_modal.dart';
import 'receipt_dialog.dart';
import 'parked_sales_dialog.dart';
import 'register_details_dialog.dart';
import 'open_register_dialog.dart';
import 'pos_power_dialogs.dart';
import 'recent_transactions_dialog.dart';
import 'components/pos_ui_widgets.dart';
import '../../widgets/record_contact_payment_dialog.dart';
import '../../services/currency_rate_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/print_service.dart';
import '../../services/thermal_printer_service.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';
import 'components/pos_hotkey_manager.dart';
import 'components/pos_summary_bar.dart';
import 'components/pos_cart_pane.dart';
import 'components/pos_catalog_pane.dart';
import 'components/pos_footer_bar.dart';
import 'components/pos_item_entry_dialogs.dart';
import 'components/pos_order_adjustment_dialogs.dart';
import 'components/pos_top_bar.dart';
import 'components/pos_price_checker_dialog.dart';
import 'components/pos_shortcuts_dialog.dart';
import 'components/pos_variation_pharma_dialogs.dart';
import '../../services/promotions_service.dart';

class PosTerminalScreen extends ConsumerStatefulWidget {
  final BusinessSettings settings;
  final VoidCallback? onBackToDashboard;
  final Sale? initialSaleToResume;

  const PosTerminalScreen({
    super.key,
    required this.settings,
    this.onBackToDashboard,
    this.initialSaleToResume,
  });

  /// Parses POS quantity-prefix barcode syntax like `2*890123` or `0.5xAPPLE`.
  static ({double quantity, String code}) parseBarcodeQuantityPrefix(
    String input,
  ) {
    final trimmed = input.trim();
    final match =
        RegExp(r'^(\d+(?:\.\d+)?)\s*[*xX]\s*(.+)$').firstMatch(trimmed);
    if (match == null) {
      return (quantity: 1.0, code: trimmed);
    }
    final parsedQty = double.tryParse(match.group(1)!) ?? 1.0;
    final cleanCode = match.group(2)!.trim();
    if (parsedQty <= 0 || cleanCode.isEmpty) {
      return (quantity: 1.0, code: trimmed);
    }
    return (quantity: parsedQty, code: cleanCode);
  }

  /// Parses EAN-13 scale barcodes: `20`/`02` = weight (grams/1000), `21`..`29` = price (cents/100).
  static ({bool isPriceEmbedded, String itemCode, double value})?
      parseScaleBarcode(String code) {
    final trimmed = code.trim();
    if (trimmed.length != 13 || int.tryParse(trimmed) == null) {
      return null;
    }
    final prefix = int.tryParse(trimmed.substring(0, 2));
    if (prefix == null) return null;
    final itemCode = trimmed.substring(2, 7);
    final rawVal = int.tryParse(trimmed.substring(7, 12)) ?? 0;
    if (rawVal <= 0) return null;
    if (prefix == 20 || prefix == 2) {
      return (
        isPriceEmbedded: false,
        itemCode: itemCode,
        value: rawVal / 1000.0
      );
    }
    if (prefix >= 21 && prefix <= 29) {
      return (isPriceEmbedded: true, itemCode: itemCode, value: rawVal / 100.0);
    }
    return null;
  }

  @override
  ConsumerState<PosTerminalScreen> createState() => _PosTerminalScreenState();
}

class _PosTerminalScreenState extends ConsumerState<PosTerminalScreen>
    with WidgetsBindingObserver {
  late Future<DatabaseService> _dbFuture;

  // Resumed Draft / Quotation Tracking
  int? _resumedSaleId;
  String? _resumedInvoiceNo;
  String _resumedChequeNumber = '';
  String _resumedBankName = '';
  String _resumedChequeDueDate = '';
  String _resumedChequeDocumentPath = '';
  int? _resumedConvertedFromQuotationId;
  int? _resumedConvertedFromOrderId;
  bool _isSubmittingCheckout = false;

  // Reactive Cart State via Riverpod [cartProvider]
  List<CartItem> get _cart => ref.read(cartProvider).items;
  String get _discountType => ref.read(cartProvider).discountType;
  double get _discountValue => ref.read(cartProvider).discountValue;
  double get _orderTax => ref.read(cartProvider).orderTax;
  double get _shippingCharge => ref.read(cartProvider).shippingCharge;
  bool get _isWholesaleMode => ref.read(cartProvider).isWholesaleMode;
  double get _wholesaleDiscountPercent =>
      ref.read(cartProvider).wholesaleDiscountPercent;

  Contact? _selectedCustomer;
  List<Contact> _customers = [];
  List<CustomerGroup> _customerGroups = [];
  List<BusinessLocation> _locations = [];
  int _selectedLocationId = 1;
  List<TaxRate> _taxRates = [];
  List<TaxGroup> _taxGroups = [];

  // Industry Mode Extensions
  String _diningMode = 'Dine-In'; // 'Dine-In', 'Takeaway', 'Delivery'
  String _selectedTable = 'Table 1';
  String _assignedWaiter = 'Waiter 1';

  // Search & Catalog (Cursor-Paged for 50,000+ SKU scale)
  static const int _posPageSize = 50;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final TextEditingController _customWalkInNameCtrl = TextEditingController();
  final TextEditingController _representativeNameCtrl = TextEditingController();
  final TextEditingController _customWalkInPhoneCtrl = TextEditingController();
  final TextEditingController _customWalkInAddressCtrl =
      TextEditingController();
  final ScrollController _catalogScrollController = ScrollController();
  final ScrollController _cartScrollController = ScrollController();
  int? _selectedCartIndex;
  int _searchHighlightIndex = 0;
  bool _searchDropdownArrowUsed = false;
  bool _isVoiceListening = false;

  // Searchable Dropdown Overlays (Customer & Product)
  final LayerLink _customerDropdownLink = LayerLink();
  final GlobalKey _customerBoxKey = GlobalKey();
  final FocusNode _customerSearchFocusNode = FocusNode();
  OverlayEntry? _customerDropdownOverlay;
  String _customerSearchQuery = '';
  int _customerHighlightIndex = 0;
  final LayerLink _productDropdownLink = LayerLink();
  final GlobalKey _productBoxKey = GlobalKey();
  OverlayEntry? _productDropdownOverlay;
  static const Object _customerDropdownTapGroup = Object();
  static const Object _productDropdownTapGroup = Object();
  List<Category> _categories = [];
  List<Brand> _brands = [];
  final Map<String, List<Unit>> _conversionUnitsCache = {};
  int? _selectedCategoryId;
  int? _selectedBrandId;
  bool _filterFeatured = false;
  List<Product> _products = [];
  Map<int, double> _locationStocks = {};
  Map<int, double> _locationSellingPrices = {};
  Map<int, List<ProductSerialBatch>> _locationActiveBatches = {};
  int? _locationStocksCacheLocationId;
  String? _catalogCursorName;
  int? _catalogCursorId;
  bool _catalogHasMore = true;
  bool _loadingCatalog = true;
  bool _loadingMoreCatalog = false;
  int _catalogQueryToken = 0;
  Timer? _catalogSearchDebounce;
  bool _isGridView =
      false; // Switchable layout: Grid vs List view (Default List view)
  bool _showProductPanel = true;
  bool _isFullscreen = false;
  int _mobileTabIndex =
      1; // For <1050px tablet compact toggle: 0 = Cart, 1 = Catalog

  // Parked bills & LAN real-time counter queue
  int _parkedCount = 0;
  StreamSubscription<Map<String, dynamic>>? _lanEventSub;
  bool _lanWsConnected = false;

  // Phase 6: Commission Agents & Scheduled Promo Discounts
  List<CommissionAgent> _commissionAgents = [];
  CommissionAgent? _selectedCommissionAgent;
  List<DiscountRule> _discountRules = [];
  String _appliedPromoRuleName = '';
  bool _manualOrderDiscountOverride = false;

  String get _wordsLanguage => widget.settings.hasEffectiveSecondaryLanguage
      ? widget.settings.secondaryLanguage
      : widget.settings.activePrimaryLanguage;
  late String _shortcutsJson;
  late Map<String, String> _shortcutBindings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _showProductPanel = widget.settings.showPosProductPanel;
    _shortcutsJson = widget.settings.keyboardShortcutsJson;
    _shortcutBindings =
        KeyboardShortcutsService.resolveBindings(_shortcutsJson);
    _dbFuture = DatabaseService.initialize();
    HardwareKeyboard.instance.addHandler(_handlePosGlobalKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(settingsProvider.notifier).setSettings(widget.settings);
        ref
            .read(cartProvider.notifier)
            .setBonusSystemEnabled(widget.settings.enableBonusSystem);
        _refocusBarcodeIfEnabled();
      }
    });
    _catalogScrollController.addListener(_onCatalogScroll);
    _initLanRealtimeSync();
    _loadInitialData();
  }

  void _initLanRealtimeSync() {
    _lanWsConnected = LanRealtimeService.instance.wsConnected.value;
    LanRealtimeService.instance.wsConnected
        .addListener(_onLanConnectionStateChanged);
    _lanEventSub = LanRealtimeService.instance.events.listen((event) {
      if (!mounted) return;
      final type = event['type'] as String? ?? '';
      if (type == 'drafts_updated') {
        _refreshParkedCounterQueue();
      } else if (type == 'stock_changed') {
        final data = event['data'] as Map<String, dynamic>? ?? event;
        final originId = data['origin_client_id'] as String?;
        if (originId != null &&
            originId == LanRealtimeService.instance.clientId) {
          return;
        }
        _reloadCatalogFromScratch();
      }
    });
    unawaited(LanRealtimeService.instance.configure(widget.settings));
  }

  void _onLanConnectionStateChanged() {
    if (!mounted) return;
    setState(() {
      _lanWsConnected = LanRealtimeService.instance.wsConnected.value;
    });
  }

  @override
  void reassemble() {
    super.reassemble();
    HardwareKeyboard.instance.removeHandler(_handlePosGlobalKey);
    HardwareKeyboard.instance.addHandler(_handlePosGlobalKey);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handlePosGlobalKey);
    LanRealtimeService.instance.wsConnected
        .removeListener(_onLanConnectionStateChanged);
    _lanEventSub?.cancel();
    _catalogSearchDebounce?.cancel();
    _catalogScrollController.removeListener(_onCatalogScroll);
    _catalogScrollController.dispose();
    _cartScrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _customerSearchFocusNode.dispose();
    _customWalkInNameCtrl.dispose();
    _customWalkInPhoneCtrl.dispose();
    _customWalkInAddressCtrl.dispose();
    _representativeNameCtrl.dispose();
    _closeCustomerDropdown();
    _closeProductDropdown();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _reloadCatalogFromScratch();
    }
  }

  void _onCatalogScroll() {
    if (!_catalogScrollController.hasClients ||
        _loadingCatalog ||
        _loadingMoreCatalog ||
        !_catalogHasMore) {
      return;
    }
    final pos = _catalogScrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 220) {
      _loadMoreCatalogProducts();
    }
  }

  @override
  void didUpdateWidget(covariant PosTerminalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.enableBonusSystem !=
        widget.settings.enableBonusSystem) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref
              .read(cartProvider.notifier)
              .setBonusSystemEnabled(widget.settings.enableBonusSystem);
        }
      });
    }
    if (oldWidget.settings.showPosProductPanel !=
        widget.settings.showPosProductPanel) {
      setState(() {
        _showProductPanel = widget.settings.showPosProductPanel;
      });
    }
    if (oldWidget.settings.branchName != widget.settings.branchName &&
        _locations.isNotEmpty) {
      final branchLower = widget.settings.branchName.trim().toLowerCase();
      final matched = _locations
          .where((l) => l.name.trim().toLowerCase() == branchLower)
          .firstOrNull;
      if (matched?.id != null && matched!.id != _selectedLocationId) {
        unawaited(_changeSelectedLocation(matched.id!));
      }
    }
    if (oldWidget.settings.deploymentMode != widget.settings.deploymentMode ||
        oldWidget.settings.serverHost != widget.settings.serverHost ||
        oldWidget.settings.serverPort != widget.settings.serverPort) {
      unawaited(LanRealtimeService.instance.configure(widget.settings));
    }
    if (oldWidget.settings.keyboardShortcutsJson !=
        widget.settings.keyboardShortcutsJson) {
      _shortcutsJson = widget.settings.keyboardShortcutsJson;
      _shortcutBindings =
          KeyboardShortcutsService.resolveBindings(_shortcutsJson);
    }
  }

  Future<void> _loadInitialData() async {
    _conversionUnitsCache.clear();
    final db = await _dbFuture;
    if (!mounted || !db.db.isOpen) return;
    // Load the first catalog page and its branch stock/batch overlay first so
    // products render immediately with accurate branch stock and instant taps.
    final firstPage = await db.getProductsPaged(
      categoryId: _selectedCategoryId,
      brandId: _selectedBrandId,
      search: _searchController.text.trim(),
      featuredOnly: _filterFeatured,
      page: 1,
      pageSize: _posPageSize,
      includeTotalCount: false,
    );
    if (!mounted || !db.db.isOpen) return;

    final locId = _selectedLocationId;
    final initialIds =
        firstPage.items.map((p) => p.id).whereType<int>().toList();
    final batchStocks = initialIds.isEmpty
        ? const <int, double>{}
        : await db.getProductsStockAtLocationBatch(initialIds, locId);
    if (!mounted || !db.db.isOpen) return;
    final batchLists = initialIds.isEmpty
        ? const <int, List<ProductSerialBatch>>{}
        : await db.getActiveBatchesAtLocationBatch(initialIds, locId);
    if (!mounted || !db.db.isOpen) return;

    final initStocks = <int, double>{};
    final initPrices = <int, double>{};
    final initBatches = <int, List<ProductSerialBatch>>{};
    for (final p in firstPage.items) {
      final id = p.id;
      if (id == null) continue;
      initStocks[id] = batchStocks[id] ?? p.stockQuantity;
      final active = batchLists[id] ?? const <ProductSerialBatch>[];
      initBatches[id] = active;
      final pricedBatch = active.where((b) => b.sellingPrice > 0).firstOrNull;
      if (pricedBatch != null) {
        initPrices[id] = pricedBatch.sellingPrice;
      }
    }

    setState(() {
      _products = firstPage.items;
      _locationStocks = initStocks;
      _locationSellingPrices = initPrices;
      _locationActiveBatches = initBatches;
      _locationStocksCacheLocationId = locId;
      _catalogCursorName = firstPage.nextCursorSortValue;
      _catalogCursorId = firstPage.nextCursorId;
      _catalogHasMore = firstPage.hasMore;
      _loadingMoreCatalog = false;
      _loadingCatalog = false;
    });

    final categories = await db.getCategories();
    if (!mounted || !db.db.isOpen) return;
    final brands = await db.getBrands();
    if (!mounted || !db.db.isOpen) return;
    setState(() {
      _categories = categories;
      _brands = brands;
    });

    final customers = await db.getContacts(type: 'customer');
    if (!mounted || !db.db.isOpen) return;
    final customerGroups = await db.getCustomerGroups();
    if (!mounted || !db.db.isOpen) return;
    final taxRates = await db.getTaxRates();
    if (!mounted || !db.db.isOpen) return;
    final taxGroups = await db.getTaxGroups();
    if (!mounted || !db.db.isOpen) return;
    final List<ParkedSale> parked = (widget.settings.isLanSecondaryTerminal &&
            widget.settings.serverHost.trim().isNotEmpty &&
            !Platform.environment.containsKey('FLUTTER_TEST'))
        ? await LanRealtimeService.instance.fetchCounterDrafts()
        : await db.getParkedSales();
    if (!mounted || !db.db.isOpen) return;
    final activeReg = await ref.read(activeRegisterProvider.future);
    if (!mounted || !db.db.isOpen) return;
    final commissionAgents = await db.getCommissionAgents(activeOnly: true);
    if (!mounted || !db.db.isOpen) return;
    final discountRules = await db.getDiscountRules(activeOnly: true);
    if (!mounted || !db.db.isOpen) return;
    final locations = await db.getBusinessLocations();
    if (!mounted || !db.db.isOpen) return;
    await PromotionsService.instance.loadSettings();
    if (!mounted || !db.db.isOpen) return;

    var defaultCust = customers.cast<Contact?>().firstWhere(
          (c) =>
              c!.isDefaultWalkIn ||
              c.name.toLowerCase().contains('walk-in') ||
              c.name.toLowerCase().contains('walk in'),
          orElse: () => null,
        );
    if (defaultCust == null) {
      final walkIn = Contact(
        type: 'customer',
        name: 'Walk-in Customer',
        phone: 'N/A',
        address: 'Local counter',
        isDefaultWalkIn: true,
      );
      try {
        final newId = await db.addContact(walkIn);
        final createdWalkIn = Contact(
          id: newId,
          type: 'customer',
          name: 'Walk-in Customer',
          phone: 'N/A',
          address: 'Local counter',
          isDefaultWalkIn: true,
        );
        defaultCust = createdWalkIn;
        customers.insert(0, createdWalkIn);
      } catch (_) {
        defaultCust = walkIn;
      }
      if (!mounted || !db.db.isOpen) return;
    }

    final branchLower = widget.settings.branchName.trim().toLowerCase();
    final matchedByBranch = branchLower.isNotEmpty
        ? locations
            .where((l) => l.name.trim().toLowerCase() == branchLower)
            .firstOrNull
        : null;
    final validLocId = matchedByBranch?.id ??
        (locations.any((l) => l.id == _selectedLocationId)
            ? _selectedLocationId
            : (locations.isNotEmpty && locations.first.id != null
                ? locations.first.id!
                : 1));

    final prevLocationId = _selectedLocationId;
    setState(() {
      _customers = customers;
      _customerGroups = customerGroups;
      _locations = locations;
      _selectedLocationId = validLocId;
      if (validLocId != prevLocationId) {
        _locationStocksCacheLocationId = null;
        _locationActiveBatches = {};
        _locationSellingPrices = {};
      }
      _taxRates = taxRates;
      _taxGroups = taxGroups;
      _selectedCustomer = defaultCust;
      _parkedCount = parked.length;
      _commissionAgents = commissionAgents;
      _discountRules = discountRules;
    });
    if (validLocId != prevLocationId) {
      await _loadLocationStocks(_products);
      if (!mounted || !db.db.isOpen) return;
    }
    final effectiveTaxInclusive =
        widget.settings.isTaxEnabled && widget.settings.taxInclusivePricing;
    if (ref.read(cartProvider).isTaxInclusive != effectiveTaxInclusive) {
      ref.read(cartProvider.notifier).setTaxInclusive(effectiveTaxInclusive);
    }
    if (!widget.settings.isTaxEnabled && ref.read(cartProvider).orderTax > 0) {
      ref.read(cartProvider.notifier).setOrderTax(0.0);
    }

    if (widget.initialSaleToResume != null && _resumedSaleId == null) {
      _loadResumedSale(widget.initialSaleToResume!);
    }

    if (activeReg == null) {
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _promptOpenRegister();
          }
        });
      }
    }
  }

  Future<void> _loadLocationStocks(List<Product> products) async {
    if (products.isEmpty) return;
    final db = await _dbFuture;
    if (!mounted || !db.db.isOpen) return;
    final locId = _selectedLocationId;
    final ids = products.map((p) => p.id).whereType<int>().toList();
    if (ids.isEmpty) return;
    final batchStocks = await db.getProductsStockAtLocationBatch(ids, locId);
    if (!mounted || !db.db.isOpen) return;
    final batchLists = await db.getActiveBatchesAtLocationBatch(ids, locId);
    if (!mounted || locId != _selectedLocationId) return;
    final next = Map<int, double>.from(_locationStocks);
    final nextPrices = Map<int, double>.from(_locationSellingPrices);
    final nextBatches =
        Map<int, List<ProductSerialBatch>>.from(_locationActiveBatches);
    for (final product in products) {
      final id = product.id;
      if (id == null) continue;
      next[id] = batchStocks[id] ?? product.stockQuantity;
      final active = batchLists[id] ?? const <ProductSerialBatch>[];
      nextBatches[id] = active;
      final pricedBatch = active.where((b) => b.sellingPrice > 0).firstOrNull;
      if (pricedBatch != null) {
        nextPrices[id] = pricedBatch.sellingPrice;
      } else {
        nextPrices.remove(id);
      }
    }
    if (mounted) {
      setState(() {
        _locationStocks = next;
        _locationSellingPrices = nextPrices;
        _locationActiveBatches = nextBatches;
        _locationStocksCacheLocationId = locId;
      });
    }
  }

  Future<double> _stockAtSelectedLocation(Product product) async {
    final id = product.id;
    if (id == null) return product.stockQuantity;
    if (_locationStocksCacheLocationId == _selectedLocationId &&
        _locationStocks.containsKey(id)) {
      return _locationStocks[id]!;
    }
    final db = await _dbFuture;
    if (!db.db.isOpen) return product.stockQuantity;
    return db.getProductStockAtLocation(
      id,
      _selectedLocationId,
      fallbackQuantity: product.stockQuantity,
    );
  }

  Future<List<ProductSerialBatch>> _activeBatchesAtSelectedLocation(
      Product product) async {
    final id = product.id;
    if (id == null) return const [];
    if (_locationStocksCacheLocationId == _selectedLocationId &&
        _locationActiveBatches.containsKey(id)) {
      return _locationActiveBatches[id]!;
    }
    final db = await _dbFuture;
    if (!db.db.isOpen) return const [];
    return (await db.getActiveBatchesForProduct(id))
        .where((batch) => batch.locationId == _selectedLocationId)
        .toList();
  }

  Future<void> _promptOpenRegister({bool isDismissible = true}) async {
    if (!mounted) return;
    await ref.read(activeRegisterProvider.notifier).refresh();
    if (!mounted) return;
    final active = ref.read(activeRegisterProvider).value;
    if (active != null) return;

    await showDialog(
      context: context,
      barrierDismissible: isDismissible,
      builder: (ctx) => OpenRegisterDialog(
        settings: widget.settings,
        isDismissible: isDismissible,
        onOpened: () async {
          if (!mounted) return;
          await ref.read(activeRegisterProvider.notifier).refresh();
          if (mounted) setState(() {});
        },
      ),
    );
  }

  /// Server-side cursor-paged catalog query (keeps UI fast across 50,000+ SKUs).
  Future<void> _reloadCatalogFromScratch() async {
    final token = ++_catalogQueryToken;
    final db = await _dbFuture;
    if (!mounted || !db.db.isOpen) return;
    final page = await db.getProductsPaged(
      categoryId: _selectedCategoryId,
      brandId: _selectedBrandId,
      search: _searchController.text.trim(),
      featuredOnly: _filterFeatured,
      page: 1,
      pageSize: _posPageSize,
      includeTotalCount: false,
    );
    if (!mounted || !db.db.isOpen || token != _catalogQueryToken) return;
    final locId = _selectedLocationId;
    final pageIds = page.items.map((p) => p.id).whereType<int>().toList();
    final batchStocks = pageIds.isEmpty
        ? const <int, double>{}
        : await db.getProductsStockAtLocationBatch(pageIds, locId);
    if (!mounted || !db.db.isOpen || token != _catalogQueryToken) return;
    final batchLists = pageIds.isEmpty
        ? const <int, List<ProductSerialBatch>>{}
        : await db.getActiveBatchesAtLocationBatch(pageIds, locId);
    if (!mounted || !db.db.isOpen || token != _catalogQueryToken) return;
    final sameLoc = _locationStocksCacheLocationId == locId;
    final nextStocks =
        sameLoc ? Map<int, double>.from(_locationStocks) : <int, double>{};
    final nextPrices = sameLoc
        ? Map<int, double>.from(_locationSellingPrices)
        : <int, double>{};
    final nextBatches = sameLoc
        ? Map<int, List<ProductSerialBatch>>.from(_locationActiveBatches)
        : <int, List<ProductSerialBatch>>{};
    for (final p in page.items) {
      final id = p.id;
      if (id == null) continue;
      nextStocks[id] = batchStocks[id] ?? p.stockQuantity;
      final active = batchLists[id] ?? const <ProductSerialBatch>[];
      nextBatches[id] = active;
      final pricedBatch = active.where((b) => b.sellingPrice > 0).firstOrNull;
      if (pricedBatch != null) {
        nextPrices[id] = pricedBatch.sellingPrice;
      } else {
        nextPrices.remove(id);
      }
    }
    setState(() {
      _products = page.items;
      _locationStocks = nextStocks;
      _locationSellingPrices = nextPrices;
      _locationActiveBatches = nextBatches;
      _locationStocksCacheLocationId = locId;
      _catalogCursorName = page.nextCursorSortValue;
      _catalogCursorId = page.nextCursorId;
      _catalogHasMore = page.hasMore;
      _loadingMoreCatalog = false;
      _loadingCatalog = false;
    });
    if (!mounted) return;
    if (_catalogScrollController.hasClients &&
        _catalogScrollController.position.pixels > 0) {
      _catalogScrollController.jumpTo(0);
    }
    if (_searchController.text.trim().isNotEmpty) {
      _showOrUpdateProductDropdown();
    } else {
      _closeProductDropdown();
    }
  }

  Future<void> _loadMoreCatalogProducts() async {
    if (_loadingMoreCatalog || !_catalogHasMore || _catalogCursorId == null) {
      return;
    }
    final token = _catalogQueryToken;
    setState(() => _loadingMoreCatalog = true);
    final db = await _dbFuture;
    if (!mounted || !db.db.isOpen) return;
    final page = await db.getProductsPaged(
      categoryId: _selectedCategoryId,
      brandId: _selectedBrandId,
      search: _searchController.text.trim(),
      featuredOnly: _filterFeatured,
      page: 1,
      pageSize: _posPageSize,
      cursorName: _catalogCursorName,
      cursorId: _catalogCursorId,
      includeTotalCount: false,
    );
    if (!mounted || !db.db.isOpen || token != _catalogQueryToken) return;
    final existingIds = _products.map((p) => p.id).whereType<int>().toSet();
    final nextItems = page.items.where((p) {
      if (p.id != null && existingIds.contains(p.id)) return false;
      return true;
    }).toList();
    setState(() {
      _products = [..._products, ...nextItems];
      _catalogCursorName = page.nextCursorSortValue;
      _catalogCursorId = page.nextCursorId;
      _catalogHasMore = page.hasMore;
      _loadingMoreCatalog = false;
    });
    await _loadLocationStocks(nextItems);
  }

  Future<void> _changeSelectedLocation(int locationId) async {
    setState(() {
      _selectedLocationId = locationId;
      _locationStocksCacheLocationId = null;
      _locationActiveBatches = {};
      _locationSellingPrices = {};
      _locationStocks = {
        for (final p in _products)
          if (p.id != null) p.id!: locationId > 1 ? 0.0 : p.stockQuantity,
      };
    });
    await _loadLocationStocks(_products);
  }

  void _applyProductFilter({bool immediate = false}) {
    _catalogSearchDebounce?.cancel();
    if (immediate || Platform.environment.containsKey('FLUTTER_TEST')) {
      _reloadCatalogFromScratch();
      return;
    }
    _catalogSearchDebounce = Timer(
      const Duration(milliseconds: 180),
      _reloadCatalogFromScratch,
    );
  }

  void _toggleProductLayout() {
    setState(() {
      _isGridView = !_isGridView;
    });
    AppToast.of(context).clearSnackBars();
    AppToast.of(context).showSnackBar(
      SnackBar(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _isGridView
                  ? Icons.grid_view_rounded
                  : Icons.format_list_bulleted_rounded,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 10),
            Text(
              _isGridView
                  ? 'Switched to Grid View [F5]'
                  : 'Switched to List View [F5]',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 900),
        behavior: SnackBarBehavior.floating,
        width: 270,
        backgroundColor: const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  void _showCategoryFilterDialog() {
    PosOrderAdjustmentDialogs.showCategoryFilter(
      context,
      categories: _categories,
      selectedCategoryId: _selectedCategoryId,
      onSelected: (id) {
        setState(() => _selectedCategoryId = id);
        _applyProductFilter();
      },
    );
  }

  void _showBrandFilterDialog() {
    PosOrderAdjustmentDialogs.showBrandFilter(
      context,
      brands: _brands,
      selectedBrandId: _selectedBrandId,
      onSelected: (id) {
        setState(() => _selectedBrandId = id);
        _applyProductFilter();
      },
    );
  }

  void _showOrderDiscountDialog() {
    PosOrderAdjustmentDialogs.showOrderDiscount(
      context,
      ref: ref,
      settings: widget.settings,
      onManualDiscountOverride: () {
        setState(() {
          _manualOrderDiscountOverride = true;
          _appliedPromoRuleName = '';
        });
      },
    );
  }

  Future<void> _receiveCustomerDuePayment() async {
    final customer = _selectedCustomer;
    if (customer == null || customer.isWalkIn) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            PosLocalization.tr(
              'Walk-in customers do not have a Khata due payment account.',
              settings: widget.settings,
            ),
          ),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      return;
    }
    await RecordContactPaymentDialog.show(
      context,
      contact: customer,
      contactType: 'customer',
      settings: widget.settings,
      onPaymentRecorded: () async {
        final db = await _dbFuture;
        final refreshed = await db.getCustomers();
        if (!mounted) return;
        final updatedCustomer = refreshed.cast<Contact?>().firstWhere(
              (c) => c?.id == customer.id,
              orElse: () => customer,
            );
        setState(() {
          _customers = refreshed;
          _selectedCustomer = updatedCustomer;
        });
      },
    );
  }

  void _toggleWholesaleMode() {
    ref.read(cartProvider.notifier).toggleWholesaleMode();
    AppToast.of(context).clearSnackBars();
    AppToast.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              _isWholesaleMode
                  ? Icons.inventory_2_rounded
                  : Icons.storefront_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _isWholesaleMode
                    ? 'Wholesale Tier Mode: Activated (${_wholesaleDiscountPercent.toInt()}% Bulk Markdown)'
                    : 'Retail Mode: Activated',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
          ],
        ),
        backgroundColor: _isWholesaleMode
            ? const Color(0xFF0891B2)
            : const Color(0xFF1E293B),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openCustomProductDialog() {
    _dismissActiveOverlays();
    return PosItemEntryDialogs.showCustomProduct(
      context,
      ref: ref,
      settings: widget.settings,
      dbFuture: _dbFuture,
      isWholesaleMode: _isWholesaleMode,
      wholesaleDiscountPercent: _wholesaleDiscountPercent,
    );
  }

  Future<void> _openQuantityDialog(CartItem item, int index) {
    _dismissActiveOverlays();
    return PosItemEntryDialogs.showQuantityDialog(
      context,
      ref: ref,
      item: item,
      index: index,
      settings: widget.settings,
      getCachedConversionUnits: _getCachedConversionUnits,
      checkCartBaseQtyError: _checkCartBaseQtyError,
    );
  }

  String _productUnitCacheKey(Product p) =>
      '${p.id ?? p.name}|${p.unit}|${p.subUnitIds ?? ''}|${p.secondaryUnit ?? ''}|${p.packSize}|${p.secondaryUnitsJson ?? ''}';

  Future<List<Unit>> _getCachedConversionUnits(Product p) async {
    final key = _productUnitCacheKey(p);
    final cached = _conversionUnitsCache[key];
    if (cached != null) return cached;
    final db = await _dbFuture;
    final list = await db.getConversionUnitsForProduct(p);
    if (mounted) {
      _conversionUnitsCache[key] = list;
    }
    return list;
  }

  double _maxStockForCartItem(CartItem item) {
    if (item.variationId != null && item.product.variations != null) {
      final v = item.product.variations!
          .where((x) => x.id == item.variationId)
          .cast<ProductVariation?>()
          .firstOrNull;
      if (v != null) return v.stockQuantity;
    }
    return item.product.id != null
        ? (_locationStocks[item.product.id!] ??
            (_selectedLocationId > 1 ? 0.0 : item.product.stockQuantity))
        : item.product.stockQuantity;
  }

  double _cartBaseQtyForId(int? productId, int? variationId,
      {int? excludeIndex}) {
    if (productId == null) return 0.0;
    double sum = 0.0;
    for (int i = 0; i < _cart.length; i++) {
      if (excludeIndex != null && i == excludeIndex) continue;
      final it = _cart[i];
      if (it.product.id == productId && it.variationId == variationId) {
        final effectiveQty =
            it.quantity > 0 ? (it.quantity + it.bonusQuantity) : it.quantity;
        sum += effectiveQty * it.unitMultiplier;
      }
    }
    return sum;
  }

  String? _checkCartBaseQtyError(
    CartItem item,
    int index,
    double newQty,
    double newMultiplier,
  ) {
    if (widget.settings.allowOverselling ||
        !item.product.manageStock ||
        item.isReturnItem) {
      return null;
    }
    final maxStock = _maxStockForCartItem(item);
    final otherBase = _cartBaseQtyForId(
      item.product.id,
      item.variationId,
      excludeIndex: index,
    );
    final mult = newMultiplier > 0 ? newMultiplier : 1.0;
    final effectiveBonus = item.manualBonusOverride
        ? item.bonusQuantity
        : (widget.settings.enableBonusSystem && newQty > 0
            ? item.product.calculateAutoBonus(newQty)
            : 0.0);
    final neededBase = otherBase + ((newQty + effectiveBonus) * mult);
    if (neededBase > maxStock + 0.0001) {
      final availStr = maxStock == maxStock.roundToDouble()
          ? maxStock.toInt().toString()
          : maxStock.toStringAsFixed(2);
      final reqStr = neededBase == neededBase.roundToDouble()
          ? neededBase.toInt().toString()
          : neededBase.toStringAsFixed(2);
      return 'Insufficient stock for ${item.displayName}: available $availStr ${item.product.unit}, needed $reqStr ${item.product.unit}.';
    }
    return null;
  }

  bool _canApplyCartBaseQty(
    CartItem item,
    int index,
    double newQty,
    double newMultiplier,
  ) {
    final err = _checkCartBaseQtyError(item, index, newQty, newMultiplier);
    if (err != null) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: const Color(0xFFEF4444),
          duration: const Duration(seconds: 2),
        ),
      );
      return false;
    }
    return true;
  }

  void _onCartItemUnitChanged(CartItem item, int index, Unit u) {
    final curName =
        (item.selectedUnitName ?? item.product.unit).toLowerCase().trim();
    if (curName == u.actualName.toLowerCase().trim() &&
        (item.unitMultiplier - u.baseUnitMultiplier).abs() < 0.0001) {
      return;
    }
    if (!u.allowDecimal && item.quantity != item.quantity.roundToDouble()) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cannot switch to "${u.actualName}": decimal quantity (${item.quantity}) is not allowed for this unit.',
          ),
          backgroundColor: const Color(0xFFEF4444),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    if (!_canApplyCartBaseQty(
        item, index, item.quantity, u.baseUnitMultiplier)) {
      return;
    }
    ref.read(cartProvider.notifier).changeItemUnit(
          index,
          u.actualName,
          u.baseUnitMultiplier,
        );
  }

  Widget _buildCartItemUnitDropdown(CartItem item, int index, bool isDark) {
    final cacheKey = _productUnitCacheKey(item.product);
    final currentUnitLabel =
        (item.selectedUnitName ?? item.product.unit).trim();

    return FutureBuilder<List<Unit>>(
      future: _getCachedConversionUnits(item.product),
      initialData: _conversionUnitsCache[cacheKey],
      builder: (ctx, snapshot) {
        final units = snapshot.data ?? const <Unit>[];
        if (units.length <= 1) {
          // Single-unit product: subtle inline unit pill (low visual clutter)
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1E293B).withValues(alpha: 0.7)
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              currentUnitLabel.isNotEmpty ? currentUnitLabel : 'Pc',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
          );
        }

        // Multi-unit product: Ultimate POS style Material 3 inline menu
        final group = ref.watch(cartProvider).activeCustomerGroup;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 118),
          child: SmartPopupMenu<Unit>(
            tooltip: PosLocalization.trParams(
              'Switch unit ({count} available)',
              {'count': '${units.length}'},
            ),
            minWidth: 256,
            maxWidth: 320,
            maxHeight: 300,
            alignmentOffset: const Offset(0, 4),
            onSelected: (u) => _onCartItemUnitChanged(item, index, u),
            items: units.map((u) {
              final isCur = currentUnitLabel.toLowerCase() ==
                  u.actualName.toLowerCase().trim();
              final rawRate = item.basePrice * u.baseUnitMultiplier;
              final rate =
                  group != null ? group.applyPricing(rawRate) : rawRate;
              final multLabel = u.baseUnitMultiplier == 1.0
                  ? 'Base (1x)'
                  : '${u.baseUnitMultiplier == u.baseUnitMultiplier.roundToDouble() ? u.baseUnitMultiplier.toInt() : u.baseUnitMultiplier}x ${item.product.unit}';
              return SmartPopupMenuItem<Unit>(
                value: u,
                isSelected: isCur,
                child: SizedBox(
                  width: 228,
                  child: Row(
                    children: [
                      Icon(
                        isCur
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked,
                        size: 16,
                        color: isCur
                            ? const Color(0xFF10B981)
                            : (isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              u.actualName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight:
                                    isCur ? FontWeight.bold : FontWeight.w600,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              multLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        CurrencyFormatter.exact((rate).toDouble(),
                            currency: widget.settings.currencySymbol),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.45),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      currentUnitLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? const Color(0xFF93C5FD)
                            : const Color(0xFF2563EB),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 13,
                    color: isDark
                        ? const Color(0xFF93C5FD)
                        : const Color(0xFF2563EB),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showItemDiscountDialog(CartItem item, int index) {
    PosOrderAdjustmentDialogs.showItemDiscount(
      context,
      ref: ref,
      item: item,
      index: index,
      settings: widget.settings,
      getDaysUntilExpiry: _getDaysUntilExpiry,
    );
  }

  Future<void> _showOrderTaxDialog() async {
    if (!widget.settings.isTaxEnabled) return;
    return PosOrderAdjustmentDialogs.showOrderTax(
      context,
      ref: ref,
      settings: widget.settings,
      dbFuture: _dbFuture,
      taxRates: _taxRates,
      taxGroups: _taxGroups,
      onTaxesLoaded: (rates, groups) {
        if (mounted) {
          setState(() {
            _taxRates = rates;
            _taxGroups = groups;
          });
        }
      },
    );
  }

  void _showShippingDialog() {
    PosOrderAdjustmentDialogs.showShipping(
      context,
      ref: ref,
      settings: widget.settings,
    );
  }

  int? _getDaysUntilExpiry(String? expiryDate) =>
      calculateDaysUntilExpiry(expiryDate);

  bool _isControlledDrug(dynamic item) =>
      PosVariationPharmaDialogs.isControlledDrug(item);

  Future<Map<String, dynamic>?> _showNarcoticPrescriptionDialog(
          List<CartItem> controlledItems) =>
      PosVariationPharmaDialogs.showNarcoticPrescription(
        context,
        controlledItems: controlledItems,
        isCurrentCustomerWalkIn: _isCurrentCustomerWalkIn,
        selectedCustomer: _selectedCustomer,
      );

  Future<void> _showNarcoticRegisterDialog() =>
      PosVariationPharmaDialogs.showNarcoticRegister(
        context,
        settings: widget.settings,
      );

  Future<ProductVariation?> _showVariationSelectorDialog(
    Product product,
    List<ProductVariation> variations,
  ) =>
      PosVariationPharmaDialogs.showVariationSelector(
        context,
        product: product,
        variations: variations,
        settings: widget.settings,
      );

  Future<ProductSerialBatch?> _showFefoBatchSelectorDialog(
    Product product,
    List<ProductSerialBatch> batches,
  ) =>
      PosVariationPharmaDialogs.showFefoBatchSelector(
        context,
        product: product,
        batches: batches,
        settings: widget.settings,
        getDaysUntilExpiry: _getDaysUntilExpiry,
      );

  Future<void> _addToCart(
    Product product, {
    ProductVariation? preselectedVariation,
  }) async {
    ProductVariation? chosen = preselectedVariation;
    if (product.isVariable && chosen == null && product.id != null) {
      final db = await _dbFuture;
      final variations = await db.getProductVariations(product.id!);
      if (!mounted) return;
      if (variations.isNotEmpty) {
        chosen = await _showVariationSelectorDialog(product, variations);
        if (chosen == null || !mounted) return;
      }
    }

    final effectiveStock = chosen?.stockQuantity ??
        (product.id != null &&
                _locationStocksCacheLocationId == _selectedLocationId &&
                _locationStocks.containsKey(product.id!)
            ? _locationStocks[product.id!]!
            : await _stockAtSelectedLocation(product));
    if (!mounted) return;
    final labelName =
        chosen != null ? '${product.name} (${chosen.name})' : product.name;
    final addBonus = widget.settings.enableBonusSystem
        ? product.calculateAutoBonus(1.0)
        : 0.0;
    final alreadyInCart = _cartBaseQtyFor(product, chosen);
    if (!widget.settings.allowOverselling &&
        product.manageStock &&
        (effectiveStock <= 0 ||
            alreadyInCart + 1.0 + addBonus > effectiveStock)) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            effectiveStock <= 0
                ? '$labelName is OUT OF STOCK!'
                : 'Insufficient stock for $labelName (Available: ${effectiveStock.toStringAsFixed(effectiveStock % 1 == 0 ? 0 : 2)}).',
          ),
          backgroundColor: const Color(0xFFEF4444),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    String? selectedBatchNumber = product.batchNumber;
    String? selectedExpiryDate = product.expiryDate;

    ProductSerialBatch? selectedBatch;
    if (product.id != null) {
      final activeBatches =
          (_locationStocksCacheLocationId == _selectedLocationId &&
                  _locationActiveBatches.containsKey(product.id!))
              ? _locationActiveBatches[product.id!]!
              : await _activeBatchesAtSelectedLocation(product);
      if (!mounted) return;
      if (activeBatches.isNotEmpty) {
        if (activeBatches.length > 1) {
          final chosenBatch =
              await _showFefoBatchSelectorDialog(product, activeBatches);
          if (!mounted || chosenBatch == null) return;
          selectedBatch = chosenBatch;
          selectedBatchNumber = chosenBatch.batchNumber;
          selectedExpiryDate = chosenBatch.expiryDate.isNotEmpty
              ? chosenBatch.expiryDate
              : product.expiryDate;
        } else {
          selectedBatch = activeBatches.first;
          selectedBatchNumber = activeBatches.first.batchNumber;
          selectedExpiryDate = activeBatches.first.expiryDate.isNotEmpty
              ? activeBatches.first.expiryDate
              : product.expiryDate;
        }
      }
    }

    final effectiveExpiry = (selectedExpiryDate ?? '').isNotEmpty
        ? selectedExpiryDate
        : product.expiryDate;
    final expDays = _getDaysUntilExpiry(effectiveExpiry);
    if (widget.settings.isPharmacy && expDays != null && expDays < 0) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.block_rounded,
                color: Color(0xFFDC2626), size: 48),
            title: const Text('DISPENSING HARD STOP',
                style: TextStyle(
                    color: Color(0xFFDC2626), fontWeight: FontWeight.w900)),
            content: Text(
              'Cannot dispense ${product.name}.\n\n'
              'Expiry Date: $effectiveExpiry ($expDays days expired).\n\n'
              'Under Pharmacy Regulations & Patient Safety Law, dispensing expired medicine is strictly prohibited. Please quarantine this inventory immediately.',
              style: const TextStyle(fontSize: 13.5),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Acknowledge & Block'),
              ),
            ],
          ),
        );
      }
      return;
    }

    if (expDays != null && expDays <= 60) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            expDays < 0
                ? 'WARNING: ${product.name} is EXPIRED ($effectiveExpiry)!'
                : 'NOTICE: ${product.name} nearing expiry ($expDays days left • $effectiveExpiry).',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor:
              expDays < 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    if (!mounted) return;
    ref.read(cartProvider.notifier).addProduct(
          product,
          variation: chosen,
          batchNumber: selectedBatchNumber,
          expiryDate: selectedExpiryDate,
          customUnitPrice: widget.settings.isPharmacy &&
                  selectedBatch != null &&
                  selectedBatch.sellingPrice > 0
              ? selectedBatch.sellingPrice
              : null,
          selectedBatchNumber: selectedBatchNumber,
        );
    _applyProductTaxIfConfigured(product);
    _checkAndApplyNearExpiryDiscount(product, selectedExpiryDate);
    PosSoundService.playAddProduct(enabled: widget.settings.enablePosSounds);
    _evaluatePromotionalPricing(product);
    _refreshRestaurantServiceChargeIfDineIn();
    _selectAddedCartLine(product, chosen);
    _refocusBarcodeIfEnabled();
  }

  void _checkAndApplyNearExpiryDiscount(Product product, String? expiryDate) {
    if (!widget.settings.isPharmacy && !widget.settings.isBatchExpiryEnabled) {
      return;
    }
    final targetExp = expiryDate ?? product.expiryDate;
    final expDays = _getDaysUntilExpiry(targetExp);
    if (expDays == null || expDays <= 0 || expDays > 60) return;

    // 40% clearance discount if <= 30 days, 20% near-expiry discount if <= 60 days
    final discPercent = expDays <= 30 ? 40.0 : 20.0;
    final cart = ref.read(cartProvider);
    final idx = cart.items.lastIndexWhere((it) => it.product.id == product.id);
    if (idx != -1) {
      ref
          .read(cartProvider.notifier)
          .setItemDiscount(idx, 'percentage', discPercent);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.discount_rounded,
                    color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '⚡ Auto-applied ${discPercent.toInt()}% Near-Expiry Clearance Discount for ${product.name} ($expDays days left • $targetExp)!',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFFD97706),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  void _syncDiningModeServiceCharge(String mode) {
    if (!widget.settings.isRestaurantEnabled) return;
    if (mode == 'Dine-In') {
      final subtotal = ref.read(cartProvider).salesSubtotal;
      final serviceCharge = (subtotal * 0.05).roundToDouble();
      ref.read(cartProvider.notifier).setShippingCharge(serviceCharge);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Dine-In mode: 5% Service Charge (${CurrencyFormatter.exact((serviceCharge).toDouble(), currency: widget.settings.currencySymbol)}) applied to order.'),
            backgroundColor: const Color(0xFFEA580C),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else {
      ref.read(cartProvider.notifier).setShippingCharge(0.0);
    }
  }

  void _refreshRestaurantServiceChargeIfDineIn() {
    if (widget.settings.isRestaurantEnabled && _diningMode == 'Dine-In') {
      final subtotal = ref.read(cartProvider).salesSubtotal;
      final serviceCharge = (subtotal * 0.05).roundToDouble();
      ref.read(cartProvider.notifier).setShippingCharge(serviceCharge);
    }
  }

  void _evaluatePromotionalPricing(Product product) {
    final cart = ref.read(cartProvider);
    final idx = cart.items.lastIndexWhere((it) => it.product.id == product.id);
    if (idx == -1) return;
    final item = cart.items[idx];

    final promo = PromotionsService.instance;

    // 1. Check Happy Hour auto-application ONLY if enabled by owner and cart discount not manually set
    if (!_manualOrderDiscountOverride &&
        promo.isHappyHourEnabled &&
        promo.isHappyHourActive() &&
        cart.discountValue == 0) {
      ref
          .read(cartProvider.notifier)
          .setOrderDiscount('percentage', promo.happyHourDiscountPercent);
    }

    // 2. Check Tiered Volume Pricing (bulk discounts) ONLY if enabled
    if (promo.isTieredPricingEnabled) {
      final volDiscount = promo.getVolumeDiscountPercent(item.quantity);
      if (volDiscount > 0) {
        ref
            .read(cartProvider.notifier)
            .setItemDiscount(idx, 'percentage', volDiscount);
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.stacked_line_chart_rounded,
                      color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '🎉 Bulk Volume Discount: ${volDiscount.toInt()}% OFF applied for ${item.quantity.toInt()}x ${product.name}!',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF6366F1),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
    }

    // 3. Check BOGO (Buy X Get Y) ONLY if enabled
    if (promo.isBogoEnabled) {
      final freeUnits = promo.calculateBogoFreeUnits(item.quantity);
      final lineGross = item.quantity * item.unitPrice;
      if (freeUnits > 0 && lineGross > 0) {
        final bogoSavings =
            promo.calculateBogoSavings(item.unitPrice, item.quantity);
        final effDiscountPercent = (bogoSavings / lineGross) * 100.0;
        ref
            .read(cartProvider.notifier)
            .setItemDiscount(idx, 'percentage', effDiscountPercent);
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.card_giftcard_rounded,
                      color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '🎁 ${promo.bogoRuleName}: $freeUnits free item(s) discounted on ${product.name}!',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF10B981),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    }
  }

  // ignore: unused_element
  void _showPromotionsDialog() {
    final currentUser = AuthService.currentUser;
    if (currentUser != null && !currentUser.isSuperAdmin) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Access Denied: Only Super Admin / Owner can configure promotional discount rules.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final promo = PromotionsService.instance;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isHhNow = promo.isHappyHourActive();

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.campaign_rounded,
                      color: Color(0xFF6366F1), size: 22),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Promotions, BOGO & Tiered Pricing',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      Text('Enterprise automated discount rules',
                          style: TextStyle(fontSize: 11, color: Colors.grey)),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Section 1: Happy Hour
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isHhNow
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
                            : (isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isHhNow
                              ? const Color(0xFFF59E0B)
                              : (isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.local_fire_department_rounded,
                                      size: 18,
                                      color: isHhNow
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFF6366F1)),
                                  const SizedBox(width: 8),
                                  const Text('Time-Bound Happy Hours',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                ],
                              ),
                              Switch(
                                value: promo.isHappyHourEnabled,
                                activeThumbColor: const Color(0xFFF59E0B),
                                onChanged: (val) {
                                  setDlgState(
                                      () => promo.isHappyHourEnabled = val);
                                  promo.saveSettings();
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Active Window: ${promo.happyHourStartHour}:00 to ${promo.happyHourEndHour}:00 • Discount: ${promo.happyHourDiscountPercent.toInt()}% OFF',
                            style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: isHhNow
                                  ? const Color(0xFFF59E0B)
                                      .withValues(alpha: 0.2)
                                  : Colors.grey.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              isHhNow
                                  ? '🔥 CURRENTLY ACTIVE (Auto-applied to cart)'
                                  : 'Inactive right now (starts at ${promo.happyHourStartHour}:00)',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: isHhNow
                                    ? const Color(0xFFD97706)
                                    : Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Section 2: BOGO
                    Container(
                      padding: const EdgeInsets.all(12),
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
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.card_giftcard_rounded,
                                      size: 18, color: Color(0xFF10B981)),
                                  SizedBox(width: 8),
                                  Text('Buy X Get Y (BOGO) Rules',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                ],
                              ),
                              Switch(
                                value: promo.isBogoEnabled,
                                activeThumbColor: const Color(0xFF10B981),
                                onChanged: (val) {
                                  setDlgState(() => promo.isBogoEnabled = val);
                                  promo.saveSettings();
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${promo.bogoRuleName}: Buy ${promo.bogoBuyQty} items, get ${promo.bogoGetQty} free unit automatically.',
                            style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Section 3: Tiered Volume Pricing
                    Container(
                      padding: const EdgeInsets.all(12),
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
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.stacked_line_chart_rounded,
                                      size: 18, color: Color(0xFF6366F1)),
                                  SizedBox(width: 8),
                                  Text('Tiered Volume Bulk Discounts',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                ],
                              ),
                              Switch(
                                value: promo.isTieredPricingEnabled,
                                activeThumbColor: const Color(0xFF6366F1),
                                onChanged: (val) {
                                  setDlgState(
                                      () => promo.isTieredPricingEnabled = val);
                                  promo.saveSettings();
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ...promo.volumeTiers.map((t) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '• ${t.minQty}${t.maxQty != null ? ' - ${t.maxQty}' : '+'} units in cart line',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    Text(
                                      '${t.discountPercent.toInt()}% Discount',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF6366F1)),
                                    ),
                                  ],
                                ),
                              )),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.flash_on_rounded, size: 16),
                label: const Text('Apply Happy Hour Discount to Cart'),
                onPressed: () {
                  ref.read(cartProvider.notifier).setOrderDiscount(
                      'percentage', promo.happyHourDiscountPercent);
                  Navigator.pop(ctx);
                  AppToast.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Applied ${promo.happyHourDiscountPercent.toInt()}% Happy Hour order discount to current cart!'),
                      backgroundColor: const Color(0xFFF59E0B),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _refocusBarcodeIfEnabled() {
    if (widget.settings.autoFocusBarcodeSearch && mounted) {
      _searchFocusNode.requestFocus();
    }
  }

  int? get _effectiveSelectedCartIndex {
    if (_cart.isEmpty) return null;
    if (_selectedCartIndex != null &&
        _selectedCartIndex! >= 0 &&
        _selectedCartIndex! < _cart.length) {
      return _selectedCartIndex!;
    }
    return _cart.length - 1;
  }

  void _selectCartIndex(int? index, {bool scroll = false}) {
    if (!mounted) return;
    final next = _cart.isEmpty
        ? null
        : (index == null ? _cart.length - 1 : index.clamp(0, _cart.length - 1));
    if (_selectedCartIndex != next) {
      setState(() => _selectedCartIndex = next);
    }
    if (scroll && next != null && _cartScrollController.hasClients) {
      final targetOffset = (next * 64.0).clamp(
        0.0,
        _cartScrollController.position.maxScrollExtent,
      );
      _cartScrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    }
  }

  void _selectAddedCartLine(Product product, ProductVariation? variation) {
    final items = ref.read(cartProvider).items;
    if (items.isEmpty) {
      _selectCartIndex(null);
      return;
    }
    final matchIdx = items.lastIndexWhere(
      (it) => it.product.id == product.id && it.variationId == variation?.id,
    );
    _selectCartIndex(matchIdx >= 0 ? matchIdx : items.length - 1, scroll: true);
  }

  List<Product> _currentSearchDropdownDisplayList() {
    final queryLower = _searchController.text.trim().toLowerCase();
    if (queryLower.isEmpty) return const [];
    return _products.where((p) {
      return p.name.toLowerCase().contains(queryLower) ||
          p.sku.toLowerCase().contains(queryLower) ||
          p.barcode.toLowerCase().contains(queryLower);
    }).toList();
  }

  void _dismissActiveOverlays() {
    _closeProductDropdown();
    _closeCustomerDropdown();
  }

  Widget _buildDismissActions({required Widget child}) {
    return Actions(
      actions: <Type, Action<Intent>>{
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            _focusProductSearchField();
            return null;
          },
        ),
      },
      child: child,
    );
  }

  void _focusProductSearchField({bool selectAll = false}) {
    _dismissActiveOverlays();
    if (!mounted) return;
    _searchFocusNode.requestFocus();
    if (selectAll && _searchController.text.isNotEmpty) {
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchController.text.length,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
      if (selectAll && _searchController.text.isNotEmpty) {
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      }
    });
  }

  Future<void> _openQuickCreateCatalogProductDialog({
    String initialQuery = '',
  }) async {
    _dismissActiveOverlays();
    await PosItemEntryDialogs.showQuickCreateCatalogProduct(
      context,
      settings: widget.settings,
      dbFuture: _dbFuture,
      selectedLocationId: _selectedLocationId,
      initialQuery: initialQuery,
      onProductCreated: (created, billQty) async {
        _searchController.clear();
        _dismissActiveOverlays();
        if (!mounted) return;
        if (created.id != null) {
          _locationStocks[created.id!] = created.stockQuantity;
          _locationActiveBatches[created.id!] = const [];
          _locationSellingPrices.remove(created.id!);
          _locationStocksCacheLocationId = _selectedLocationId;
        }
        if (billQty > 0) {
          await _addToCartWithQuantity(created, billQty);
        }
        await _reloadCatalogFromScratch();
        if (!mounted) return;
        _refocusBarcodeIfEnabled();
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Added "${created.name}" (${created.unit}) to Products & Cart!',
            ),
            backgroundColor: const Color(0xFF059669),
            duration: const Duration(seconds: 2),
          ),
        );
      },
    );
  }

  Future<void> _startVoiceSearch() async {
    if (!widget.settings.enableVoiceSearch || _isVoiceListening || !mounted) {
      return;
    }
    setState(() => _isVoiceListening = true);
    try {
      final result = await PosVoiceSearchService.listenOnce(
        productHints: _products.map((p) => p.name).toList(),
      );
      if (!mounted) return;
      if (result.hasMatch) {
        _searchController.text = result.text;
        _searchController.selection = TextSelection.fromPosition(
          TextPosition(offset: _searchController.text.length),
        );
        _searchHighlightIndex = 0;
        _searchDropdownArrowUsed = false;
        _applyProductFilter(immediate: true);
        _showOrUpdateProductDropdown();
        _searchFocusNode.requestFocus();
      } else if (result.errorMessage != null) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(result.errorMessage!),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isVoiceListening = false);
      }
    }
  }

  void _toggleProductPanelVisibility() {
    setState(() {
      _showProductPanel = !_showProductPanel;
    });
    _refocusBarcodeIfEnabled();
    _dbFuture.then((dbService) async {
      try {
        await dbService.db.rawUpdate(
          'UPDATE business_settings SET show_pos_product_panel = ?',
          [_showProductPanel ? 1 : 0],
        );
      } catch (_) {}
    });
    if (mounted) {
      AppToast.of(context).hideCurrentSnackBar();
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _showProductPanel
                ? 'Product Grid & Catalog Visible [Ctrl+B]'
                : 'Superstore Barcode Mode: Full-Screen Cart & Quick Scan [Ctrl+B]',
          ),
          backgroundColor: _showProductPanel
              ? const Color(0xFF4F46E5)
              : const Color(0xFF0D9488),
          duration: const Duration(milliseconds: 1400),
        ),
      );
    }
  }

  double _cartBaseQtyFor(Product product, ProductVariation? variation) {
    return _cart
        .where((item) =>
            item.product.id != null &&
            item.product.id == product.id &&
            item.variationId == variation?.id)
        .fold<double>(
            0.0,
            (sum, item) =>
                sum +
                ((item.quantity > 0
                        ? (item.quantity + item.bonusQuantity)
                        : item.quantity) *
                    item.unitMultiplier));
  }

  void _tryIncrementCartItem(int index) {
    if (index < 0 || index >= _cart.length) return;
    final item = _cart[index];
    if (!widget.settings.allowOverselling &&
        item.product.manageStock &&
        !item.isReturnItem) {
      final step = (item.quantity < 1 && item.quantity >= 0.25) ? 0.25 : 1.0;
      final nextQty = item.quantity + step;
      final nextBonus = item.manualBonusOverride
          ? item.bonusQuantity
          : (widget.settings.enableBonusSystem && nextQty > 0
              ? item.product.calculateAutoBonus(nextQty)
              : 0.0);
      final addBase =
          ((nextQty + nextBonus) - (item.quantity + item.bonusQuantity)) *
              item.unitMultiplier;
      final maxStock = _maxStockForCartItem(item);
      final existingBase = _cartBaseQtyForId(item.product.id, item.variationId);
      if (existingBase + addBase > maxStock + 0.0001) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stock limit reached for ${item.displayName} (${maxStock.toStringAsFixed(maxStock % 1 == 0 ? 0 : 2)} ${item.product.unit} available).',
            ),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 2),
          ),
        );
        return;
      }
    }
    ref.read(cartProvider.notifier).incrementQuantity(index);
    _selectCartIndex(index);
    _evaluatePromotionalPricing(item.product);
    _applyPromoDiscountIfApplicable(ref.read(cartProvider).items);
    _refreshRestaurantServiceChargeIfDineIn();
  }

  void _decrementCartItem(int index) {
    if (index < 0 || index >= _cart.length) return;
    final product = _cart[index].product;
    ref.read(cartProvider.notifier).decrementQuantity(index);
    final updatedItems = ref.read(cartProvider).items;
    _selectCartIndex(updatedItems.isEmpty ? null : index);
    if (updatedItems.any((it) => it.product.id == product.id)) {
      _evaluatePromotionalPricing(product);
    }
    _applyPromoDiscountIfApplicable(updatedItems);
    _refreshRestaurantServiceChargeIfDineIn();
  }

  void _removeCartItem(int index) {
    if (index < 0 || index >= _cart.length) return;
    ref.read(cartProvider.notifier).removeAt(index);
    final updatedItems = ref.read(cartProvider).items;
    _selectCartIndex(updatedItems.isEmpty ? null : index);
    _applyPromoDiscountIfApplicable(updatedItems);
    _refreshRestaurantServiceChargeIfDineIn();
  }

  void _applyProductTaxIfConfigured(Product product) {
    if (!widget.settings.isTaxEnabled) return;
    final snap = ref.read(cartProvider);
    if (snap.selectedTaxGroup != null ||
        snap.selectedTaxRate != null ||
        snap.orderTax > 0) {
      return;
    }
    if (product.taxGroupId != null) {
      final grp = _taxGroups
          .where((g) => g.id == product.taxGroupId)
          .cast<TaxGroup?>()
          .firstOrNull;
      if (grp != null) {
        ref.read(cartProvider.notifier).applyTaxGroup(grp, _taxRates);
        return;
      }
    }
    if (product.taxRateId != null) {
      final rate = _taxRates
          .where((r) => r.id == product.taxRateId)
          .cast<TaxRate?>()
          .firstOrNull;
      if (rate != null) {
        ref.read(cartProvider.notifier).applyTaxRate(rate);
      }
    }
  }

  Future<void> _addToCartWithQuantity(
    Product product,
    double qty, {
    ProductVariation? preselectedVariation,
  }) async {
    ProductVariation? chosen = preselectedVariation;
    if (product.isVariable && chosen == null && product.id != null) {
      final db = await _dbFuture;
      final variations = await db.getProductVariations(product.id!);
      if (!mounted) return;
      if (variations.isNotEmpty) {
        chosen = await _showVariationSelectorDialog(product, variations);
        if (chosen == null || !mounted) return;
      }
    }

    if (qty != qty.roundToDouble()) {
      final units = await _getCachedConversionUnits(product);
      if (units.isNotEmpty && !units.first.allowDecimal) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Decimal quantity ($qty) is not allowed for "${product.name}" (${units.first.actualName}).',
              ),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final effectiveStock = chosen?.stockQuantity ??
        (product.id != null &&
                _locationStocksCacheLocationId == _selectedLocationId &&
                _locationStocks.containsKey(product.id!)
            ? _locationStocks[product.id!]!
            : await _stockAtSelectedLocation(product));
    if (!mounted) return;
    final labelName =
        chosen != null ? '${product.name} (${chosen.name})' : product.name;
    final addBonus = widget.settings.enableBonusSystem
        ? product.calculateAutoBonus(qty)
        : 0.0;
    final alreadyInCart = _cartBaseQtyFor(product, chosen);
    if (!widget.settings.allowOverselling &&
        product.manageStock &&
        (effectiveStock <= 0 ||
            alreadyInCart + qty + addBonus > effectiveStock)) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            effectiveStock <= 0
                ? '$labelName is OUT OF STOCK!'
                : 'Insufficient stock for $labelName (Available: ${effectiveStock.toStringAsFixed(effectiveStock % 1 == 0 ? 0 : 2)}).',
          ),
          backgroundColor: const Color(0xFFEF4444),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    String? selectedBatchNumber = product.batchNumber;
    String? selectedExpiryDate = product.expiryDate;
    ProductSerialBatch? selectedBatch;
    if (product.id != null) {
      final activeBatches =
          (_locationStocksCacheLocationId == _selectedLocationId &&
                  _locationActiveBatches.containsKey(product.id!))
              ? _locationActiveBatches[product.id!]!
              : await _activeBatchesAtSelectedLocation(product);
      if (!mounted) return;
      if (activeBatches.isNotEmpty) {
        if (activeBatches.length > 1) {
          final chosenBatch =
              await _showFefoBatchSelectorDialog(product, activeBatches);
          if (!mounted || chosenBatch == null) return;
          selectedBatch = chosenBatch;
          selectedBatchNumber = chosenBatch.batchNumber;
          selectedExpiryDate = chosenBatch.expiryDate.isNotEmpty
              ? chosenBatch.expiryDate
              : product.expiryDate;
        } else {
          selectedBatch = activeBatches.first;
          selectedBatchNumber = selectedBatch.batchNumber;
          selectedExpiryDate = selectedBatch.expiryDate.isNotEmpty
              ? selectedBatch.expiryDate
              : product.expiryDate;
        }
      }
    }

    final effectiveExpiry = (selectedExpiryDate ?? '').isNotEmpty
        ? selectedExpiryDate
        : product.expiryDate;
    final expDays = _getDaysUntilExpiry(effectiveExpiry);
    if (widget.settings.isPharmacy && expDays != null && expDays < 0) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.block_rounded,
                color: Color(0xFFDC2626), size: 48),
            title: const Text('DISPENSING HARD STOP',
                style: TextStyle(
                    color: Color(0xFFDC2626), fontWeight: FontWeight.w900)),
            content: Text(
              'Cannot dispense ${product.name}.\n\n'
              'Expiry Date: $effectiveExpiry ($expDays days expired).\n\n'
              'Under Pharmacy Regulations & Patient Safety Law, dispensing expired medicine is strictly prohibited. Please quarantine this inventory immediately.',
              style: const TextStyle(fontSize: 13.5),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Acknowledge & Block'),
              ),
            ],
          ),
        );
      }
      return;
    }

    if (expDays != null && expDays <= 60) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            expDays < 0
                ? 'WARNING: ${product.name} is EXPIRED ($effectiveExpiry)!'
                : 'NOTICE: ${product.name} nearing expiry ($expDays days left • $effectiveExpiry).',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor:
              expDays < 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    ref.read(cartProvider.notifier).addProduct(
          product,
          quantity: qty,
          variation: chosen,
          mergeByUnitPrice: true,
          batchNumber: selectedBatchNumber,
          expiryDate: selectedExpiryDate,
          customUnitPrice: widget.settings.isPharmacy &&
                  selectedBatch != null &&
                  selectedBatch.sellingPrice > 0
              ? selectedBatch.sellingPrice
              : null,
          selectedBatchNumber: selectedBatchNumber,
        );
    _applyProductTaxIfConfigured(product);
    _checkAndApplyNearExpiryDiscount(product, selectedExpiryDate);
    PosSoundService.playAddProduct(enabled: widget.settings.enablePosSounds);
    _evaluatePromotionalPricing(product);
    _refreshRestaurantServiceChargeIfDineIn();
    _selectAddedCartLine(product, chosen);
    _refocusBarcodeIfEnabled();
  }

  void _onBarcodeSubmitted(String code) async {
    final raw = code.trim();
    if (raw.isEmpty) return;

    final parsedPrefix = PosTerminalScreen.parseBarcodeQuantityPrefix(raw);
    final qtyMultiplier = parsedPrefix.quantity;
    final cleanCode = parsedPrefix.code;

    // 0. Superstore Multi-Counter Bill Token Recall (e.g. TKN-123456 or TK-123456)
    if (cleanCode.toUpperCase().startsWith('TKN-') ||
        cleanCode.toUpperCase().startsWith('TK-') ||
        cleanCode.toUpperCase().startsWith('TOKEN-')) {
      final tokenRecalled = await _recallTokenBillByCode(cleanCode);
      if (tokenRecalled) {
        _searchController.clear();
        _applyProductFilter(immediate: true);
        _refocusBarcodeIfEnabled();
        return;
      }
    }

    // 0. Electronic Weight/Price-Scale Barcode Parsing (EAN-13 20/02 weight or 21..29 price)
    final scale = PosTerminalScreen.parseScaleBarcode(cleanCode);
    if (scale != null) {
      final db = await _dbFuture;
      Product? scaleItem = _products.cast<Product?>().firstWhere(
            (p) =>
                p!.sku.toLowerCase().contains(scale.itemCode.toLowerCase()) ||
                p.barcode.toLowerCase().contains(scale.itemCode.toLowerCase()),
            orElse: () => null,
          );
      if (scaleItem == null) {
        final fallback = await db.getProductsPaged(
          search: scale.itemCode,
          pageSize: 5,
          includeTotalCount: false,
        );
        scaleItem = fallback.items.isNotEmpty ? fallback.items.first : null;
      }

      if (scaleItem != null) {
        final computedQty = scale.isPriceEmbedded
            ? (scaleItem.sellingPrice > 0
                ? double.parse(
                    (scale.value / scaleItem.sellingPrice).toStringAsFixed(3),
                  )
                : 1.0)
            : scale.value;
        await _addToCartWithQuantity(scaleItem, computedQty * qtyMultiplier);
        _searchController.clear();
        _applyProductFilter(immediate: true);
        _searchFocusNode.requestFocus();
        if (!mounted) return;
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              scale.isPriceEmbedded
                  ? 'Scale Price parsed: ${scaleItem.name} — ${computedQty.toStringAsFixed(3)} ${scaleItem.unit}'
                  : 'Weight-Scale parsed: ${scaleItem.name} — ${computedQty.toStringAsFixed(3)} kg',
            ),
            backgroundColor: const Color(0xFF059669),
            duration: const Duration(milliseconds: 1500),
          ),
        );
        return;
      }
    }

    // 1. Live Primary Server check first for Secondary LAN Terminals, then local DB lookup
    final db = await _dbFuture;
    (Product, ProductVariation?)? dbMatch;
    if (widget.settings.isLanSecondaryTerminal &&
        widget.settings.serverHost.trim().isNotEmpty &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      final remote =
          await LanRealtimeService.instance.fetchLiveProductByCode(cleanCode);
      if (remote.reachable && remote.product != null) {
        dbMatch = (remote.product!, remote.variation);
      }
    }
    dbMatch ??= await db.getProductWithMatchedVariationByCode(cleanCode);
    if (dbMatch != null) {
      if (qtyMultiplier != 1.0) {
        await _addToCartWithQuantity(
          dbMatch.$1,
          qtyMultiplier,
          preselectedVariation: dbMatch.$2,
        );
      } else {
        await _addToCart(dbMatch.$1, preselectedVariation: dbMatch.$2);
      }
      _searchController.clear();
      _applyProductFilter(immediate: true);
      _refocusBarcodeIfEnabled();
    } else {
      final list = _currentSearchDropdownDisplayList();
      if (qtyMultiplier == 1.0 && list.isNotEmpty) {
        final idx = _searchHighlightIndex.clamp(0, list.length - 1);
        final picked = list[idx];
        await _addToCart(picked);
        _searchController.clear();
        _applyProductFilter(immediate: true);
        _refocusBarcodeIfEnabled();
        return;
      }
      _applyProductFilter(immediate: true);
      if (mounted) {
        AppToast.of(context).hideCurrentSnackBar();
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('"$cleanCode" not found in Products.'),
            duration: const Duration(seconds: 4),
            action: SnackBarAction(
              label: 'Quick Create',
              textColor: const Color(0xFF6EE7B7),
              onPressed: () =>
                  _openQuickCreateCatalogProductDialog(initialQuery: cleanCode),
            ),
          ),
        );
      }
    }
  }

  // Quick Price & Stock Lookup (Ctrl+L) without adding to active cart
  void _openPriceCheckDialog() {
    _dismissActiveOverlays();
    PosPriceCheckDialogs.showQuickPriceCheck(
      context,
      initialProducts: _products,
      settings: widget.settings,
      dbFuture: _dbFuture,
      onAddToCart: (p) => _addToCart(p),
    );
  }

  // Industry POS Extensions
  Future<void> _openDiningTablePickerDialog() async {
    final db = await _dbFuture;
    final tables = await db.getRestaurantTables();
    if (!mounted) return;

    final tableList = tables.isNotEmpty
        ? tables
        : List.generate(
            8,
            (i) => {
              'name': 'Table ${i + 1}',
              'section': 'Main Dining',
              'capacity': 4,
              'status': 'vacant',
            },
          );

    String tempMode = _diningMode;
    String tempTable = _selectedTable;
    final waiterCtrl = TextEditingController(text: _assignedWaiter);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.restaurant_menu_rounded,
                    color: Color(0xFFEA580C)),
                const SizedBox(width: 10),
                Text(
                    PosLocalization.tr('Order Type, Dining Table & Waiter',
                        settings: widget.settings),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                          value: 'Dine-In',
                          icon: const Icon(Icons.table_restaurant_rounded,
                              size: 16),
                          label: Text(PosLocalization.tr('Dine-In',
                              settings: widget.settings))),
                      ButtonSegment(
                          value: 'Takeaway',
                          icon: const Icon(Icons.takeout_dining_rounded,
                              size: 16),
                          label: Text(PosLocalization.tr('Takeaway',
                              settings: widget.settings))),
                      ButtonSegment(
                          value: 'Delivery',
                          icon: const Icon(Icons.delivery_dining_rounded,
                              size: 16),
                          label: Text(PosLocalization.tr('Delivery',
                              settings: widget.settings))),
                    ],
                    selected: {tempMode},
                    onSelectionChanged: (s) => setDlg(() => tempMode = s.first),
                  ),
                  if (tempMode == 'Dine-In') ...[
                    const SizedBox(height: 14),
                    Text(
                        PosLocalization.tr('Select Table',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: tableList.map((t) {
                        final tName = t['name']?.toString() ?? 'Table';
                        final status = t['status']?.toString() ?? 'vacant';
                        final isSelected = tempTable == tName;
                        final isOccupied = status == 'occupied';
                        return InkWell(
                          onTap: () => setDlg(() => tempTable = tName),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFEA580C)
                                  : (isOccupied
                                      ? const Color(0xFFFEF3C7)
                                      : (isDark
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFFF8FAFC))),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFFEA580C)
                                    : (isOccupied
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFFE2E8F0)),
                              ),
                            ),
                            child: Text(
                              isOccupied ? '$tName (Busy)' : tName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isSelected
                                    ? Colors.white
                                    : (isOccupied
                                        ? const Color(0xFF92400E)
                                        : (isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A))),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: waiterCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Waiter / Server Name',
                      isDense: true,
                      prefixIcon: Icon(Icons.person_outline, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white),
                onPressed: () {
                  setState(() {
                    _diningMode = tempMode;
                    _selectedTable =
                        tempMode == 'Dine-In' ? tempTable : tempMode;
                    _assignedWaiter = waiterCtrl.text.trim().isEmpty
                        ? 'Waiter 1'
                        : waiterCtrl.text.trim();
                  });
                  Navigator.pop(ctx);
                  _syncDiningModeServiceCharge(_diningMode);
                },
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openKotDialog() {
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
            content: Text('Cart is empty! Add food items first.'),
            backgroundColor: Colors.orange),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (_) => KotTicketDialog(
        table: _selectedTable,
        waiter: _assignedWaiter,
        diningMode: _diningMode,
        items: List.from(_cart),
        settings: widget.settings,
      ),
    );
  }

  // ignore: unused_element
  Future<void> _openSolarBundleDialog() async {
    final db = await _dbFuture;
    final prods = (await db.getProductsPaged(
      page: 1,
      pageSize: 300,
      includeTotalCount: false,
    ))
        .items;
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => SolarBundleDialog(
        settings: widget.settings,
        products: prods,
        onBundleSelected: (bundleItems) {
          ref.read(cartProvider.notifier).addBundleItems(bundleItems);
        },
      ),
    );
  }

  Future<void> _openImeiModal() async {
    final targetProd = _cart.isNotEmpty
        ? _cart.last.product
        : Product(
            name: 'Mobile Phone Device',
            sku: 'MOB-GEN',
            barcode: 'MOB-GEN',
            purchasePrice: 40000.0,
            sellingPrice: 50000.0,
            stockQuantity: 10.0,
          );
    List<ProductSerialBatch> availableSerials = const [];
    if (targetProd.id != null) {
      final db = await _dbFuture;
      availableSerials = await db.getProductSerialsBatches(
        targetProd.id!,
        status: 'in_stock',
      );
    }
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => ImeiPickerDialog(
        product: targetProd,
        serials: availableSerials,
        onSerialSelected: (imei) {
          AppToast.of(context).showSnackBar(
            SnackBar(
                content: Text('Attached IMEI/Serial: $imei to sale invoice!'),
                backgroundColor: const Color(0xFF4F46E5)),
          );
        },
      ),
    );
  }

  // Calculations delegated cleanly to immutable CartState
  double get _calculatedDiscount => ref.read(cartProvider).calculatedDiscount;
  double get _subtotal => ref.read(cartProvider).subtotal;
  double get _grandTotal => ref.read(cartProvider).grandTotal;
  double get _totalQuantity => ref.read(cartProvider).totalQuantity;

  void _applyPromoDiscountIfApplicable(List<CartItem> items) {
    if (_manualOrderDiscountOverride || _discountRules.isEmpty) return;
    final eval = DiscountRule.evaluateCart(
      rules: _discountRules,
      items: items,
      locationId: _selectedLocationId,
    );
    final notifier = ref.read(cartProvider.notifier);
    if (eval.hasDiscount) {
      final current = ref.read(cartProvider);
      if (current.discountType != 'fixed' ||
          (current.discountValue - eval.discountAmount).abs() > 0.01) {
        notifier.setOrderDiscount('fixed', eval.discountAmount);
      }
      if (_appliedPromoRuleName != eval.appliedRuleNames.join(', ')) {
        setState(
            () => _appliedPromoRuleName = eval.appliedRuleNames.join(', '));
      }
    } else if (_appliedPromoRuleName.isNotEmpty) {
      notifier.setOrderDiscount('fixed', 0.0);
      setState(() => _appliedPromoRuleName = '');
    }
  }

  // Checkout Actions
  Future<void> _processCheckout({
    required String paymentMethod,
    required double paidAmount,
    required double tendered,
    required double changeReturn,
    required String paymentStatus,
    String saleStatus = 'final',
    String note = '',
    List<Map<String, dynamic>>? splitTenders,
    double loyaltyDiscount = 0.0,
    double redeemedPoints = 0.0,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String chequeDocumentPath = '',
    String? representativeName,
  }) async {
    if (_isSubmittingCheckout) return;
    _isSubmittingCheckout = true;
    try {
      final requiredPerm =
          saleStatus == 'quotation' ? 'quotation.manage' : 'sale.create';
      final currentUser = AuthService.currentUser;
      if (currentUser != null && !currentUser.hasPermission(requiredPerm)) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saleStatus == 'quotation'
                  ? 'Permission Denied: Missing quotation.manage authorization.'
                  : 'Permission Denied: Missing sale.create authorization.',
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      if (_cart.isEmpty) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
              content: Text('Please add items to cart before checkout!'),
              backgroundColor: Colors.orange),
        );
        return;
      }

      if (widget.settings.isPharmacy) {
        final expiredItems = _cart.where((it) {
          final days = _getDaysUntilExpiry(it.expiryDate);
          return days != null && days < 0;
        }).toList();
        if (expiredItems.isNotEmpty) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              icon: const Icon(Icons.block_rounded,
                  color: Color(0xFFDC2626), size: 48),
              title: const Text('DISPENSING HARD STOP: Expired Drugs in Cart',
                  style: TextStyle(
                      color: Color(0xFFDC2626), fontWeight: FontWeight.bold)),
              content: Text(
                'Checkout is blocked because the following drug(s) have expired:\n\n'
                '${expiredItems.map((e) => '• ${e.displayName} (Exp: ${e.expiryDate})').join('\n')}\n\n'
                'Please remove expired items from the cart to proceed with checkout.',
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Understood'),
                ),
              ],
            ),
          );
          return;
        }
      }

      Map<String, dynamic>? narcoticPrescriptionData;
      if (widget.settings.isPharmacy) {
        final controlled = _cart.where((it) => _isControlledDrug(it)).toList();
        if (controlled.isNotEmpty) {
          if (!mounted) return;
          final presc = await _showNarcoticPrescriptionDialog(controlled);
          if (presc == null) {
            // Cashier aborted entering doctor/prescription data
            return;
          }
          narcoticPrescriptionData = presc;
        }
      }

      final db = await _dbFuture;

      // Ensure Cash Register is open before finalizing sale
      if (saleStatus == 'final' &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        final activeReg = await db.getActiveRegister();
        if (activeReg == null) {
          if (!mounted) return;
          final opened = await showDialog<bool>(
            context: context,
            barrierDismissible: true,
            builder: (ctx) => OpenRegisterDialog(
              settings: widget.settings,
              isDismissible: true,
              onOpened: () {
                unawaited(ref.read(activeRegisterProvider.notifier).refresh());
              },
            ),
          );
          if (opened != true) {
            if (mounted) {
              AppToast.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                      'A cash register shift must be open before finalizing sales!'),
                  backgroundColor: Colors.orange,
                ),
              );
            }
            return;
          }
        }
      }

      final now = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
      final invoiceNo = _resumedInvoiceNo ?? '';

      final rawNetBill =
          double.parse((_grandTotal - loyaltyDiscount).toStringAsFixed(2));
      final isNegativeExchange = rawNetBill < 0;
      final exchangeRefundAmt = isNegativeExchange ? rawNetBill.abs() : 0.0;
      final finalBillTotal = isNegativeExchange ? 0.0 : rawNetBill;
      final resolvedPaidAmount = isNegativeExchange
          ? 0.0
          : paidAmount.clamp(0.0, double.infinity).toDouble();
      final resolvedPayStatus = isNegativeExchange ? 'paid' : paymentStatus;
      final resolvedRefundMethod =
          paymentMethod == 'credit' ? 'credit_note' : paymentMethod;

      // Loyalty points rewards calculation (1 point per 100 Rs spent, never negative)
      final earnedPoints = (!_isCurrentCustomerWalkIn &&
              _selectedCustomer?.id != null &&
              resolvedPaidAmount > 0)
          ? (resolvedPaidAmount / 100).floorToDouble()
          : 0.0;

      if (redeemedPoints > 0 || earnedPoints > 0) {
        final loyaltySummary =
            'Loyalty Rewards: ${redeemedPoints > 0 ? "Redeemed ${redeemedPoints.round()} pts (-${CurrencyFormatter.exact((loyaltyDiscount).toDouble(), currency: widget.settings.currencySymbol)}). " : ""}Earned +${earnedPoints.round()} pts';
        note = note.isEmpty ? loyaltySummary : '$note • $loyaltySummary';
      }
      if (isNegativeExchange && exchangeRefundAmt > 0) {
        final exchangeSummary =
            'Exchange Net Refund: ${CurrencyFormatter.exact((exchangeRefundAmt).toDouble(), currency: widget.settings.currencySymbol)} (${resolvedRefundMethod.toUpperCase()})';
        note = note.isEmpty ? exchangeSummary : '$note • $exchangeSummary';
      }

      final totalDiscount = _calculatedDiscount + loyaltyDiscount;
      final cartSnapshot = ref.read(cartProvider);
      final commAgent = _selectedCommissionAgent;
      final commPct = commAgent?.commissionPercent ?? 0.0;
      final commAmt =
          (commAgent != null && commPct > 0 && saleStatus == 'final')
              ? double.parse(
                  ((finalBillTotal * commPct) / 100.0).toStringAsFixed(2))
              : 0.0;

      final effectiveCustomerName = (_isCurrentCustomerWalkIn &&
              _customWalkInNameCtrl.text.trim().isNotEmpty)
          ? _customWalkInNameCtrl.text.trim()
          : (_selectedCustomer?.name ?? 'Walk-in Customer');

      final taxableBase = cartSnapshot.grossAfterDiscount;
      final resolvedTaxRate = cartSnapshot.selectedTaxGroup != null
          ? cartSnapshot.selectedTaxGroup!.computeEffectiveRate(_taxRates)
          : (cartSnapshot.selectedTaxRate?.amount ??
              (_orderTax > 0 && taxableBase > 0
                  ? double.parse(
                      ((_orderTax / taxableBase) * 100.0).toStringAsFixed(2))
                  : 0.0));

      final effectiveRepresentative =
          (representativeName ?? _representativeNameCtrl.text).trim();

      final sale = Sale(
        invoiceNo: invoiceNo,
        customerId: _selectedCustomer?.id,
        customerName: effectiveCustomerName,
        locationId: _selectedLocationId,
        subtotal: _subtotal,
        discount: totalDiscount,
        taxAmount: _orderTax,
        taxRate: resolvedTaxRate,
        shipping: _shippingCharge,
        totalAmount: finalBillTotal,
        paidAmount: resolvedPaidAmount,
        paymentMethod: paymentMethod,
        paymentStatus: resolvedPayStatus,
        saleStatus: saleStatus,
        note: note,
        createdAt: now,
        commissionAgentId: commAgent?.id,
        commissionAgentName: commAgent?.name ?? '',
        commissionPercent: commPct,
        commissionAmount: commAmt,
        representativeName: effectiveRepresentative,
        taxGroupId: cartSnapshot.selectedTaxGroup?.id,
        taxBreakdownJson: cartSnapshot.taxBreakdown.isNotEmpty
            ? jsonEncode(cartSnapshot.taxBreakdown)
            : '',
        convertedFromQuotationId: _resumedConvertedFromQuotationId,
        convertedFromOrderId: _resumedConvertedFromOrderId,
      );

      final prevBalanceBeforeSale = _selectedCustomer?.balance ?? 0.0;
      final Sale completedSale;
      if (_resumedSaleId != null) {
        completedSale = await db.updateSale(
          saleId: _resumedSaleId!,
          sale: sale,
          items: List.from(_cart),
          splitTenders: isNegativeExchange ? null : splitTenders,
          chequeNumber: chequeNumber.trim().isNotEmpty
              ? chequeNumber
              : _resumedChequeNumber,
          bankName: bankName.trim().isNotEmpty ? bankName : _resumedBankName,
          chequeDueDate: chequeDueDate.trim().isNotEmpty
              ? chequeDueDate
              : _resumedChequeDueDate,
          chequeDocumentPath: chequeDocumentPath.trim().isNotEmpty
              ? chequeDocumentPath
              : _resumedChequeDocumentPath,
          pointsRedeemed: redeemedPoints.round(),
          pointsEarned: earnedPoints.round(),
          netExchangeRefund: exchangeRefundAmt,
          exchangeRefundMethod: resolvedRefundMethod,
        );
      } else if (widget.settings.isLanSecondaryTerminal &&
          widget.settings.serverHost.trim().isNotEmpty &&
          saleStatus == 'final' &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        final remoteRes = await LanRealtimeService.instance.pushOrderToPrimary(
          sale: sale,
          items: List.from(_cart),
          splitTenders: isNegativeExchange ? null : splitTenders,
          chequeNumber: chequeNumber,
          bankName: bankName,
          chequeDueDate: chequeDueDate,
          chequeDocumentPath: chequeDocumentPath,
          pointsRedeemed: redeemedPoints.round(),
          pointsEarned: earnedPoints.round(),
        );
        if (remoteRes.success && remoteRes.invoiceNo != null) {
          final primarySale = Sale.fromMap({
            ...sale.toMap(),
            'invoice_no': remoteRes.invoiceNo!,
          });
          completedSale = await db.createSale(
            sale: primarySale,
            items: List.from(_cart),
            splitTenders: isNegativeExchange ? null : splitTenders,
            chequeNumber: chequeNumber,
            bankName: bankName,
            chequeDueDate: chequeDueDate,
            chequeDocumentPath: chequeDocumentPath,
            pointsRedeemed: redeemedPoints.round(),
            pointsEarned: earnedPoints.round(),
            enforceStock: false,
            netExchangeRefund: exchangeRefundAmt,
            exchangeRefundMethod: resolvedRefundMethod,
          );
        } else if ((remoteRes.error ?? '')
            .toLowerCase()
            .contains('insufficient stock')) {
          if (mounted) {
            AppToast.of(context).showSnackBar(
              SnackBar(
                content: Text(remoteRes.error!),
                backgroundColor: const Color(0xFFEF4444),
              ),
            );
          }
          return;
        } else {
          completedSale = await db.createSale(
            sale: sale,
            items: List.from(_cart),
            splitTenders: isNegativeExchange ? null : splitTenders,
            chequeNumber: chequeNumber,
            bankName: bankName,
            chequeDueDate: chequeDueDate,
            chequeDocumentPath: chequeDocumentPath,
            pointsRedeemed: redeemedPoints.round(),
            pointsEarned: earnedPoints.round(),
            enforceStock: !widget.settings.allowOverselling,
            netExchangeRefund: exchangeRefundAmt,
            exchangeRefundMethod: resolvedRefundMethod,
          );
          if (mounted) {
            AppToast.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'LAN Main Server offline: bill saved to local counter queue.'),
                backgroundColor: Color(0xFFD97706),
              ),
            );
          }
        }
      } else {
        completedSale = await db.createSale(
          sale: sale,
          items: List.from(_cart),
          splitTenders: isNegativeExchange ? null : splitTenders,
          chequeNumber: chequeNumber,
          bankName: bankName,
          chequeDueDate: chequeDueDate,
          chequeDocumentPath: chequeDocumentPath,
          pointsRedeemed: redeemedPoints.round(),
          pointsEarned: earnedPoints.round(),
          enforceStock: !widget.settings.allowOverselling,
          netExchangeRefund: exchangeRefundAmt,
          exchangeRefundMethod: resolvedRefundMethod,
        );
      }

      if (narcoticPrescriptionData != null) {
        for (final item in _cart.where((it) => _isControlledDrug(it))) {
          await db.addNarcoticPrescription({
            'sale_id': completedSale.id,
            'invoice_no': completedSale.invoiceNo,
            'product_id': item.product.id,
            'product_name': item.product.name,
            'quantity': item.quantity,
            'patient_name': narcoticPrescriptionData['patient_name'],
            'patient_cnic': narcoticPrescriptionData['patient_cnic'] ?? '',
            'patient_phone': narcoticPrescriptionData['patient_phone'] ?? '',
            'doctor_name': narcoticPrescriptionData['doctor_name'],
            'doctor_license_no':
                narcoticPrescriptionData['doctor_license_no'] ?? '',
            'clinic_hospital':
                narcoticPrescriptionData['clinic_hospital'] ?? '',
            'prescription_date':
                narcoticPrescriptionData['prescription_date'] ??
                    DateTime.now().toIso8601String().substring(0, 10),
            'dispensed_at': DateTime.now().toIso8601String(),
          });
        }
      }

      if (mounted) {
        PosSoundService.playSaleComplete(
            enabled: widget.settings.enablePosSounds);
        ref.read(cartProvider.notifier).clear(resetHistory: true);
        setState(() {
          _resumedSaleId = null;
          _resumedInvoiceNo = null;
          _resumedChequeNumber = '';
          _resumedBankName = '';
          _resumedChequeDueDate = '';
          _resumedChequeDocumentPath = '';
          _resumedConvertedFromQuotationId = null;
          _resumedConvertedFromOrderId = null;
          _appliedPromoRuleName = '';
          _manualOrderDiscountOverride = false;
        });
        _loadInitialData();
        _refocusBarcodeIfEnabled();

        if (saleStatus == 'draft') {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded,
                      color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Text(
                      'Draft #${completedSale.invoiceNo} saved! You can resume it anytime from Sales > Drafts.'),
                ],
              ),
              backgroundColor: const Color(0xFF0284C7),
            ),
          );
        } else {
          final prevBalance = prevBalanceBeforeSale;
          if (saleStatus == 'final' && widget.settings.autoPrintReceipt) {
            if (widget.settings.posDefaultPrintFormat == 'thermal') {
              // Dispatch background ESC/POS receipt print when configured.
              ThermalPrinterService.printSaleReceipt(
                sale: completedSale,
                settings: widget.settings,
                tenderedAmount: tendered,
                changeReturn: changeReturn,
                customerPreviousBalance: prevBalance,
              ).catchError((Object err, StackTrace st) {
                AppLogger.warning(
                  'PosTerminalScreen',
                  'Auto-print ESC/POS failed for ${completedSale.invoiceNo}',
                  err,
                  st,
                );
                return false;
              });
            } else {
              // Dispatch background A4 / normal invoice print when configured.
              final paperSize =
                  widget.settings.posDefaultPrintFormat.toLowerCase() == 'a4'
                      ? 'a4'
                      : (widget.settings.receiptPaperSize.isNotEmpty
                          ? widget.settings.receiptPaperSize
                          : 'a4');
              final html = PrintService.generateSaleInvoiceHtml(
                sale: completedSale,
                settings: widget.settings,
                tenderedAmount: tendered,
                changeReturn: changeReturn,
                paperSizeOverride: paperSize,
                customerPreviousBalance: prevBalance,
              );
              unawaited(
                PrintService.printHtmlDocument(
                  settings: widget.settings,
                  htmlContent: html,
                  title: 'Invoice_${completedSale.invoiceNo}',
                  paperSize: paperSize,
                  showDialogPrompt: false,
                  pdfFallback: () => PdfExportService.generateSalePdf(
                    sale: completedSale,
                    settings: widget.settings,
                    paperSizeOverride: paperSize.toLowerCase().contains('58')
                        ? '58mm'
                        : (paperSize.toLowerCase().contains('80')
                            ? '80mm'
                            : 'a4'),
                    customerPreviousBalance: prevBalance,
                  ),
                ).catchError((Object err, StackTrace st) {
                  AppLogger.warning(
                    'PosTerminalScreen',
                    'Auto-print A4/HTML failed for ${completedSale.invoiceNo}',
                    err,
                    st,
                  );
                  return const PrintDispatchResult(
                    printed: false,
                    error: 'Auto-print failed',
                  );
                }),
              );
            }
          }
          if (completedSale.id != null) {
            _syncCustomerDisplay(
              cartSnapshot,
              status: 'completed',
              paid: (saleStatus == 'quotation') ? 0.0 : tendered,
              change: (saleStatus == 'quotation') ? 0.0 : changeReturn,
            );
          }
          final walkInPhone = _customWalkInPhoneCtrl.text.trim();
          final walkInAddress = _customWalkInAddressCtrl.text.trim();
          _customWalkInNameCtrl.clear();
          _customWalkInPhoneCtrl.clear();
          _customWalkInAddressCtrl.clear();
          _representativeNameCtrl.clear();
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => ReceiptDialog(
              sale: completedSale,
              settings: widget.settings,
              tenderedAmount: (saleStatus == 'quotation') ? 0.0 : tendered,
              changeReturn: (saleStatus == 'quotation') ? 0.0 : changeReturn,
              customerPreviousBalance: prevBalance,
              customCustomerPhone: walkInPhone.isNotEmpty ? walkInPhone : null,
              customCustomerAddress:
                  walkInAddress.isNotEmpty ? walkInAddress : null,
            ),
          ).then((_) {
            if (mounted) {
              _focusProductSearchField();
            }
          });
        }
      }
    } catch (e, st) {
      AppLogger.error(
        'PosTerminalScreen',
        'Failed processing checkout',
        e,
        st,
      );
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PosLocalization.trParams(
                'Failed to complete sale: {error}',
                {'error': '$e'},
                settings: widget.settings,
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } finally {
      _isSubmittingCheckout = false;
    }
  }

  bool get _isCurrentCustomerWalkIn {
    if (_selectedCustomer == null || _selectedCustomer!.id == null) return true;
    if (_selectedCustomer!.isDefaultWalkIn) return true;
    final name = _selectedCustomer!.name.toLowerCase().trim();
    return name.contains('walk-in') ||
        name.contains('walk in') ||
        name == 'cash customer' ||
        name.contains('walkin');
  }

  void _quickCashCheckout() {
    _dismissActiveOverlays();
    if (_isSubmittingCheckout) return;
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            PosLocalization.tr(
              'Cart is empty! Add products first',
              settings: widget.settings,
            ),
          ),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    if (widget.settings.isPharmacy) {
      final expiredItems = _cart.where((it) {
        final days = _getDaysUntilExpiry(it.expiryDate);
        return days != null && days < 0;
      }).toList();
      if (expiredItems.isNotEmpty) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.block_rounded,
                color: Color(0xFFDC2626), size: 48),
            title: const Text('DISPENSING HARD STOP: Expired Drugs in Cart',
                style: TextStyle(
                    color: Color(0xFFDC2626), fontWeight: FontWeight.bold)),
            content: Text(
              'Quick checkout is blocked because the following drug(s) have expired:\n\n'
              '${expiredItems.map((e) => '• ${e.displayName} (Exp: ${e.expiryDate})').join('\n')}\n\n'
              'Please remove expired items from the cart.',
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Understood'),
              ),
            ],
          ),
        );
        return;
      }
    }

    if (_isCurrentCustomerWalkIn &&
        widget.settings.promptWalkinCustomerName &&
        _customWalkInNameCtrl.text.trim().isEmpty) {
      _showPromptWalkInNameDialog(onApplied: () {
        if (_customWalkInNameCtrl.text.trim().isNotEmpty) {
          _quickCashCheckout();
        }
      });
      return;
    }

    if (_grandTotal < -0.005) {
      _promptNegativeExchangeRefund();
      return;
    }

    if (!widget.settings.confirmBeforeCashSale) {
      _processCheckout(
        paymentMethod: 'cash',
        paidAmount: _grandTotal,
        tendered: _grandTotal,
        changeReturn: 0.0,
        paymentStatus: 'paid',
      );
      return;
    }

    _showCashSaleConfirmDialog();
  }

  Future<void> _showCashSaleConfirmDialog() async {
    _dismissActiveOverlays();
    final currency = widget.settings.currencySymbol;
    final total = _grandTotal;
    final initialText = total.toStringAsFixed(2);
    final tenderedCtrl = TextEditingController(text: initialText)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: initialText.length,
      );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    String? errorMsg;
    var submitted = false;

    final confirmed = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final parsed = double.tryParse(tenderedCtrl.text.trim()) ?? 0.0;
          final changeDue = (parsed - total) > 0 ? (parsed - total) : 0.0;

          void submitConfirm() {
            if (submitted || !ctx.mounted) return;
            final tendered = double.tryParse(tenderedCtrl.text.trim());
            if (tendered == null || tendered < total - 0.005) {
              setDlgState(() {
                errorMsg =
                    'Cash received must be at least ${CurrencyFormatter.exact(total, currency: '$currency ')}';
              });
              return;
            }
            submitted = true;
            Navigator.pop(ctx, tendered);
          }

          void setQuickAmount(double val) {
            final formatted = val.truncateToDouble() == val
                ? val.toInt().toString()
                : val.toStringAsFixed(2);
            setDlgState(() {
              tenderedCtrl.text = formatted;
              tenderedCtrl.selection = TextSelection(
                baseOffset: 0,
                extentOffset: formatted.length,
              );
              errorMsg = null;
            });
          }

          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.f2): submitConfirm,
              const SingleActivator(LogicalKeyboardKey.enter): submitConfirm,
              const SingleActivator(LogicalKeyboardKey.numpadEnter):
                  submitConfirm,
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  Navigator.pop(ctx),
            },
            child: AlertDialog(
              backgroundColor: cardBg,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.verified_rounded,
                        color: Color(0xFF16A34A), size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr('Confirm Cash Sale',
                              settings: widget.settings),
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: textPrimary),
                        ),
                        Text(
                          '${_selectedCustomer?.name ?? 'Walk-in Customer'} • ${_cart.length} item(s)',
                          style:
                              TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF064E3B).withValues(alpha: 0.45)
                            : const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF059669)
                              : const Color(0xFF86EFAC),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('NET PAYABLE',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? const Color(0xFF6EE7B7)
                                      : const Color(0xFF166534))),
                          Text(
                            CurrencyFormatter.exact(total,
                                currency: '$currency '),
                            style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF15803D)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Cash Received ($currency)',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: tenderedCtrl,
                      autofocus: true,
                      inputFormatters: InputValidators.decimalFormatters,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: textPrimary),
                      onChanged: (_) {
                        setDlgState(() => errorMsg = null);
                      },
                      onSubmitted: (_) => submitConfirm(),
                      decoration: InputDecoration(
                        errorText: errorMsg,
                        isDense: true,
                        filled: true,
                        fillColor:
                            isDark ? const Color(0xFF0F172A) : Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: borderColor),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: Text(
                              PosLocalization.tr('Exact',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () => setQuickAmount(total),
                        ),
                        for (final amt in const [500.0, 1000.0, 2000.0, 5000.0])
                          if (amt >= total)
                            ActionChip(
                              label: Text('$currency ${amt.toInt()}',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                              onPressed: () => setQuickAmount(amt),
                            ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                            PosLocalization.tr('Change Return:',
                                settings: widget.settings),
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: textSecondary)),
                        Text(
                          CurrencyFormatter.exact(changeDue,
                              currency: '$currency '),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                      PosLocalization.tr('Cancel [Esc]',
                          settings: widget.settings),
                      style: TextStyle(color: textSecondary)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                  ),
                  onPressed: submitConfirm,
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: Text(PosLocalization.tr('Confirm & Pay [Enter / F2]',
                      settings: widget.settings)),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (confirmed != null && mounted) {
      final change = (confirmed - total) > 0 ? (confirmed - total) : 0.0;
      _processCheckout(
        paymentMethod: 'cash',
        paidAmount: total,
        tendered: confirmed,
        changeReturn: change,
        paymentStatus: 'paid',
      );
    } else if (mounted) {
      _focusProductSearchField();
    }
  }

  void _quickCardCheckout() {
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Cart is empty! Add products first',
                settings: widget.settings)),
            backgroundColor: Colors.orange),
      );
      return;
    }

    if (_grandTotal < -0.005) {
      _promptNegativeExchangeRefund();
      return;
    }

    final isOffline = widget.settings.isOfflineOnly;
    final cardRefCtrl = TextEditingController();
    String selectedCardType = 'Visa / Mastercard';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Row(
            children: [
              const Icon(Icons.credit_card_rounded,
                  color: Color(0xFF4338CA), size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  PosLocalization.tr('Card Payment (Debit / Credit Card)',
                      settings: widget.settings),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isOffline)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).brightness == Brightness.dark
                          ? const Color(0xFF78350F).withValues(alpha: 0.35)
                          : const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: Theme.of(ctx).brightness == Brightness.dark
                              ? const Color(0xFFD97706)
                              : const Color(0xFFF59E0B)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.cloud_off_rounded,
                            color: Theme.of(ctx).brightness == Brightness.dark
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFFB45309),
                            size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            PosLocalization.tr(
                              'System is running offline. Swipe card on external bank EDC terminal and enter authorization code below.',
                              settings: widget.settings,
                            ),
                            style: TextStyle(
                                fontSize: 12,
                                color:
                                    Theme.of(ctx).brightness == Brightness.dark
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFF78350F),
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  '${PosLocalization.tr('TOTAL PAYABLE', settings: widget.settings)}: ${CurrencyFormatter.exact((_grandTotal).toDouble(), currency: widget.settings.currencySymbol)}',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Theme.of(ctx).brightness == Brightness.dark
                          ? Colors.white
                          : const Color(0xFF0F172A)),
                ),
                const SizedBox(height: 12),
                Text(
                  PosLocalization.tr('Bank Machine Slip # / Auth Code:*',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: cardRefCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'e.g. HBL-98124, MCB-4321, Alfalah Slip #',
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  PosLocalization.tr('Card Network:',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                SmartMenuDropdown<String>(
                  value: selectedCardType,
                  items: const [
                    'Visa / Mastercard',
                    'PayPak / 1Link',
                    'UnionPay',
                    'Other Bank EDC',
                  ],
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                  ),
                  labelBuilder: (val) =>
                      val == 'Other Bank EDC' ? 'Other Bank EDC Terminal' : val,
                  onChanged: (val) =>
                      setModalState(() => selectedCardType = val),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:
                  Text(PosLocalization.tr('Cancel', settings: widget.settings)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4338CA),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final ref = cardRefCtrl.text.trim();
                if (isOffline && ref.isEmpty) {
                  AppToast.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'Slip # or Auth Code is required for card checkout.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                  return;
                }
                Navigator.pop(ctx);
                _processCheckout(
                  paymentMethod: 'card',
                  paidAmount: _grandTotal,
                  tendered: _grandTotal,
                  changeReturn: 0.0,
                  paymentStatus: 'paid',
                  note: ref.isNotEmpty
                      ? 'Card Payment ($selectedCardType) - Auth/Slip #$ref'
                      : 'Card Payment ($selectedCardType)',
                );
              },
              child: Text(PosLocalization.tr('Complete Card Payment',
                  settings: widget.settings)),
            ),
          ],
        ),
      ),
    );
  }

  void _quickCreditCheckout() {
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Cart is empty! Add products first',
                settings: widget.settings)),
            backgroundColor: Colors.orange),
      );
      return;
    }

    if (_isCurrentCustomerWalkIn) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Row(
            children: [
              const Icon(Icons.block_rounded, color: Colors.red, size: 24),
              const SizedBox(width: 8),
              Text(
                PosLocalization.tr(
                    'Credit Sale Not Allowed for Walk-in Customer',
                    settings: widget.settings),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Text(
            PosLocalization.tr(
              'Walk-in cash customers do not have a credit ledger account. Credit sales require a registered customer.',
              settings: widget.settings,
            ),
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:
                  Text(PosLocalization.tr('Cancel', settings: widget.settings)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0038B8),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.person_search, size: 16),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(PosLocalization.tr('Select Customer',
                      settings: widget.settings)),
                  const SizedBox(width: 6),
                  _posShortcutBadge('F3',
                      onSolid: true,
                      isDark: Theme.of(context).brightness == Brightness.dark),
                ],
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _openCustomerSearchModal();
              },
            ),
          ],
        ),
      );
      return;
    }

    final creditLimit = _selectedCustomer?.creditLimit ?? 0.0;
    final currentBalance = _selectedCustomer?.balance ?? 0.0;
    final projectedBalance = currentBalance + _grandTotal;
    if (creditLimit > 0 && projectedBalance > creditLimit + 0.01) {
      final currency = widget.settings.currencySymbol;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: const Row(
            children: [
              Icon(Icons.credit_score_rounded,
                  color: Color(0xFFDC2626), size: 24),
              SizedBox(width: 8),
              Text('Credit Limit Exceeded',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Text(
            '${_selectedCustomer!.name} has a credit limit of ${CurrencyFormatter.exact((creditLimit).toDouble(), currency: currency)}.\n'
            'Current balance: ${CurrencyFormatter.exact((currentBalance).toDouble(), currency: currency)}\n'
            'Projected balance after this sale: ${CurrencyFormatter.exact((projectedBalance).toDouble(), currency: currency)}\n\n'
            'Please receive partial payment via Multiple Pay or increase the customer credit limit.',
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white),
              onPressed: () {
                Navigator.pop(ctx);
                _openPaymentModal();
              },
              child: const Text('Open Payment Modal'),
            ),
          ],
        ),
      );
      return;
    }

    _processCheckout(
      paymentMethod: 'credit',
      paidAmount: 0.0,
      tendered: 0.0,
      changeReturn: 0.0,
      paymentStatus: 'due',
      note: 'Credit sale (balance due on account)',
    );
  }

  void _handleMultiplePayClick() {
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
            content: Text('Cart is empty! Add products first.'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    _openPaymentModal();
  }

  Future<void> _promptNegativeExchangeRefund() async {
    final refundAmt = _grandTotal.abs();
    final isWalkIn = _isCurrentCustomerWalkIn || _selectedCustomer?.id == null;
    String selectedRefundMethod = 'cash';

    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Row(
            children: [
              Icon(Icons.currency_exchange_rounded,
                  color: Color(0xFFDC2626), size: 22),
              SizedBox(width: 8),
              Text('Exchange Refund Settlement',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Returned items exceed new purchases by ${CurrencyFormatter.exact((refundAmt).toDouble(), currency: widget.settings.currencySymbol)}. Select how to settle this refund:',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 14),
                SmartMenuDropdown<String>(
                  value: selectedRefundMethod,
                  items: [
                    'cash',
                    if (!isWalkIn) 'credit_note',
                    'bank_transfer',
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Refund Settlement Method',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  labelBuilder: (val) => switch (val) {
                    'credit_note' => 'Credit Note (Reduce Customer Balance)',
                    'bank_transfer' => 'Bank / Digital Refund',
                    _ => 'Cash Refund (Deduct from Cash Drawer)',
                  },
                  onChanged: (val) =>
                      setDlgState(() => selectedRefundMethod = val),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, selectedRefundMethod),
              child: Text(
                  'Confirm Refund (${CurrencyFormatter.exact((refundAmt).toDouble(), currency: widget.settings.currencySymbol)})'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != null && mounted) {
      await _processCheckout(
        paymentMethod: confirmed,
        paidAmount: 0.0,
        tendered: 0.0,
        changeReturn: refundAmt,
        paymentStatus: 'paid',
      );
    }
  }

  void _openPaymentModal() async {
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
            content: Text('Cart is empty! Add products first.'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    if (_grandTotal < 0) {
      await _promptNegativeExchangeRefund();
      return;
    }

    final isWalkIn = _isCurrentCustomerWalkIn;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => PaymentModal(
        grandTotal: _grandTotal,
        currencySymbol: widget.settings.currencySymbol,
        customerName: _selectedCustomer?.name ?? 'Walk-in Customer',
        isWalkIn: isWalkIn,
        customerCreditLimit: _selectedCustomer?.creditLimit ?? 0.0,
        customerCurrentBalance: _selectedCustomer?.balance ?? 0.0,
        customerLoyaltyPoints: _selectedCustomer?.loyaltyPoints ?? 0.0,
        currencyCode: widget.settings.currencyCode,
        multiCurrencyEnabled: widget.settings.isMultiCurrencyActive,
        availableRates: CurrencyRateService.parseRatesJson(
          widget.settings.exchangeRatesJson,
          widget.settings.currencyCode,
        ),
        settings: widget.settings,
        customWalkInName: _customWalkInNameCtrl.text.trim(),
        representativeName: _representativeNameCtrl.text.trim(),
      ),
    );

    if (result != null) {
      if (result['customWalkInName'] != null) {
        _customWalkInNameCtrl.text =
            (result['customWalkInName'] as String).trim();
      }
      if (result['representativeName'] != null) {
        _representativeNameCtrl.text =
            (result['representativeName'] as String).trim();
      }
      final splitTenders = (result['splitTenders'] as List<dynamic>?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          [];
      final loyaltyDiscount =
          (result['loyaltyDiscount'] as num?)?.toDouble() ?? 0.0;
      final redeemedPoints =
          (result['redeemedLoyaltyPoints'] as num?)?.toDouble() ?? 0.0;

      _processCheckout(
        paymentMethod: result['method'] as String,
        paidAmount: result['paidAmount'] as double,
        tendered: result['tendered'] as double,
        changeReturn: result['change'] as double,
        paymentStatus: result['paymentStatus'] as String,
        splitTenders: splitTenders.isNotEmpty ? splitTenders : null,
        note: result['note'] as String,
        loyaltyDiscount: loyaltyDiscount,
        redeemedPoints: redeemedPoints,
        chequeNumber: (result['chequeNumber'] as String?) ?? '',
        bankName: (result['bankName'] as String?) ?? '',
        chequeDueDate: (result['chequeDueDate'] as String?) ?? '',
        chequeDocumentPath: (result['paymentDocumentPath'] as String?) ??
            (result['chequeDocumentPath'] as String?) ??
            '',
        representativeName: result['representativeName'] as String?,
      );
    }
  }

  Future<void> _refreshParkedCounterQueue() async {
    try {
      final List<ParkedSale> list;
      if (widget.settings.isLanSecondaryTerminal &&
          widget.settings.serverHost.trim().isNotEmpty &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        list = await LanRealtimeService.instance.fetchCounterDrafts();
      } else {
        final db = await _dbFuture;
        list = await db.getParkedSales();
      }
      if (mounted) {
        setState(() => _parkedCount = list.length);
      }
    } catch (_) {}
  }

  Future<bool> _recallTokenBillByCode(String tokenCode) async {
    final clean = tokenCode.trim().toUpperCase();
    final db = await _dbFuture;
    final parkedList = await db.getParkedSales();

    ParkedSale? match;
    for (final p in parkedList) {
      final noteUpper = p.note.toUpperCase();
      if (noteUpper.contains(clean) ||
          'TKN-${p.id}' == clean ||
          'TK-${p.id}' == clean) {
        match = p;
        break;
      }
    }

    if (match == null && widget.settings.isLanSecondaryTerminal) {
      try {
        final lanQueue = await LanRealtimeService.instance.fetchCounterDrafts();
        for (final p in lanQueue) {
          final noteUpper = p.note.toUpperCase();
          if (noteUpper.contains(clean) || 'TKN-${p.id}' == clean) {
            match = p;
            break;
          }
        }
      } catch (_) {}
    }

    if (match != null) {
      ref.read(cartProvider.notifier).loadFromSaved(
            items: match.getItems(),
            discountType: match.discountType,
            discountValue: match.discountValue,
            orderTax: match.orderTax,
            shippingCharge: match.shippingCharge,
            isWholesaleMode: match.isWholesale,
            isTaxInclusive: match.isTaxInclusive,
          );

      final foundCust = match.customerId != null
          ? _customers.where((c) => c.id == match!.customerId)
          : _customers.where((c) => c.name == match!.customerName);
      if (foundCust.isNotEmpty) {
        setState(() => _selectedCustomer = foundCust.first);
      }

      if (match.id != null) {
        await db.deleteParkedSale(match.id!);
        await _refreshParkedCounterQueue();
      }

      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Token Bill Loaded into Cash Counter: ${match.note} (${match.getItems().length} items, Total: ${CurrencyFormatter.exact((match.total).toDouble(), currency: widget.settings.currencySymbol)})',
            ),
            backgroundColor: const Color(0xFF0D9488),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return true;
    }
    return false;
  }

  Future<void> _sendToCashCounterToken() async {
    if (_cart.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cart is empty! Add items before sending token.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final now = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    final tokenNum =
        'TKN-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
    final counterTag = widget.settings.branchName.trim().isNotEmpty
        ? widget.settings.branchName.trim()
        : 'Counter';
    final cartSnapshot = ref.read(cartProvider);
    final itemsMap = _cart.map((e) => e.toSavedStateMap()).toList();
    final parked = ParkedSale(
      customerId: _selectedCustomer?.id,
      customerName: _selectedCustomer?.name ?? 'Walk-in Customer',
      note: '$tokenNum • $counterTag',
      total: _grandTotal,
      createdAt: now,
      itemsJson: jsonEncode(itemsMap),
      discountType: cartSnapshot.discountType,
      discountValue: cartSnapshot.discountValue,
      orderTax: cartSnapshot.orderTax,
      shippingCharge: cartSnapshot.shippingCharge,
      isWholesale: cartSnapshot.isWholesaleMode,
      isTaxInclusive: cartSnapshot.isTaxInclusive,
      commissionAgentId: _selectedCommissionAgent?.id,
      commissionAgentName: _selectedCommissionAgent?.name ?? '',
    );

    if (widget.settings.isLanSecondaryTerminal &&
        widget.settings.serverHost.trim().isNotEmpty &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      final res = await LanRealtimeService.instance.pushCounterDraft(
        parked,
        counterName: counterTag,
      );
      if (!mounted) return;
      if (!res.success) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Main Payment Counter unreachable (${res.error ?? "network error"}). Bill kept in cart.'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
        return;
      }
    } else {
      final db = await _dbFuture;
      await db.parkSale(parked);
    }

    ref.read(cartProvider.notifier).clear();
    await _refreshParkedCounterQueue();
    _refocusBarcodeIfEnabled();
    if (!mounted) return;
    AppToast.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Sent to Cash Counter ($tokenNum) — Customer can pay at Main Counter!',
        ),
        backgroundColor: const Color(0xFF0D9488),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _suspendSale() async {
    if (_cart.isEmpty) return;
    final db = await _dbFuture;
    final now = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    final cartSnapshot = ref.read(cartProvider);

    final itemsMap = _cart.map((e) => e.toSavedStateMap()).toList();
    final parked = ParkedSale(
      customerId: _selectedCustomer?.id,
      customerName: _selectedCustomer?.name ?? 'Walk-in Customer',
      note: 'Held at ${DateFormat('hh:mm a').format(DateTime.now())}',
      total: _grandTotal,
      createdAt: now,
      itemsJson: jsonEncode(itemsMap),
      discountType: cartSnapshot.discountType,
      discountValue: cartSnapshot.discountValue,
      orderTax: cartSnapshot.orderTax,
      shippingCharge: cartSnapshot.shippingCharge,
      isWholesale: cartSnapshot.isWholesaleMode,
      isTaxInclusive: cartSnapshot.isTaxInclusive,
      commissionAgentId: _selectedCommissionAgent?.id,
      commissionAgentName: _selectedCommissionAgent?.name ?? '',
    );

    if (widget.settings.isLanSecondaryTerminal &&
        widget.settings.serverHost.trim().isNotEmpty &&
        !Platform.environment.containsKey('FLUTTER_TEST')) {
      final res = await LanRealtimeService.instance.pushCounterDraft(parked);
      if (!res.success) {
        await db.parkSale(parked);
      }
    } else {
      await db.parkSale(parked);
    }
    await _refreshParkedCounterQueue();

    ref.read(cartProvider.notifier).clear();

    if (mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Sale suspended ($_parkedCount held). Next customer can be served.'),
          backgroundColor: const Color(0xFFF59E0B),
        ),
      );
    }
    _refocusBarcodeIfEnabled();
  }

  void _openParkedSales() {
    _dismissActiveOverlays();
    showDialog(
      context: context,
      builder: (_) => ParkedSalesDialog(
        currencySymbol: widget.settings.currencySymbol,
        settings: widget.settings,
        onResumeSale: (parked) async {
          ref.read(cartProvider.notifier).loadFromSaved(
                items: parked.getItems(),
                discountType: parked.discountType,
                discountValue: parked.discountValue,
                orderTax: parked.orderTax,
                shippingCharge: parked.shippingCharge,
                isWholesaleMode: parked.isWholesale,
                isTaxInclusive: parked.isTaxInclusive,
              );
          final foundCust = parked.customerId != null
              ? _customers.where((c) => c.id == parked.customerId)
              : _customers.where((c) => c.name == parked.customerName);
          if (foundCust.isNotEmpty) {
            await _selectCustomer(foundCust.first, preserveCartPrices: true);
          }
          if (parked.commissionAgentId != null &&
              _commissionAgents.isNotEmpty) {
            final agent = _commissionAgents
                .where((a) => a.id == parked.commissionAgentId)
                .cast<CommissionAgent?>()
                .firstOrNull;
            if (agent != null && mounted) {
              setState(() => _selectedCommissionAgent = agent);
            }
          }
          await _refreshParkedCounterQueue();
        },
      ),
    );
  }

  Future<void> _loadResumedSale(Sale sale) async {
    final loadedItems = <CartItem>[];
    if (sale.items != null && sale.items!.isNotEmpty) {
      final db = await _dbFuture;
      for (final item in sale.items!) {
        Product? prod = _products.cast<Product?>().firstWhere(
              (p) => p!.id == item.productId,
              orElse: () => null,
            );
        if (prod == null && item.productId != null) {
          prod = await db.getProductById(item.productId!);
        }
        loadedItems.add(CartItem.fromSaleItem(item, prod));
      }
    }
    if (!mounted) return;

    final loadedTaxGroup = sale.taxGroupId != null
        ? _taxGroups
            .where((g) => g.id == sale.taxGroupId)
            .cast<TaxGroup?>()
            .firstOrNull
        : null;
    final loadedTaxRate = (loadedTaxGroup == null && sale.taxRate > 0)
        ? _taxRates
            .where((r) => (r.amount - sale.taxRate).abs() < 0.01)
            .cast<TaxRate?>()
            .firstOrNull
        : null;
    Contact? matchedCustomer;
    if (_customers.isNotEmpty && sale.customerId != null) {
      matchedCustomer = _customers.cast<Contact?>().firstWhere(
            (c) => c!.id == sale.customerId,
            orElse: () => null,
          );
    }
    final matchedGroup = matchedCustomer?.customerGroupId != null
        ? _customerGroups
            .where((g) => g.id == matchedCustomer!.customerGroupId)
            .cast<CustomerGroup?>()
            .firstOrNull
        : null;
    Map<int, double> groupPrices = const {};
    if (matchedGroup != null &&
        matchedGroup.priceCalculationType == 'selling_price_group' &&
        matchedGroup.sellingPriceGroupId != null) {
      final db = await _dbFuture;
      groupPrices =
          await db.getProductPricesForGroup(matchedGroup.sellingPriceGroupId!);
      if (!mounted) return;
    }

    CommissionAgent? matchedAgent;
    if (_commissionAgents.isNotEmpty) {
      if (sale.commissionAgentId != null) {
        matchedAgent = _commissionAgents
            .where((a) => a.id == sale.commissionAgentId)
            .cast<CommissionAgent?>()
            .firstOrNull;
      } else if (sale.commissionAgentName.trim().isNotEmpty) {
        final targetName = sale.commissionAgentName.trim().toLowerCase();
        matchedAgent = _commissionAgents
            .where((a) => a.name.trim().toLowerCase() == targetName)
            .cast<CommissionAgent?>()
            .firstOrNull;
      }
    }

    String loadedChequeNumber = '';
    String loadedBankName = '';
    String loadedChequeDueDate = '';
    String loadedChequeDocPath = '';
    if (sale.id != null) {
      final db = await _dbFuture;
      final ptRows = await db.db.query(
        'payment_transactions',
        where: "transaction_type IN ('sale', 'sale_return') AND parent_id = ?",
        whereArgs: [sale.id],
        orderBy: 'id DESC',
      );
      for (final ptRow in ptRows) {
        if (loadedChequeNumber.isEmpty) {
          loadedChequeNumber = (ptRow['cheque_number'] as String? ?? '').trim();
        }
        if (loadedBankName.isEmpty) {
          loadedBankName = (ptRow['bank_name'] as String? ?? '').trim();
        }
        if (loadedChequeDueDate.isEmpty) {
          loadedChequeDueDate =
              (ptRow['cheque_due_date'] as String? ?? '').trim();
        }
        if (loadedChequeDocPath.isEmpty) {
          loadedChequeDocPath =
              (ptRow['document_path'] as String? ?? '').trim();
        }
      }
      if (!mounted) return;
    }

    ref.read(cartProvider.notifier).loadFromSaved(
          items: loadedItems,
          discountValue: sale.discount,
          orderTax: sale.taxAmount,
          shippingCharge: sale.shipping,
          isTaxInclusive: loadedItems.isNotEmpty &&
              loadedItems.every((i) => i.taxInclusive),
          activeCustomerGroup: matchedGroup,
          sellingPriceGroupPrices: groupPrices,
          selectedTaxGroup: loadedTaxGroup,
          selectedTaxRate: loadedTaxRate,
          availableTaxRates: _taxRates,
          taxBreakdown: sale.taxBreakdownMap,
        );

    _representativeNameCtrl.text = sale.representativeName;
    setState(() {
      _resumedSaleId = sale.id;
      _resumedInvoiceNo = sale.invoiceNo;
      _resumedChequeNumber = loadedChequeNumber;
      _resumedBankName = loadedBankName;
      _resumedChequeDueDate = loadedChequeDueDate;
      _resumedChequeDocumentPath = loadedChequeDocPath;
      _resumedConvertedFromQuotationId = sale.convertedFromQuotationId;
      _resumedConvertedFromOrderId = sale.convertedFromOrderId;
      _selectedCommissionAgent = matchedAgent;

      if (matchedCustomer != null) {
        _selectedCustomer = matchedCustomer;
      }
    });

    AppToast.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Text(
                'Loaded ${sale.saleStatus.toUpperCase()} #${sale.invoiceNo} into Cart!'),
          ],
        ),
        backgroundColor: const Color(0xFF4F46E5),
      ),
    );
  }

  void _saveDraft() {
    _processCheckout(
      paymentMethod: 'none',
      paidAmount: 0.0,
      tendered: 0.0,
      changeReturn: 0.0,
      paymentStatus: 'due',
      saleStatus: 'draft',
      note: 'Temporary draft bill',
    );
  }

  void _saveQuotation() {
    _processCheckout(
      paymentMethod: 'none',
      paidAmount: 0.0,
      tendered: 0.0,
      changeReturn: 0.0,
      paymentStatus: 'due',
      saleStatus: 'quotation',
      note: 'Quotation estimate only',
    );
  }

  void _clearCart() {
    if (_cart.isEmpty) return;

    final currentUser = AuthService.currentUser;
    final canDeleteSale = currentUser?.hasPermission('sale.delete') ?? true;

    if (!canDeleteSale) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Permission Denied: Discarding active carts requires Manager or Owner authorization.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (!widget.settings.confirmBeforeCancelSale) {
      PosSoundService.playCancel(enabled: widget.settings.enablePosSounds);
      ref.read(cartProvider.notifier).clear();
      _representativeNameCtrl.clear();
      setState(() {
        _resumedSaleId = null;
        _resumedInvoiceNo = null;
        _resumedChequeNumber = '';
        _resumedBankName = '';
        _resumedChequeDueDate = '';
        _resumedChequeDocumentPath = '';
        _resumedConvertedFromQuotationId = null;
        _resumedConvertedFromOrderId = null;
      });
      _refocusBarcodeIfEnabled();
      return;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        title: Text('Cancel & Clear Cart?',
            style: TextStyle(color: textPrimary, fontWeight: FontWeight.bold)),
        content: Text(
            'Are you sure you want to discard all items in the current order?',
            style: TextStyle(color: textSecondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('No, Keep', style: TextStyle(color: textSecondary))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              PosSoundService.playCancel(
                  enabled: widget.settings.enablePosSounds);
              ref.read(cartProvider.notifier).clear();
              _representativeNameCtrl.clear();
              setState(() {
                _resumedSaleId = null;
                _resumedInvoiceNo = null;
                _resumedChequeNumber = '';
                _resumedBankName = '';
                _resumedChequeDueDate = '';
                _resumedChequeDocumentPath = '';
                _resumedConvertedFromQuotationId = null;
                _resumedConvertedFromOrderId = null;
              });
            },
            child: const Text('Yes, Clear Cart'),
          ),
        ],
      ),
    );
  }

  Future<void> _selectCustomer(
    Contact cust, {
    bool showBanner = false,
    bool preserveCartPrices = false,
  }) async {
    if (_customerGroups.isEmpty && cust.customerGroupId != null) {
      final db = await _dbFuture;
      final groups = await db.getCustomerGroups();
      if (mounted) {
        setState(() => _customerGroups = groups);
      }
    }
    if (!mounted) return;
    final CustomerGroup? group = cust.customerGroupId != null
        ? _customerGroups
            .where((g) => g.id == cust.customerGroupId)
            .cast<CustomerGroup?>()
            .firstOrNull
        : null;
    Map<int, double> groupPrices = const {};
    if (group != null &&
        group.priceCalculationType == 'selling_price_group' &&
        group.sellingPriceGroupId != null) {
      final db = await _dbFuture;
      groupPrices =
          await db.getProductPricesForGroup(group.sellingPriceGroupId!);
      if (!mounted) return;
    }
    setState(() => _selectedCustomer = cust);
    ref.read(cartProvider.notifier).applyCustomerGroup(
          group,
          sellingPriceGroupPrices: groupPrices,
          preserveCartPrices: preserveCartPrices,
        );
    if (cust.creditLimit > 0 && cust.balance >= cust.creditLimit && mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Warning: ${cust.name} has reached credit limit (${widget.settings.currencySymbol} ${CurrencyFormatter.count((cust.balance).round())} / ${widget.settings.currencySymbol} ${CurrencyFormatter.count((cust.creditLimit).round())})',
          ),
          duration: const Duration(seconds: 3),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
    } else if (showBanner && group != null && mounted) {
      final signLabel = group.amount >= 0
          ? '+${group.amount.toStringAsFixed(1)}%'
          : '${group.amount.toStringAsFixed(1)}%';
      AppToast.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Applied ${group.name} ($signLabel) tiered pricing to cart'),
          duration: const Duration(seconds: 2),
          backgroundColor: const Color(0xFF4F46E5),
        ),
      );
    }
  }

  void _openQuickCustomerModal() {
    _dismissActiveOverlays();
    showDialog(
      context: context,
      builder: (_) => QuickCustomerDialog(
        onCustomerAdded: (newCustomer) {
          setState(() {
            _customers.add(newCustomer);
          });
          _selectCustomer(newCustomer, showBanner: true);
        },
      ),
    );
  }

  void _openRecentTransactionsModal({String initialStatus = 'all'}) async {
    _dismissActiveOverlays();
    final saleToResume = await showDialog<Sale>(
      context: context,
      builder: (_) => RecentTransactionsDialog(
        settings: widget.settings,
        initialStatus: initialStatus,
      ),
    );
    if (saleToResume != null && mounted) {
      _loadResumedSale(saleToResume);
    }
  }

  void _closeCustomerDropdown() {
    _customerDropdownOverlay?.remove();
    _customerDropdownOverlay = null;
  }

  void _closeProductDropdown() {
    _productDropdownOverlay?.remove();
    _productDropdownOverlay = null;
    _searchHighlightIndex = 0;
    _searchDropdownArrowUsed = false;
  }

  void _showOrUpdateProductDropdown() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      _closeProductDropdown();
      return;
    }
    final q = _searchController.text.trim();
    if (q.isEmpty) {
      _closeProductDropdown();
      return;
    }

    if (_productDropdownOverlay != null) {
      _productDropdownOverlay!.markNeedsBuild();
      return;
    }

    final boxContext = _productBoxKey.currentContext;
    final box = boxContext?.findRenderObject() as RenderBox?;
    final width = box?.size.width ?? 420.0;

    _productDropdownOverlay = OverlayEntry(
      builder: (overlayCtx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1E293B) : Colors.white;
        final borderCol =
            isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
        final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
        final textSecondary =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        final matches = _currentSearchDropdownDisplayList();
        final displayList = matches;

        return Positioned(
          width: width,
          child: CompositedTransformFollower(
            link: _productDropdownLink,
            showWhenUnlinked: false,
            offset: const Offset(0, 40),
            child: _buildDismissActions(
              child: TapRegion(
                groupId: _productDropdownTapGroup,
                onTapOutside: (_) => _closeProductDropdown(),
                child: Material(
                  elevation: 10,
                  borderRadius: BorderRadius.circular(10),
                  color: bg,
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 320),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderCol),
                    ),
                    child: displayList.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '${PosLocalization.tr('No matching products found', settings: widget.settings)} ("${_searchController.text.trim()}")',
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: textSecondary),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF059669),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 8),
                                      ),
                                      icon: const Icon(
                                          Icons.add_business_rounded,
                                          size: 16),
                                      label: Text(
                                        PosLocalization.trParams(
                                          'Create & Add "{query}" to Products',
                                          {
                                            'query':
                                                _searchController.text.trim(),
                                          },
                                          settings: widget.settings,
                                        ),
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold),
                                      ),
                                      onPressed: () {
                                        final typed =
                                            _searchController.text.trim();
                                        _closeProductDropdown();
                                        _openQuickCreateCatalogProductDialog(
                                            initialQuery: typed);
                                      },
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        _closeProductDropdown();
                                        _openCustomProductDialog();
                                      },
                                      icon: const Icon(Icons.flash_on_rounded,
                                          size: 15),
                                      label: Text(
                                          PosLocalization.tr(
                                            'One-Time Custom Item',
                                            settings: widget.settings,
                                          ),
                                          style: const TextStyle(fontSize: 12)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shrinkWrap: true,
                            itemCount: displayList.length,
                            separatorBuilder: (_, __) => Divider(
                                height: 1,
                                color: borderCol.withValues(alpha: 0.4)),
                            itemBuilder: (_, idx) {
                              final p = displayList[idx];
                              final locStock = p.id != null
                                  ? (_locationStocks[p.id!] ??
                                      (_selectedLocationId > 1
                                          ? 0.0
                                          : p.stockQuantity))
                                  : p.stockQuantity;
                              final displayPrice = p.id != null
                                  ? (_locationSellingPrices[p.id!] ??
                                      p.sellingPrice)
                                  : p.sellingPrice;
                              final stockColor = locStock <= 0
                                  ? const Color(0xFFEF4444)
                                  : (locStock <= p.alertQuantity
                                      ? const Color(0xFFD97706)
                                      : const Color(0xFF10B981));
                              final isHighlighted = _searchDropdownArrowUsed &&
                                  idx ==
                                      _searchHighlightIndex.clamp(
                                          0, displayList.length - 1);
                              return InkWell(
                                onTap: () {
                                  _addToCart(p);
                                  _searchController.clear();
                                  _closeProductDropdown();
                                  _applyProductFilter(immediate: true);
                                  _searchFocusNode.requestFocus();
                                },
                                child: Container(
                                  color: isHighlighted
                                      ? (isDark
                                          ? const Color(0xFF312E81)
                                              .withValues(alpha: 0.7)
                                          : const Color(0xFFEEF2FF))
                                      : Colors.transparent,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 9),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              p.name,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: textPrimary,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'SKU: ${p.sku}${p.barcode.isNotEmpty ? ' • ${p.barcode}' : ''}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: textSecondary,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: stockColor.withValues(
                                              alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          'Stock: ${locStock % 1 == 0 ? locStock.toInt() : locStock.toStringAsFixed(1)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: stockColor,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        CurrencyFormatter.exact(displayPrice,
                                            currency:
                                                '${widget.settings.currencySymbol} '),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: isDark
                                              ? const Color(0xFF93C5FD)
                                              : const Color(0xFF4F46E5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    Overlay.of(context).insert(_productDropdownOverlay!);
  }

  List<Contact> _currentFilteredCustomers() {
    final q = _customerSearchQuery.trim().toLowerCase();
    return _customers.where((c) {
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q);
    }).toList();
  }

  void _openCustomerSearchModal({bool forceFocusSearch = false}) {
    if (_customerDropdownOverlay != null) {
      if (forceFocusSearch) {
        _customerSearchFocusNode.requestFocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _customerDropdownOverlay != null) {
            _customerSearchFocusNode.requestFocus();
          }
        });
        return;
      }
      _closeCustomerDropdown();
      return;
    }
    _closeProductDropdown();
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return;
    }

    final boxContext = _customerBoxKey.currentContext;
    final box = boxContext?.findRenderObject() as RenderBox?;
    if (box == null) {
      showDialog<void>(
        context: context,
        builder: (_) => CustomerSearchDialog(
          customers: _customers,
          selectedCustomer: _selectedCustomer,
          currencySymbol: widget.settings.currencySymbol,
          onCustomerSelected: (c) => _selectCustomer(c, showBanner: true),
        ),
      ).then((_) {
        if (mounted) _focusProductSearchField();
      });
      return;
    }

    final rawWidth = box.size.width;
    final width = rawWidth < 320.0 ? 320.0 : rawWidth;
    _customerSearchQuery = '';
    _customerHighlightIndex = 0;

    _customerDropdownOverlay = OverlayEntry(
      builder: (overlayCtx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1E293B) : Colors.white;
        final borderCol =
            isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
        final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
        final textSecondary =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

        return Positioned(
          width: width,
          child: CompositedTransformFollower(
            link: _customerDropdownLink,
            showWhenUnlinked: false,
            offset: const Offset(0, 42),
            child: _buildDismissActions(
              child: TapRegion(
                groupId: _customerDropdownTapGroup,
                onTapOutside: (_) => _closeCustomerDropdown(),
                child: StatefulBuilder(
                  builder: (ctx, setDropState) {
                    final filtered = _currentFilteredCustomers();

                    return Material(
                      elevation: 10,
                      borderRadius: BorderRadius.circular(10),
                      color: bg,
                      child: Container(
                        constraints: const BoxConstraints(maxHeight: 340),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: TextField(
                                focusNode: _customerSearchFocusNode,
                                autofocus: true,
                                inputFormatters:
                                    InputValidators.urduPhoneticFormatters,
                                style:
                                    TextStyle(fontSize: 13, color: textPrimary),
                                decoration: InputDecoration(
                                  hintText: PosLocalization.tr(
                                      'Search customer by name or phone...',
                                      settings: widget.settings),
                                  hintStyle: TextStyle(
                                      fontSize: 12, color: textSecondary),
                                  prefixIcon: Icon(Icons.search,
                                      size: 17, color: textSecondary),
                                  suffixIcon: Container(
                                    margin: const EdgeInsets.all(5),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: borderCol.withValues(alpha: 0.35),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'Esc',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: textSecondary,
                                      ),
                                    ),
                                  ),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 9),
                                  filled: true,
                                  fillColor: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF8FAFC),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: borderCol),
                                  ),
                                ),
                                onChanged: (v) => setDropState(() {
                                  _customerSearchQuery = v;
                                  _customerHighlightIndex = 0;
                                }),
                                onSubmitted: (_) {
                                  if (filtered.isNotEmpty) {
                                    final idx = _customerHighlightIndex.clamp(
                                        0, filtered.length - 1);
                                    _selectCustomer(filtered[idx],
                                        showBanner: true);
                                    _focusProductSearchField();
                                  }
                                },
                              ),
                            ),
                            Divider(
                                height: 1,
                                color: borderCol.withValues(alpha: 0.5)),
                            Flexible(
                              child: filtered.isEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Text(
                                        PosLocalization.tr('No customers found',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            color: textSecondary),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      shrinkWrap: true,
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, __) => Divider(
                                          height: 1,
                                          color: borderCol.withValues(
                                              alpha: 0.35)),
                                      itemBuilder: (_, i) {
                                        final c = filtered[i];
                                        final isSel =
                                            _selectedCustomer?.id == c.id;
                                        final isHighlighted = i ==
                                            _customerHighlightIndex.clamp(
                                                0, filtered.length - 1);
                                        return InkWell(
                                          onTap: () {
                                            _selectCustomer(c,
                                                showBanner: true);
                                            _focusProductSearchField();
                                          },
                                          child: Container(
                                            color: isHighlighted
                                                ? (isDark
                                                    ? const Color(0xFF312E81)
                                                        .withValues(alpha: 0.7)
                                                    : const Color(0xFFEEF2FF))
                                                : (isSel
                                                    ? const Color(0xFF4F46E5)
                                                        .withValues(alpha: 0.08)
                                                    : null),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12, vertical: 9),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  isSel
                                                      ? Icons
                                                          .check_circle_rounded
                                                      : Icons
                                                          .person_outline_rounded,
                                                  size: 17,
                                                  color: isSel
                                                      ? const Color(0xFF4F46E5)
                                                      : textSecondary,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        c.name,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight: isSel
                                                              ? FontWeight.w800
                                                              : FontWeight.w600,
                                                          color: textPrimary,
                                                        ),
                                                      ),
                                                      if (c.phone.isNotEmpty)
                                                        Text(
                                                          c.phone,
                                                          style: TextStyle(
                                                              fontSize: 11,
                                                              color:
                                                                  textSecondary),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                if (c.balance != 0)
                                                  Text(
                                                    CurrencyFormatter.exact(
                                                        c.balance,
                                                        currency:
                                                            '${widget.settings.currencySymbol} '),
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: c.balance > 0
                                                          ? const Color(
                                                              0xFFDC2626)
                                                          : const Color(
                                                              0xFF10B981),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );

    Overlay.of(context).insert(_customerDropdownOverlay!);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _customerDropdownOverlay != null) {
        _customerSearchFocusNode.requestFocus();
      }
    });
  }

  void _resetToWalkInCustomer() {
    final Contact? walkIn = _customers.cast<Contact?>().firstWhere(
          (c) =>
              c!.name.toLowerCase().contains('walk-in') ||
              c.name.toLowerCase().contains('walk in'),
          orElse: () => _customers.isNotEmpty ? _customers.first : null,
        );
    if (walkIn != null) {
      _selectCustomer(walkIn);
    }
    _customWalkInNameCtrl.clear();
    _customWalkInPhoneCtrl.clear();
    _customWalkInAddressCtrl.clear();
  }

  void _showPromptWalkInNameDialog({VoidCallback? onApplied}) {
    final textCtrl = TextEditingController(text: _customWalkInNameCtrl.text);
    final phoneCtrl = TextEditingController(text: _customWalkInPhoneCtrl.text);
    final addressCtrl =
        TextEditingController(text: _customWalkInAddressCtrl.text);
    void applyFields(BuildContext ctx) {
      setState(() {
        _customWalkInNameCtrl.text = textCtrl.text.trim();
        _customWalkInPhoneCtrl.text = phoneCtrl.text.trim();
        _customWalkInAddressCtrl.text = addressCtrl.text.trim();
      });
      Navigator.pop(ctx);
      onApplied?.call();
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.badge_outlined, color: Color(0xFF4F46E5)),
            SizedBox(width: 8),
            Text(
              'Walk-in Customer Details on Bill',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                PosLocalization.tr(
                    'Optionally enter customer name, phone, or address to print on receipt/bill without registering a khata account.',
                    settings: widget.settings),
                style: const TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textCtrl,
                autofocus: true,
                inputFormatters: InputValidators.titleCaseFormatters,
                decoration: InputDecoration(
                  labelText: PosLocalization.tr('Customer Name (Optional)',
                      settings: widget.settings),
                  hintText: PosLocalization.tr(
                      'e.g. Haji Aslam, Ahmed Solar, etc.',
                      settings: widget.settings),
                  prefixIcon: const Icon(Icons.person),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => applyFields(ctx),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: PosLocalization.tr('Phone Number (Optional)',
                      settings: widget.settings),
                  hintText: 'e.g. 0300-1234567',
                  prefixIcon: const Icon(Icons.phone_outlined),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => applyFields(ctx),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: addressCtrl,
                inputFormatters: InputValidators.titleCaseFormatters,
                decoration: InputDecoration(
                  labelText: PosLocalization.tr('Address (Optional)',
                      settings: widget.settings),
                  hintText: PosLocalization.tr('e.g. Gulberg III, Lahore',
                      settings: widget.settings),
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => applyFields(ctx),
              ),
            ],
          ),
        ),
        actions: [
          if (_customWalkInNameCtrl.text.isNotEmpty ||
              _customWalkInPhoneCtrl.text.isNotEmpty ||
              _customWalkInAddressCtrl.text.isNotEmpty)
            TextButton(
              onPressed: () {
                setState(() {
                  _customWalkInNameCtrl.clear();
                  _customWalkInPhoneCtrl.clear();
                  _customWalkInAddressCtrl.clear();
                });
                Navigator.pop(ctx);
              },
              child: Text(
                  PosLocalization.tr('Clear', settings: widget.settings),
                  style: const TextStyle(color: Colors.red)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child:
                Text(PosLocalization.tr('Cancel', settings: widget.settings)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            onPressed: () => applyFields(ctx),
            child: Text(PosLocalization.tr('Apply', settings: widget.settings)),
          ),
        ],
      ),
    );
  }

  VoidCallback _callbackForShortcutAction(String actionId) {
    switch (actionId) {
      case 'help':
        return _showShortcutsDialog;
      case 'quickCash':
        return _quickCashCheckout;
      case 'customerSearch':
        return () => _openCustomerSearchModal(forceFocusSearch: true);
      case 'suspendSale':
        return _suspendSale;
      case 'toggleView':
        return _toggleProductLayout;
      case 'quickCustomer':
        return _openQuickCustomerModal;
      case 'multiPay':
        return _handleMultiplePayClick;
      case 'clearCart':
        return _clearCart;
      case 'recentSales':
        return _openRecentTransactionsModal;
      case 'openDrawer':
        return _openCashDrawer;
      case 'registerDetails':
        return () => showDialog(
              context: context,
              builder: (_) => RegisterDetailsDialog(settings: widget.settings),
            );
      default:
        return () {};
    }
  }

  Future<void> _openCashDrawer() async {
    final success = await ThermalPrinterService.openCashDrawerStandalone();
    if (mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(success
              ? 'Cash drawer pulse sent to printer.'
              : 'No thermal printer configured for cash drawer.'),
          duration: const Duration(seconds: 2),
          backgroundColor: success ? const Color(0xFF10B981) : Colors.orange,
        ),
      );
    }
  }

  bool get _isEditingText {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handlePosGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    // Esc -> close active dropdowns and ALWAYS focus Product Search field
    if (key == LogicalKeyboardKey.escape && !ctrl && !alt) {
      _focusProductSearchField();
      return true;
    }

    // Ctrl+F -> focus Product Search
    if (key == LogicalKeyboardKey.keyF && ctrl) {
      _focusProductSearchField(selectAll: true);
      return true;
    }

    // Ctrl+K -> Live Customer Search & focus input (alongside F3)
    if (key == LogicalKeyboardKey.keyK && ctrl) {
      _openCustomerSearchModal(forceFocusSearch: true);
      return true;
    }

    // Ctrl+N -> Quick Add New Product to Catalog & Cart
    if (key == LogicalKeyboardKey.keyN && ctrl) {
      _closeCustomerDropdown();
      _closeProductDropdown();
      _openQuickCreateCatalogProductDialog(
        initialQuery: _searchController.text.trim(),
      );
      return true;
    }

    // Ctrl+M -> Voice Product Search (when enabled in Settings)
    if (key == LogicalKeyboardKey.keyM &&
        ctrl &&
        widget.settings.enableVoiceSearch) {
      _startVoiceSearch();
      return true;
    }

    // Customer Search Dropdown Keyboard Navigation (ArrowUp / ArrowDown)
    if (_customerDropdownOverlay != null && !ctrl && !alt) {
      final filtered = _currentFilteredCustomers();
      if (filtered.isNotEmpty) {
        if (key == LogicalKeyboardKey.arrowDown) {
          _customerHighlightIndex =
              (_customerHighlightIndex + 1).clamp(0, filtered.length - 1);
          _customerDropdownOverlay?.markNeedsBuild();
          return true;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          _customerHighlightIndex =
              (_customerHighlightIndex - 1).clamp(0, filtered.length - 1);
          _customerDropdownOverlay?.markNeedsBuild();
          return true;
        }
      }
    }

    // Direct function key dispatch (F1-F12) resilient to stuck Windows lock/meta flags
    if (!ctrl && !alt && !shift) {
      for (final spec in KeyboardShortcutsService.actions) {
        if (spec.isGlobalOrForm) continue;
        final assignedKey = _shortcutBindings[spec.id] ?? spec.defaultKeyLabel;
        final mappedKey =
            KeyboardShortcutsService.parseFunctionKey(assignedKey);
        if (mappedKey != null && key == mappedKey) {
          _callbackForShortcutAction(spec.id)();
          return true;
        }
      }
      // Fallback: ensure F2 always triggers Quick Cash even if custom JSON omitted/mismatched
      if (key == LogicalKeyboardKey.f2 &&
          (_shortcutBindings['quickCash'] ?? 'F2').toUpperCase() == 'F2') {
        _quickCashCheckout();
        return true;
      }
    }

    // Product Search Dropdown Keyboard Navigation (ArrowUp / ArrowDown)
    if (_productDropdownOverlay != null && _searchFocusNode.hasFocus && !ctrl) {
      final list = _currentSearchDropdownDisplayList();
      if (list.isNotEmpty) {
        if (key == LogicalKeyboardKey.arrowDown) {
          _searchHighlightIndex = _searchDropdownArrowUsed
              ? (_searchHighlightIndex + 1).clamp(0, list.length - 1)
              : 0;
          _searchDropdownArrowUsed = true;
          _productDropdownOverlay?.markNeedsBuild();
          return true;
        }
        if (key == LogicalKeyboardKey.arrowUp) {
          _searchHighlightIndex =
              (_searchHighlightIndex - 1).clamp(0, list.length - 1);
          _searchDropdownArrowUsed = true;
          _productDropdownOverlay?.markNeedsBuild();
          return true;
        }
      }
    }

    // Fast Cart Navigation & Quantity Hotkeys:
    // Active when no modal dropdown is open AND either not typing text OR search box is empty.
    final bool allowEmptySearchCartNav = _productDropdownOverlay == null &&
        _customerDropdownOverlay == null &&
        (!_isEditingText ||
            (_searchFocusNode.hasFocus && _searchController.text.isEmpty));

    if (allowEmptySearchCartNav && _cart.isNotEmpty && !ctrl) {
      if (key == LogicalKeyboardKey.arrowDown) {
        final cur = _selectedCartIndex;
        final next = cur == null ? 0 : (cur + 1).clamp(0, _cart.length - 1);
        _selectCartIndex(next, scroll: true);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        final cur = _selectedCartIndex;
        final next = cur == null
            ? _cart.length - 1
            : (cur - 1).clamp(0, _cart.length - 1);
        _selectCartIndex(next, scroll: true);
        return true;
      }
      if (key == LogicalKeyboardKey.numpadAdd ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.arrowRight) {
        final target = _effectiveSelectedCartIndex;
        if (target != null) {
          _tryIncrementCartItem(target);
          return true;
        }
      }
      if (key == LogicalKeyboardKey.numpadSubtract ||
          key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.arrowLeft) {
        final target = _effectiveSelectedCartIndex;
        if (target != null) {
          _decrementCartItem(target);
          return true;
        }
      }
      if (key == LogicalKeyboardKey.delete) {
        final target = _effectiveSelectedCartIndex;
        if (target != null) {
          _removeCartItem(target);
          return true;
        }
      }
    }

    // Selected-item fast edit hotkeys (Ctrl+Q = Qty popup, Ctrl+E = Price/Discount/Bonus popup)
    if (allowEmptySearchCartNav && _cart.isNotEmpty && ctrl) {
      final target = _effectiveSelectedCartIndex;
      if (target != null) {
        if (key == LogicalKeyboardKey.keyQ) {
          _openQuantityDialog(_cart[target], target);
          return true;
        }
        if (key == LogicalKeyboardKey.keyE) {
          _showItemDiscountDialog(_cart[target], target);
          return true;
        }
      }
    }

    final bindings = _buildDynamicShortcuts();
    for (final entry in bindings.entries) {
      if (entry.key.accepts(event, HardwareKeyboard.instance)) {
        entry.value();
        return true;
      }
    }
    return false;
  }

  Map<ShortcutActivator, VoidCallback> _buildDynamicShortcuts() {
    return PosHotkeyManager.buildShortcuts(
      onToggleProductPanel: _toggleProductPanelVisibility,
      onOpenDrawer: _openCashDrawer,
      onPriceCheck: _openPriceCheckDialog,
      onOpenCustomProductDialog: _openCustomProductDialog,
      onToggleWholesaleMode: _toggleWholesaleMode,
      onUndo: () => ref.read(cartProvider.notifier).undo(),
      onRedo: () => ref.read(cartProvider.notifier).redo(),
      onIncrementLastItem: () {
        final target = _effectiveSelectedCartIndex;
        if (target != null) _tryIncrementCartItem(target);
      },
      onDecrementLastItem: () {
        final target = _effectiveSelectedCartIndex;
        if (target != null) _decrementCartItem(target);
      },
      onRemoveLastItem: () {
        final target = _effectiveSelectedCartIndex;
        if (target != null) _removeCartItem(target);
      },
      onEscape: () {
        _closeCustomerDropdown();
        _closeProductDropdown();
        _searchFocusNode.requestFocus();
      },
      onShowShortcuts: _showShortcutsDialog,
      isCartNotEmpty: _cart.isNotEmpty,
      isEditingText: _isEditingText,
      isEditingTextGetter: () => _isEditingText,
      isRouteCurrentGetter: () =>
          mounted && (ModalRoute.of(context)?.isCurrent ?? true),
      shortcutBindings: _shortcutBindings,
      callbackForAction: _callbackForShortcutAction,
    );
  }

  void _openCustomerFacingDisplay() {
    final currency = widget.settings.currencySymbol;
    showDialog(
      context: context,
      builder: (ctx) => Consumer(
        builder: (context, watchRef, _) {
          final liveCart = watchRef.watch(cartProvider);
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Dialog(
            backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
              width: 560,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.desktop_windows_rounded,
                                color: Color(0xFF4F46E5), size: 22),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(widget.settings.businessName,
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900)),
                                Text(
                                    'Customer Facing Display • ${_selectedCustomer?.name ?? 'Walk-in Customer'}',
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey)),
                              ],
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            IconButton(
                              tooltip: PosLocalization.tr(
                                  'Open in Browser / External Dual-Screen'),
                              icon: const Icon(Icons.open_in_new_rounded,
                                  color: Color(0xFF4F46E5), size: 20),
                              onPressed: () {
                                final port = LocalApiService.instance.port;
                                final url =
                                    'http://localhost:$port/customer-display';
                                if (Platform.isWindows) {
                                  Process.run('cmd', ['/c', 'start', '', url]);
                                } else if (Platform.isMacOS) {
                                  Process.run('open', [url]);
                                } else {
                                  Process.run('xdg-open', [url]);
                                }
                              },
                            ),
                            IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.pop(ctx)),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: liveCart.items.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(32),
                              child: Center(
                                child: Text(
                                    'Welcome! Ready for your next item...',
                                    style: TextStyle(
                                        fontSize: 15, color: Colors.grey)),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: liveCart.items.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final item = liveCart.items[idx];
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${item.quantity % 1 == 0 ? item.quantity.toInt() : item.quantity.toStringAsFixed(2)} x ${item.product.name}',
                                          style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      Text(
                                        CurrencyFormatter.exact(
                                            (item.subtotal).toDouble(),
                                            currency: currency),
                                        style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                            PosLocalization.tr('Subtotal',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 13, color: Colors.grey)),
                        Text(
                            CurrencyFormatter.exact(
                                (liveCart.subtotal).toDouble(),
                                currency: currency),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                    if (liveCart.calculatedDiscount > 0) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                              PosLocalization.tr('Discount',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 13, color: Color(0xFF059669))),
                          Text(
                              '-${CurrencyFormatter.exact((liveCart.calculatedDiscount).toDouble(), currency: currency)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF059669))),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                              'TOTAL (${liveCart.totalQuantity % 1 == 0 ? liveCart.totalQuantity.toInt() : liveCart.totalQuantity.toStringAsFixed(2)} items)',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w900)),
                          Text(
                              CurrencyFormatter.exact(
                                  (liveCart.grandTotal).toDouble(),
                                  currency: currency),
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF4F46E5))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _syncCustomerDisplay(CartState cart,
      {String status = 'in_progress', double paid = 0.0, double change = 0.0}) {
    try {
      final items = cart.items
          .map((item) => {
                'name': item.displayName,
                'quantity': item.quantity,
                'unit': item.selectedUnitName ?? item.product.unit,
                'price': item.unitPrice,
                'subtotal': item.subtotal,
              })
          .toList();
      LocalApiService.updateCustomerDisplayCart(
        businessName: widget.settings.businessName,
        customerName: _selectedCustomer?.name ?? 'Walk-in Customer',
        items: items,
        subtotal: cart.subtotal,
        discount: cart.calculatedDiscount,
        tax: cart.orderTax,
        grandTotal: cart.grandTotal,
        amountPaid: paid,
        changeDue: change,
        currency: widget.settings.currencySymbol,
        status: status,
      );
    } catch (_) {}
  }

  void _openPriceCheckerDialog() {
    PosPriceCheckDialogs.showFastPriceChecker(
      context,
      settings: widget.settings,
      dbFuture: _dbFuture,
      onAddToCart: (item, itemVar) =>
          _addToCart(item, preselectedVariation: itemVar),
    );
  }

  void _showShortcutsDialog() {
    PosShortcutsDialog.show(
      context,
      settings: widget.settings,
      shortcutBindings: _shortcutBindings,
      dbFuture: _dbFuture,
      onSettingsUpdated: (updated) {
        if (mounted) {
          ref.read(settingsProvider.notifier).setSettings(updated);
        }
      },
      onBindingsSaved: (encoded, resolved) {
        if (mounted) {
          setState(() {
            _shortcutsJson = encoded;
            _shortcutBindings = resolved;
          });
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartState = ref.watch(cartProvider);
    ref.listen<CartState>(cartProvider, (prev, next) {
      if (prev == null || prev.items != next.items) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _applyPromoDiscountIfApplicable(next.items);
        });
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncCustomerDisplay(next);
      });
    });

    final currency = widget.settings.currencySymbol;
    final nowTime = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isSmallScreen = screenWidth < 1200;
    final isTabletCompact = screenWidth < 1050;
    final isTouchFriendly = ThemeService.touchFriendlyNotifier.value;

    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final screenBg = isDark ? const Color(0xFF0B0F19) : const Color(0xFFF1F5F9);
    final subtleBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return _buildDismissActions(
      child: Focus(
        child: Scaffold(
          backgroundColor: screenBg,
          body: Column(
            children: [
              // ================= TOP POS BAR =================
              PosTopBar(
                settings: widget.settings,
                locations: _locations,
                selectedLocationId: _selectedLocationId,
                onLocationChanged: _changeSelectedLocation,
                nowTime: nowTime,
                isFullscreen: _isFullscreen,
                onToggleFullscreen: () =>
                    setState(() => _isFullscreen = !_isFullscreen),
                diningMode: _diningMode,
                selectedTable: _selectedTable,
                parkedCount: _parkedCount,
                grandTotal: _grandTotal,
                cartItemCount: cartState.items.length,
                productCount: _products.length,
                showProductPanel: _showProductPanel,
                isGridView: _isGridView,
                lanWsConnected: _lanWsConnected,
                isTabletCompact: isTabletCompact,
                mobileTabIndex: _mobileTabIndex,
                onMobileTabChanged: (idx) =>
                    setState(() => _mobileTabIndex = idx),
                onBackToDashboard: widget.onBackToDashboard,
                onLoadInitialData: _loadInitialData,
                onOpenDiningTablePicker: _openDiningTablePickerDialog,
                onOpenKotDialog: _openKotDialog,
                onShowNarcoticRegister: _showNarcoticRegisterDialog,
                onOpenImeiModal: _openImeiModal,
                onOpenPriceCheck: _openPriceCheckDialog,
                onOpenCustomerFacingDisplay: _openCustomerFacingDisplay,
                onOpenCashDrawer: _openCashDrawer,
                onToggleProductLayout: _toggleProductLayout,
                onToggleProductPanelVisibility: _toggleProductPanelVisibility,
                onOpenParkedSales: _openParkedSales,
                onClearCart: _clearCart,
                onOpenRecentTransactions: _openRecentTransactionsModal,
                onShowShortcuts: _showShortcutsDialog,
                isDark: isDark,
                cardBg: cardBg,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                currency: currency,
              ),

              // ================= MAIN TERMINAL SPLIT LAYOUT =================
              Expanded(
                child: Row(
                  children: [
                    // ================= LEFT: ORDER CART & CHECKOUT =================
                    if (!isTabletCompact || _mobileTabIndex == 0)
                      Expanded(
                        flex: isTabletCompact ? 1 : (_showProductPanel ? 7 : 1),
                        child: PosCartPane(
                          settings: widget.settings,
                          commissionAgents: _commissionAgents,
                          selectedCommissionAgent: _selectedCommissionAgent,
                          onCommissionAgentChanged: (val) =>
                              setState(() => _selectedCommissionAgent = val),
                          appliedPromoRuleName: _appliedPromoRuleName,
                          customerBoxKey: _customerBoxKey,
                          customerDropdownLink: _customerDropdownLink,
                          customerDropdownTapGroup: _customerDropdownTapGroup,
                          selectedCustomer: _selectedCustomer,
                          customWalkInNameCtrl: _customWalkInNameCtrl,
                          representativeNameCtrl: _representativeNameCtrl,
                          isWholesaleMode: _isWholesaleMode,
                          onToggleWholesaleMode: _toggleWholesaleMode,
                          onOpenCustomProductDialog: _openCustomProductDialog,
                          onOpenCustomerSearchModal: _openCustomerSearchModal,
                          onResetToWalkInCustomer: _resetToWalkInCustomer,
                          onShowPromptWalkInNameDialog:
                              _showPromptWalkInNameDialog,
                          onOpenQuickCustomerModal: _openQuickCustomerModal,
                          onReceiveCustomerDuePayment:
                              _receiveCustomerDuePayment,
                          barcodeSearchRow: _buildBarcodeSearchRow(
                            isDark: isDark,
                            inputBg: inputBg,
                            inputBorder: inputBorder,
                            textPrimary: textPrimary,
                            textSecondary: textSecondary,
                          ),
                          unitDropdownBuilder: _buildCartItemUnitDropdown,
                          summaryBar: PosSummaryBar(
                            settings: widget.settings,
                            totalQuantity: _totalQuantity,
                            subtotal: _subtotal,
                            calculatedDiscount: _calculatedDiscount,
                            discountValue: _discountValue,
                            discountType: _discountType,
                            orderTax: _orderTax,
                            shippingCharge: _shippingCharge,
                            grandTotal: _grandTotal,
                            wordsLanguage: _wordsLanguage,
                            isSmallScreen: isSmallScreen,
                            isDark: isDark,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            textPrimary: textPrimary,
                            textSecondary: textSecondary,
                            onEditDiscount: _showOrderDiscountDialog,
                            onEditTax: _showOrderTaxDialog,
                            onEditShipping: _showShippingDialog,
                            onCancel: _clearCart,
                            onSaveDraft: _saveDraft,
                            onViewDrafts: () => _openRecentTransactionsModal(
                                initialStatus: 'draft'),
                            onParkSale: _suspendSale,
                            onDraftQuote: _saveQuotation,
                            onSendToCashCounterToken: _sendToCashCounterToken,
                            onQuickCredit: _quickCreditCheckout,
                            onRecentTransactions: _openRecentTransactionsModal,
                            onQuickCard: _quickCardCheckout,
                            onMultiplePay: _handleMultiplePayClick,
                            onQuickCash: _quickCashCheckout,
                          ),
                          onOpenQuantityDialog: _openQuantityDialog,
                          onShowItemDiscountDialog: _showItemDiscountDialog,
                          onTryIncrementCartItem: _tryIncrementCartItem,
                          onDecrementCartItem: _decrementCartItem,
                          onRemoveCartItem: _removeCartItem,
                          getDaysUntilExpiry: _getDaysUntilExpiry,
                          isDark: isDark,
                          isSmallScreen: isSmallScreen,
                          isTabletCompact: isTabletCompact,
                          isTouchFriendly: isTouchFriendly,
                          cardBg: cardBg,
                          subtleBg: subtleBg,
                          borderColor: borderColor,
                          inputBg: inputBg,
                          inputBorder: inputBorder,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          currency: currency,
                          selectedCartIndex: _effectiveSelectedCartIndex,
                          onSelectCartItem: (idx) => _selectCartIndex(idx),
                          cartScrollController: _cartScrollController,
                        ),
                      ),

                    // ================= RIGHT: COMPACT PRODUCT CATALOG =================
                    if ((!isTabletCompact && _showProductPanel) ||
                        (isTabletCompact && _mobileTabIndex == 1))
                      Expanded(
                        flex: isTabletCompact ? 1 : 3,
                        child: PosCatalogPane(
                          settings: widget.settings,
                          products: _products,
                          categories: _categories,
                          brands: _brands,
                          selectedCategoryId: _selectedCategoryId,
                          selectedBrandId: _selectedBrandId,
                          filterFeatured: _filterFeatured,
                          isGridView: _isGridView,
                          loadingCatalog: _loadingCatalog,
                          loadingMoreCatalog: _loadingMoreCatalog,
                          catalogScrollController: _catalogScrollController,
                          isDark: isDark,
                          isSmallScreen: isSmallScreen,
                          subtleBg: subtleBg,
                          borderColor: borderColor,
                          inputBorder: inputBorder,
                          cardBg: cardBg,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          onOpenCategoryFilter: _showCategoryFilterDialog,
                          onClearCategory: () {
                            setState(() => _selectedCategoryId = null);
                            _applyProductFilter();
                          },
                          onOpenBrandFilter: _showBrandFilterDialog,
                          onClearBrand: () {
                            setState(() => _selectedBrandId = null);
                            _applyProductFilter();
                          },
                          onToggleFeatured: () {
                            setState(() => _filterFeatured = !_filterFeatured);
                            _applyProductFilter();
                          },
                          onToggleProductLayout: _toggleProductLayout,
                          onReloadCatalogFromScratch: _reloadCatalogFromScratch,
                          locationStocks: _locationStocks,
                          locationSellingPrices: _locationSellingPrices,
                          onProductTap: (p) => _addToCart(p),
                          getDaysUntilExpiry: _getDaysUntilExpiry,
                        ),
                      ),
                  ],
                ),
              ),

              // ================= SPEED SHORTCUTS FOOTER BAR =================
              PosFooterBar(
                settings: widget.settings,
                shortcutBindings: _shortcutBindings,
                isTouchFriendly: isTouchFriendly,
                isDark: isDark,
                cardBg: cardBg,
                borderColor: borderColor,
                textSecondary: textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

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

  Widget _buildBarcodeSearchRow({
    required bool isDark,
    required Color inputBg,
    required Color inputBorder,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return Row(
      children: [
        Expanded(
          child: TapRegion(
            groupId: _productDropdownTapGroup,
            child: CompositedTransformTarget(
              link: _productDropdownLink,
              child: Container(
                key: _productBoxKey,
                height: 36,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFF),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFF4F46E5).withValues(alpha: 0.7),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  autofocus: widget.settings.autoFocusBarcodeSearch,
                  inputFormatters: InputValidators.urduPhoneticFormatters,
                  onSubmitted: (val) {
                    if (_productDropdownOverlay != null &&
                        _searchDropdownArrowUsed) {
                      final list = _currentSearchDropdownDisplayList();
                      if (list.isNotEmpty) {
                        final idx =
                            _searchHighlightIndex.clamp(0, list.length - 1);
                        final picked = list[idx];
                        _closeProductDropdown();
                        _searchController.clear();
                        _applyProductFilter(immediate: true);
                        _addToCart(picked);
                        return;
                      }
                    }
                    _closeProductDropdown();
                    _onBarcodeSubmitted(val);
                  },
                  onChanged: (val) {
                    _searchHighlightIndex = 0;
                    _searchDropdownArrowUsed = false;
                    _applyProductFilter();
                    if (val.trim().isEmpty) {
                      _closeProductDropdown();
                    } else {
                      _showOrUpdateProductDropdown();
                    }
                  },
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: PosLocalization.tr(
                        'Scan barcode / search item / 2*SKU',
                        settings: widget.settings),
                    hintStyle: TextStyle(
                      fontSize: 12.5,
                      color: textSecondary,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded,
                        size: 19, color: Color(0xFF4F46E5)),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.settings.enableVoiceSearch)
                          Tooltip(
                            message: _isVoiceListening
                                ? 'Listening...'
                                : 'Voice Search [Ctrl+M]',
                            child: IconButton(
                              icon: Icon(
                                _isVoiceListening
                                    ? Icons.graphic_eq_rounded
                                    : Icons.mic_none_rounded,
                                size: 17,
                                color: _isVoiceListening
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFF4F46E5),
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              onPressed: _startVoiceSearch,
                            ),
                          ),
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              _closeProductDropdown();
                              _applyProductFilter(immediate: true);
                            },
                            tooltip: PosLocalization.tr('Clear',
                                settings: widget.settings),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: _posShortcutBadge('Esc', isDark: isDark),
                        ),
                      ],
                    ),
                    border: InputBorder.none,
                    filled: false,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 9),
                    isDense: true,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: PosLocalization.tr(
              'Quick Add New Product to Catalog & Bill [Ctrl+N]',
              settings: widget.settings),
          child: InkWell(
            onTap: () => _openQuickCreateCatalogProductDialog(
              initialQuery: _searchController.text.trim(),
            ),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF059669),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add_business_rounded,
                      color: Colors.white, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    PosLocalization.tr('New Product',
                        settings: widget.settings),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: PosLocalization.tr('Fast Price & Stock Checker',
              settings: widget.settings),
          child: InkWell(
            onTap: _openPriceCheckerDialog,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.qr_code_2_rounded,
                  color: Colors.white, size: 18),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message:
              '${PosLocalization.tr('Add Custom Item', settings: widget.settings)} [F11]',
          child: InkWell(
            onTap: _openCustomProductDialog,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.add, color: Colors.white, size: 18),
            ),
          ),
        ),
      ],
    );
  }
}
