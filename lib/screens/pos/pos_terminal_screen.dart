import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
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
import '../../widgets/universal_print_preview_dialog.dart';
import 'quick_customer_dialog.dart';
import 'customer_search_dialog.dart';
import '../expenses/add_expense_dialog.dart';
import 'payment_modal.dart';
import 'receipt_dialog.dart';
import 'parked_sales_dialog.dart';
import 'register_details_dialog.dart';
import 'open_register_dialog.dart';
import 'pos_power_dialogs.dart';
import 'recent_transactions_dialog.dart';
import '../../widgets/calculator_dialog.dart';
import '../products/add_product_dialog.dart';
import '../../services/currency_rate_service.dart';
import '../../services/thermal_printer_service.dart';
import '../../services/localization_service.dart';
import '../../services/weight_scale_service.dart';
import '../../widgets/product_thumbnail.dart';
import '../../utils/currency_formatter.dart';
import '../returns/sales_return_dialog.dart';
import 'components/pos_hotkey_manager.dart';
import 'components/pos_summary_bar.dart';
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

class _PosTerminalScreenState extends ConsumerState<PosTerminalScreen> {
  late Future<DatabaseService> _dbFuture;

  // Resumed Draft / Quotation Tracking
  int? _resumedSaleId;
  String? _resumedInvoiceNo;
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
  final TextEditingController _customWalkInPhoneCtrl = TextEditingController();
  final TextEditingController _customWalkInAddressCtrl =
      TextEditingController();
  final ScrollController _catalogScrollController = ScrollController();

  // Searchable Dropdown Overlays (Customer & Product)
  final LayerLink _customerDropdownLink = LayerLink();
  final GlobalKey _customerBoxKey = GlobalKey();
  OverlayEntry? _customerDropdownOverlay;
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
    _showProductPanel = widget.settings.showPosProductPanel;
    _shortcutsJson = widget.settings.keyboardShortcutsJson;
    _shortcutBindings =
        KeyboardShortcutsService.resolveBindings(_shortcutsJson);
    _dbFuture = DatabaseService.initialize();
    HardwareKeyboard.instance.addHandler(_handlePosGlobalKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(settingsProvider.notifier).setSettings(widget.settings);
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
    HardwareKeyboard.instance.removeHandler(_handlePosGlobalKey);
    LanRealtimeService.instance.wsConnected
        .removeListener(_onLanConnectionStateChanged);
    _lanEventSub?.cancel();
    _catalogSearchDebounce?.cancel();
    _catalogScrollController.removeListener(_onCatalogScroll);
    _catalogScrollController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _customWalkInNameCtrl.dispose();
    _customWalkInPhoneCtrl.dispose();
    _customWalkInAddressCtrl.dispose();
    _closeCustomerDropdown();
    _closeProductDropdown();
    super.dispose();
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
    if (oldWidget.settings.showPosProductPanel !=
        widget.settings.showPosProductPanel) {
      setState(() {
        _showProductPanel = widget.settings.showPosProductPanel;
      });
    }
    if (oldWidget.settings.deploymentMode != widget.settings.deploymentMode ||
        oldWidget.settings.serverHost != widget.settings.serverHost ||
        oldWidget.settings.serverPort != widget.settings.serverPort) {
      unawaited(LanRealtimeService.instance.configure(widget.settings));
    }
  }

  Future<void> _loadInitialData() async {
    _conversionUnitsCache.clear();
    final db = await _dbFuture;
    if (!mounted) return;
    // Await sequentially so sqflite never hits lock-contention watchdog timers in tests.
    final categories = await db.getCategories();
    if (!mounted) return;
    final brands = await db.getBrands();
    if (!mounted) return;
    final firstPage = await db.getProductsPaged(
      categoryId: _selectedCategoryId,
      brandId: _selectedBrandId,
      search: _searchController.text.trim(),
      featuredOnly: _filterFeatured,
      page: 1,
      pageSize: _posPageSize,
      includeTotalCount: false,
    );
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _brands = brands;
      _products = firstPage.items;
      _catalogCursorName = firstPage.nextCursorSortValue;
      _catalogCursorId = firstPage.nextCursorId;
      _catalogHasMore = firstPage.hasMore;
      _loadingMoreCatalog = false;
      _loadingCatalog = false;
    });

    final customers = await db.getContacts(type: 'customer');
    if (!mounted) return;
    final customerGroups = await db.getCustomerGroups();
    if (!mounted) return;
    final taxRates = await db.getTaxRates();
    if (!mounted) return;
    final taxGroups = await db.getTaxGroups();
    if (!mounted) return;
    final List<ParkedSale> parked = (widget.settings.isLanSecondaryTerminal &&
            widget.settings.serverHost.trim().isNotEmpty &&
            !Platform.environment.containsKey('FLUTTER_TEST'))
        ? await LanRealtimeService.instance.fetchCounterDrafts()
        : await db.getParkedSales();
    if (!mounted) return;
    final activeReg = await ref.read(activeRegisterProvider.future);
    if (!mounted) return;
    final commissionAgents = await db.getCommissionAgents(activeOnly: true);
    if (!mounted) return;
    final discountRules = await db.getDiscountRules(activeOnly: true);
    if (!mounted) return;
    final locations = await db.getBusinessLocations();
    if (!mounted) return;
    await PromotionsService.instance.loadSettings();
    if (!mounted) return;

    final Contact? defaultCust = customers.cast<Contact?>().firstWhere(
          (c) =>
              c!.name.toLowerCase().contains('walk-in') ||
              c.name.toLowerCase().contains('walk in'),
          orElse: () => customers.isNotEmpty ? customers.first : null,
        );

    final validLocId = locations.any((l) => l.id == _selectedLocationId)
        ? _selectedLocationId
        : (locations.isNotEmpty && locations.first.id != null
            ? locations.first.id!
            : 1);

    setState(() {
      _customers = customers;
      _customerGroups = customerGroups;
      _locations = locations;
      _selectedLocationId = validLocId;
      _taxRates = taxRates;
      _taxGroups = taxGroups;
      _selectedCustomer = defaultCust;
      _parkedCount = parked.length;
      _commissionAgents = commissionAgents;
      _discountRules = discountRules;
    });
    if (ref.read(cartProvider).isTaxInclusive !=
        widget.settings.taxInclusivePricing) {
      ref
          .read(cartProvider.notifier)
          .setTaxInclusive(widget.settings.taxInclusivePricing);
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
    final page = await db.getProductsPaged(
      categoryId: _selectedCategoryId,
      brandId: _selectedBrandId,
      search: _searchController.text.trim(),
      featuredOnly: _filterFeatured,
      page: 1,
      pageSize: _posPageSize,
      includeTotalCount: false,
    );
    if (!mounted || token != _catalogQueryToken) return;
    setState(() {
      _products = page.items;
      _catalogCursorName = page.nextCursorSortValue;
      _catalogCursorId = page.nextCursorId;
      _catalogHasMore = page.hasMore;
      _loadingMoreCatalog = false;
      _loadingCatalog = false;
    });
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
    if (!mounted || token != _catalogQueryToken) return;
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
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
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
            Text('Filter by Category',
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
                title: Text('All Categories',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: textPrimary)),
                trailing: _selectedCategoryId == null
                    ? const Icon(Icons.check_circle,
                        color: Color(0xFF4F46E5), size: 20)
                    : null,
                onTap: () {
                  setState(() => _selectedCategoryId = null);
                  _applyProductFilter();
                  Navigator.pop(ctx);
                },
              ),
              Divider(height: 1, color: borderColor),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _categories.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: borderColor),
                  itemBuilder: (_, i) {
                    final cat = _categories[i];
                    final isSel = _selectedCategoryId == cat.id;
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
                        setState(() => _selectedCategoryId = cat.id);
                        _applyProductFilter();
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

  void _showBrandFilterDialog() {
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
            Text('Filter by Brand',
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
                title: Text('All Brands',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: textPrimary)),
                trailing: _selectedBrandId == null
                    ? const Icon(Icons.check_circle,
                        color: Color(0xFF4F46E5), size: 20)
                    : null,
                onTap: () {
                  setState(() => _selectedBrandId = null);
                  _applyProductFilter();
                  Navigator.pop(ctx);
                },
              ),
              Divider(height: 1, color: borderColor),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _brands.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: borderColor),
                  itemBuilder: (_, i) {
                    final b = _brands[i];
                    final isSel = _selectedBrandId == b.id;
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
                        setState(() => _selectedBrandId = b.id);
                        _applyProductFilter();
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

  void _showOrderDiscountDialog() {
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
      ScaffoldMessenger.of(context).showSnackBar(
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

    String tempType = _discountType;
    final controller = TextEditingController(
      text: _discountValue > 0
          ? (_discountValue.truncateToDouble() == _discountValue
              ? _discountValue.toInt().toString()
              : _discountValue.toString())
          : '',
    );
    final currency = widget.settings.currencySymbol;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final inputVal = double.tryParse(controller.text.trim()) ?? 0.0;
          double calcDiscAmt = 0.0;
          if (tempType == 'percentage') {
            calcDiscAmt =
                (_subtotal * (inputVal / 100.0)).clamp(0.0, _subtotal);
          } else {
            calcDiscAmt = inputVal.clamp(0.0, _subtotal);
          }
          final newTotal =
              (_subtotal - calcDiscAmt + _orderTax + _shippingCharge)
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
                Text('Order Discount System',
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
                  Text('Discount Type',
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
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(fontSize: 14, color: textPrimary),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: inputBg,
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
                            Text('$currency ${_subtotal.toStringAsFixed(2)}',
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
                                '- $currency ${calcDiscAmt.toStringAsFixed(2)}',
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
                            const Text('New Total Payable:',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF16A34A))),
                            Text('$currency ${newTotal.toStringAsFixed(2)}',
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
                  setState(() {
                    _manualOrderDiscountOverride = true;
                    _appliedPromoRuleName = '';
                  });
                  ref
                      .read(cartProvider.notifier)
                      .setOrderDiscount('fixed', 0.0);
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('Discount removed.'),
                      backgroundColor: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFF475569),
                      duration: const Duration(milliseconds: 900),
                    ),
                  );
                },
                child: const Text('Clear Discount',
                    style: TextStyle(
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
                  final parsed = double.tryParse(controller.text.trim()) ?? 0.0;

                  if (tempType == 'percentage' && parsed > maxDiscPercent) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                            'Limit Exceeded: Maximum authorized discount for this salesman is ${maxDiscPercent.toStringAsFixed(0)}%!'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }

                  if (tempType == 'fixed' && _subtotal > 0) {
                    final effectivePct = (parsed / _subtotal) * 100.0;
                    if (effectivePct > maxDiscPercent) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Fixed discount exceeds your maximum authorized rate of ${maxDiscPercent.toStringAsFixed(0)}%!'),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return;
                    }
                  }

                  final totalCartCost = _cart.fold(
                    0.0,
                    (sum, it) =>
                        sum +
                        it.product.purchasePrice *
                            (it.unitMultiplier > 0 ? it.unitMultiplier : 1.0) *
                            it.quantity,
                  );
                  final netOrderTotal = _subtotal - calcDiscAmt;
                  if (totalCartCost > 0 &&
                      netOrderTotal < totalCartCost - 0.01) {
                    final isSuper = currentUser?.isSuperAdmin == true;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isSuper
                              ? 'Loss Guard Blocked: Total invoice after discount ($currency${netOrderTotal.toStringAsFixed(2)}) cannot be lower than total cost ($currency${totalCartCost.toStringAsFixed(2)})!'
                              : PosLocalization.tr(
                                  'Loss Guard Blocked: Total invoice after discount cannot be lower than total cost price!',
                                  settings: widget.settings),
                        ),
                        backgroundColor: Colors.red,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                    return;
                  }

                  setState(() {
                    _manualOrderDiscountOverride = true;
                    _appliedPromoRuleName = '';
                  });
                  ref
                      .read(cartProvider.notifier)
                      .setOrderDiscount(tempType, parsed);
                  Navigator.pop(ctx);

                  final saved = _calculatedDiscount;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _discountValue > 0
                            ? 'Discount applied: $currency ${saved.toStringAsFixed(2)} saved!'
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

  Widget _presetChip(String label, double val, TextEditingController c,
      StateSetter setDlgState,
      [bool isDark = false]) {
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

  void _toggleWholesaleMode() {
    ref.read(cartProvider.notifier).toggleWholesaleMode();
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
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

  Future<void> _openCustomProductDialog() async {
    final dbUnits = await (await _dbFuture).getUnits();
    if (!mounted) return;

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

    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    String selectedUnit = 'Pc';
    final currency = widget.settings.currencySymbol;

    final commonUnits = [
      'Pc',
      'Kg',
      'Ltr',
      'Mtr',
      'Box',
      'Ctn',
      'Pkt',
      'Bag',
      'Dzn',
      'Sq Ft',
      'Roll'
    ];

    String? generalError;
    String? nameError;
    String? priceError;
    String? qtyError;

    bool isCustomUnitDecimalAllowed(String unit) {
      final u = unit.toLowerCase().trim();
      for (final dbUnit in dbUnits) {
        final a = dbUnit.actualName.toLowerCase().trim();
        final s = dbUnit.shortName.toLowerCase().trim();
        if (u == a || u == s || u == '$a ($s)') {
          return dbUnit.allowDecimal;
        }
      }
      return u == 'kg' ||
          u == 'ltr' ||
          u == 'mtr' ||
          u == 'sq ft' ||
          u == 'roll';
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          return AlertDialog(
            backgroundColor: cardBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0x1F4F46E5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.flash_on_rounded,
                      color: Color(0xFF4F46E5), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Add Custom Item',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: textPrimary),
                      ),
                      Text(
                        'Sell uncataloged walk-in item, loose weight, cut or service directly',
                        style: TextStyle(fontSize: 11, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close, size: 20, color: textSecondary),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (generalError != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFFEF4444)
                                  .withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                color: Color(0xFFDC2626), size: 17),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                generalError!,
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFDC2626)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Text('Item Description / Name *',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      onChanged: (_) {
                        if (nameError != null || generalError != null) {
                          setDlgState(() {
                            nameError = null;
                            generalError = null;
                          });
                        }
                      },
                      style: TextStyle(fontSize: 14, color: textPrimary),
                      decoration: InputDecoration(
                        hintText:
                            'e.g. Loose Sugar, Cut Iron 10m, Labor Charge, Custom Part',
                        hintStyle:
                            TextStyle(fontSize: 12, color: textSecondary),
                        errorText: nameError,
                        filled: true,
                        fillColor: inputBg,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: inputBorder)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: inputBorder)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 14),

                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Unit Price ($currency) *',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: priceCtrl,
                                onChanged: (_) {
                                  if (priceError != null ||
                                      generalError != null) {
                                    setDlgState(() {
                                      priceError = null;
                                      generalError = null;
                                    });
                                  }
                                },
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style:
                                    TextStyle(fontSize: 14, color: textPrimary),
                                decoration: InputDecoration(
                                  hintText: '0.00',
                                  hintStyle: TextStyle(
                                      fontSize: 12, color: textSecondary),
                                  errorText: priceError,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide:
                                          BorderSide(color: inputBorder)),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide:
                                          BorderSide(color: inputBorder)),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  isCustomUnitDecimalAllowed(selectedUnit)
                                      ? 'Quantity (Decimals OK) *'
                                      : 'Quantity (Whole #) *',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: qtyCtrl,
                                onChanged: (val) {
                                  final decOk =
                                      isCustomUnitDecimalAllowed(selectedUnit);
                                  final parsed = double.tryParse(val.trim());
                                  String? nextErr;
                                  if (val.trim().isNotEmpty && parsed == null) {
                                    nextErr = 'Enter a valid number';
                                  } else if (parsed != null && parsed <= 0) {
                                    nextErr = 'Must be > 0';
                                  } else if (!decOk &&
                                      (val.contains('.') ||
                                          (parsed != null &&
                                              parsed !=
                                                  parsed.roundToDouble()))) {
                                    nextErr =
                                        'Decimals not allowed for $selectedUnit';
                                  }
                                  setDlgState(() {
                                    qtyError = nextErr;
                                    generalError = null;
                                  });
                                },
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style:
                                    TextStyle(fontSize: 14, color: textPrimary),
                                decoration: InputDecoration(
                                  hintText: '1',
                                  hintStyle: TextStyle(
                                      fontSize: 12, color: textSecondary),
                                  errorText: qtyError,
                                  errorMaxLines: 2,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide:
                                          BorderSide(color: inputBorder)),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide:
                                          BorderSide(color: inputBorder)),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Quick decimal quantity presets
                    Row(
                      children: [
                        Text('Quick Qty: ',
                            style:
                                TextStyle(fontSize: 11, color: textSecondary)),
                        Wrap(
                          spacing: 5,
                          children: (isCustomUnitDecimalAllowed(selectedUnit)
                                  ? [0.25, 0.5, 1.0, 1.5, 2.5, 5.0]
                                  : [1.0, 2.0, 3.0, 5.0, 10.0])
                              .map((q) {
                            return InkWell(
                              onTap: () {
                                qtyCtrl.text = q == q.toInt()
                                    ? q.toInt().toString()
                                    : q.toString();
                                setDlgState(() {
                                  qtyError = null;
                                  generalError = null;
                                });
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: borderColor, width: 0.8),
                                ),
                                child: Text(
                                  q == q.toInt()
                                      ? q.toInt().toString()
                                      : q.toString(),
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: textPrimary),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    Text('Measurement Unit',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: commonUnits.map((u) {
                        final isSel = selectedUnit == u;
                        return InkWell(
                          onTap: () => setDlgState(() {
                            selectedUnit = u;
                            final parsed = double.tryParse(qtyCtrl.text.trim());
                            final decOk = isCustomUnitDecimalAllowed(u);
                            if (!decOk &&
                                (qtyCtrl.text.contains('.') ||
                                    (parsed != null &&
                                        parsed != parsed.roundToDouble()))) {
                              qtyError = 'Decimals not allowed for $u';
                            } else {
                              qtyError = null;
                            }
                          }),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFF4F46E5)
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              u,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isSel ? Colors.white : textPrimary,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel', style: TextStyle(color: textSecondary)),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final price = double.tryParse(priceCtrl.text.trim());
                  final rawQty = qtyCtrl.text.trim();
                  final qty = double.tryParse(rawQty);
                  final decOk = isCustomUnitDecimalAllowed(selectedUnit);

                  String? nextNameErr =
                      name.isEmpty ? 'Item description is required' : null;
                  String? nextPriceErr = (price == null || price <= 0)
                      ? 'Enter a valid price > 0'
                      : null;
                  String? nextQtyErr;
                  if (rawQty.isEmpty) {
                    nextQtyErr = 'Quantity is required';
                  } else if (qty == null) {
                    nextQtyErr = 'Enter a valid number';
                  } else if (qty <= 0) {
                    nextQtyErr = 'Must be > 0';
                  } else if (!decOk &&
                      (rawQty.contains('.') || qty != qty.roundToDouble())) {
                    nextQtyErr = 'Decimals not allowed for $selectedUnit';
                  }

                  if (nextNameErr != null ||
                      nextPriceErr != null ||
                      nextQtyErr != null ||
                      price == null ||
                      qty == null) {
                    setDlgState(() {
                      nameError = nextNameErr;
                      priceError = nextPriceErr;
                      qtyError = nextQtyErr;
                      generalError = null;
                    });
                    return;
                  }
                  final double validPrice = price;
                  final double validQty = qty;
                  Navigator.pop(ctx);
                  final customProduct = Product(
                    id: null,
                    name: name,
                    sku:
                        'OPEN-${DateTime.now().millisecondsSinceEpoch % 100000}',
                    barcode: '',
                    unit: selectedUnit,
                    purchasePrice: validPrice,
                    sellingPrice: validPrice,
                    stockQuantity: 9999.0,
                  );
                  ref.read(cartProvider.notifier).addCustomItem(
                        CartItem(
                          product: customProduct,
                          quantity: validQty,
                          unitPrice: validPrice,
                          packDiscount: _isWholesaleMode
                              ? _wholesaleDiscountPercent
                              : 0.0,
                        ),
                      );
                },
                icon: const Icon(Icons.add_shopping_cart, size: 18),
                label: const Text('Add to Cart'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openQuantityDialog(CartItem item, int index) async {
    final conversionUnits = await _getCachedConversionUnits(item.product);
    if (!mounted) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;

    final s = widget.settings;
    final String activeUnitName = item.selectedUnitName ??
        (item.product.unit.isNotEmpty ? item.product.unit : 'Pieces');
    final double activeMult =
        item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
    final double activeUnitPrice = item.unitPrice;

    Unit? matchedUnit;
    final targetUnitLower = activeUnitName.toLowerCase().trim();
    for (final u in conversionUnits) {
      final a = u.actualName.toLowerCase().trim();
      final sh = u.shortName.toLowerCase().trim();
      if (targetUnitLower == a ||
          targetUnitLower == sh ||
          targetUnitLower == '$a ($sh)') {
        matchedUnit = u;
        break;
      }
    }

    final initialQty = item.quantity == item.quantity.toInt()
        ? item.quantity.toInt().toString()
        : item.quantity.toString();
    final qtyCtrl = TextEditingController(text: initialQty);

    final rawUnit = activeUnitName.toLowerCase().trim();

    // 1. Weight / Weighed items (ØªÙˆÙ„Ù†Û’ ÙˆØ§Ù„Ø§ ÙˆØ²Ù† - Ú©Ù„ÙˆØŒ Ú¯Ø±Ø§Ù…ØŒ Ù…Ù†ØŒ Ø¯Ú¾Ú‘ÛŒ)
    final isWeight = rawUnit.contains('kg') ||
        rawUnit.contains('kilo') ||
        rawUnit.contains('gram') ||
        rawUnit.contains('gm') ||
        rawUnit == 'g' ||
        rawUnit.contains('mann') ||
        rawUnit.contains('maund') ||
        rawUnit.contains('dhari') ||
        rawUnit.contains('pao') ||
        rawUnit.contains('ton') ||
        rawUnit.contains('bori') ||
        rawUnit.contains('sack');

    // 2. Liquid / Volume items (Ù…Ø§Ø¦Ø¹ Ù¾ÛŒÙ…Ø§Ø¦Ø´ - Ù„ÛŒÙ¹Ø±ØŒ Ù…Ù„ÛŒ Ù„ÛŒÙ¹Ø±)
    final isLiquid = rawUnit.contains('liter') ||
        rawUnit.contains('litre') ||
        rawUnit.contains('ltr') ||
        rawUnit.contains('ml') ||
        rawUnit.contains('gallon') ||
        rawUnit.contains('gal');

    // 3. Length / Fabric / Measurement (Ù¾ÛŒÙ…Ø§Ø¦Ø´ - Ù…ÛŒÙ¹Ø±ØŒ Ú¯Ø²ØŒ ÙÙ¹ØŒ Ø§Ù†Ú†)
    final isMeasurement = rawUnit.contains('meter') ||
        rawUnit.contains('mtr') ||
        rawUnit == 'm' ||
        rawUnit.contains('ghaz') ||
        rawUnit.contains('guz') ||
        rawUnit.contains('yard') ||
        rawUnit.contains('yd') ||
        rawUnit.contains('foot') ||
        rawUnit.contains('feet') ||
        rawUnit.contains('ft') ||
        rawUnit.contains('inch') ||
        rawUnit.contains('sqft') ||
        rawUnit.contains('sqm') ||
        rawUnit.contains('marla');

    // Respect exact allowDecimal setting from the matched unit first.
    final bool allowDecimal =
        matchedUnit?.allowDecimal ?? (isWeight || isMeasurement || isLiquid);

    // Dynamic Headers, Colors, and Presets
    final String dlgTitle;
    final IconData dlgIcon;
    final Color dlgColor;
    final String inputLabel;
    final List<Map<String, dynamic>> presets;

    if (isWeight) {
      dlgTitle = PosLocalization.tr('Adjust Weight', settings: s);
      dlgIcon = Icons.scale_rounded;
      dlgColor = const Color(0xFFD97706);
      inputLabel =
          '${PosLocalization.tr('Adjust Weight', settings: s)} ($activeUnitName)';
      presets = allowDecimal
          ? [
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 0.25, unitCategory: 'weight', settings: s),
                'val': 0.25
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 0.50, unitCategory: 'weight', settings: s),
                'val': 0.50
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 0.75, unitCategory: 'weight', settings: s),
                'val': 0.75
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 1.0, unitCategory: 'weight', settings: s),
                'val': 1.0
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 2.0, unitCategory: 'weight', settings: s),
                'val': 2.0
              },
            ]
          : const [];
    } else if (isMeasurement) {
      dlgTitle = PosLocalization.tr('Adjust Measurement', settings: s);
      dlgIcon = Icons.straighten_rounded;
      dlgColor = const Color(0xFF0D9488);
      inputLabel =
          '${PosLocalization.tr('Adjust Measurement', settings: s)} ($activeUnitName)';
      presets = allowDecimal
          ? [
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 0.50, unitCategory: 'length', settings: s),
                'val': 0.50
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 1.0, unitCategory: 'length', settings: s),
                'val': 1.0
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 2.0, unitCategory: 'length', settings: s),
                'val': 2.0
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 5.0, unitCategory: 'length', settings: s),
                'val': 5.0
              },
            ]
          : const [];
    } else if (isLiquid) {
      dlgTitle = PosLocalization.tr('Adjust Volume', settings: s);
      dlgIcon = Icons.water_drop_outlined;
      dlgColor = const Color(0xFF0284C7);
      inputLabel =
          '${PosLocalization.tr('Adjust Volume', settings: s)} ($activeUnitName)';
      presets = allowDecimal
          ? [
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 0.25, unitCategory: 'volume', settings: s),
                'val': 0.25
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 0.50, unitCategory: 'volume', settings: s),
                'val': 0.50
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 1.0, unitCategory: 'volume', settings: s),
                'val': 1.0
              },
              {
                'label': PosLocalization.quickQuantityLabel(
                    val: 2.0, unitCategory: 'volume', settings: s),
                'val': 2.0
              },
            ]
          : const [];
    } else {
      // Discrete / Count Units
      dlgTitle = PosLocalization.tr('Adjust Quantity', settings: s);
      dlgIcon = Icons.inventory_2_outlined;
      dlgColor = const Color(0xFF4F46E5);
      inputLabel =
          '${PosLocalization.tr('Adjust Quantity', settings: s)} ($activeUnitName)';
      presets = const [];
    }

    String? validateQtyText(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        return 'Quantity is required';
      }
      final parsed = double.tryParse(trimmed);
      if (parsed == null) {
        return 'Enter a valid number';
      }
      if (parsed <= 0 && !item.isReturnItem) {
        return 'Quantity must be greater than 0';
      }
      if (!allowDecimal &&
          (trimmed.contains('.') || parsed != parsed.roundToDouble())) {
        return 'Decimal values are not allowed for "$activeUnitName"';
      }
      return null;
    }

    String? fieldError = validateQtyText(initialQty);
    String? generalError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final parsedPreview = double.tryParse(qtyCtrl.text.trim());
          final previewQty = (fieldError == null && parsedPreview != null)
              ? parsedPreview
              : 0.0;
          final totalVal = previewQty * activeUnitPrice;

          return Dialog(
            backgroundColor: cardBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header (overflow-safe)
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: dlgColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(dlgIcon, color: dlgColor, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                dlgTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: textPrimary),
                              ),
                              Text(
                                item.displayName,
                                style: TextStyle(
                                    fontSize: 11, color: textSecondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon:
                              Icon(Icons.close, size: 20, color: textSecondary),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    if (generalError != null) ...[
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFFEF4444).withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFFEF4444)
                                  .withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                color: Color(0xFFEF4444), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                generalError!,
                                style: const TextStyle(
                                  color: Color(0xFFDC2626),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Compact Unit & Rate Banner (overflow-safe)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  PosLocalization.tr('Unit',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 10, color: textSecondary),
                                ),
                                Text(
                                  activeUnitName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: textPrimary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('Rate',
                                  style: TextStyle(
                                      fontSize: 10, color: textSecondary)),
                              Text(
                                  '${widget.settings.currencySymbol} ${activeUnitPrice.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: Color(0xFF10B981))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Direct input field with Step Buttons [-] and [+]
                    Text(inputLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: textPrimary)),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: IconButton(
                            tooltip: 'Decrease',
                            onPressed: () {
                              double q =
                                  double.tryParse(qtyCtrl.text.trim()) ?? 1.0;
                              final step =
                                  !allowDecimal ? 1.0 : (isWeight ? 0.25 : 0.5);
                              q = allowDecimal
                                  ? (q - step).clamp(0.0, 99999.0)
                                  : (q.floor() - 1).clamp(1, 99999).toDouble();
                              final nextText = q == q.toInt()
                                  ? q.toInt().toString()
                                  : q.toString();
                              qtyCtrl.text = nextText;
                              setDlgState(() {
                                fieldError = validateQtyText(nextText);
                                generalError = null;
                              });
                            },
                            icon: const Icon(Icons.remove_circle_outline,
                                size: 28, color: Colors.red),
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            autofocus: true,
                            keyboardType: allowDecimal
                                ? const TextInputType.numberWithOptions(
                                    decimal: true)
                                : TextInputType.number,
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: textPrimary),
                            textAlign: TextAlign.center,
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: inputBg,
                              suffixText: activeUnitName,
                              suffixStyle: TextStyle(
                                  fontWeight: FontWeight.bold, color: dlgColor),
                              errorText: fieldError,
                              errorMaxLines: 2,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            onChanged: (val) => setDlgState(() {
                              fieldError = validateQtyText(val);
                              generalError = null;
                            }),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: IconButton(
                            tooltip: 'Increase',
                            onPressed: () {
                              double q =
                                  double.tryParse(qtyCtrl.text.trim()) ?? 0.0;
                              final step =
                                  !allowDecimal ? 1.0 : (isWeight ? 0.25 : 0.5);
                              q = allowDecimal
                                  ? (q + step)
                                  : (q.floor() + 1).toDouble();
                              final nextText = q == q.toInt()
                                  ? q.toInt().toString()
                                  : q.toString();
                              qtyCtrl.text = nextText;
                              setDlgState(() {
                                fieldError = validateQtyText(nextText);
                                generalError = null;
                              });
                            },
                            icon: const Icon(Icons.add_circle_outline,
                                size: 28, color: Colors.green),
                          ),
                        ),
                      ],
                    ),
                    if (isWeight && allowDecimal) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFD97706),
                          side: const BorderSide(
                              color: Color(0xFFD97706), width: 1.2),
                          padding: const EdgeInsets.symmetric(
                              vertical: 10, horizontal: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.scale_rounded, size: 20),
                        label: const Text(
                          'Read Electronic Scale (RS-232 / COM)',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        onPressed: () async {
                          final reading = await WeightScaleService.instance
                              .readScaleWeight();
                          if (reading != null) {
                            final nextText = reading.weight.toString();
                            qtyCtrl.text = nextText;
                            setDlgState(() {
                              fieldError = validateQtyText(nextText);
                              generalError = null;
                            });
                          } else {
                            final ports = await WeightScaleService.instance
                                .getAvailableComPorts();
                            final portsStr = ports.isEmpty
                                ? 'None detected'
                                : ports.join(', ');
                            if (ctx.mounted) {
                              setDlgState(() {
                                generalError =
                                    'Scale not responding on $portsStr.';
                              });
                            }
                          }
                        },
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Quick presets only for weight / liquid / measurement items with allowDecimal
                    if (presets.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: presets.take(5).map((p) {
                          return InkWell(
                            onTap: () {
                              final val = p['val'] as num;
                              final nextText = val == val.toInt()
                                  ? val.toInt().toString()
                                  : val.toString();
                              qtyCtrl.text = nextText;
                              setDlgState(() {
                                fieldError = validateQtyText(nextText);
                                generalError = null;
                              });
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: borderColor),
                              ),
                              child: Text(
                                p['label'] as String,
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: textPrimary),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Total Calculation Preview
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('Calculated Line Total:',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                    color: textPrimary)),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${widget.settings.currencySymbol} ${totalVal.toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: Color(0xFF059669)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Actions
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text('Cancel',
                              style: TextStyle(color: textSecondary)),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: () {
                            final nextFieldErr = validateQtyText(qtyCtrl.text);
                            if (nextFieldErr != null) {
                              setDlgState(() {
                                fieldError = nextFieldErr;
                                generalError = null;
                              });
                              return;
                            }
                            final newQty = double.parse(qtyCtrl.text.trim());
                            final stockErr = _checkCartBaseQtyError(
                                item, index, newQty, activeMult);
                            if (stockErr != null) {
                              setDlgState(() {
                                fieldError = null;
                                generalError = stockErr;
                              });
                              return;
                            }
                            ref
                                .read(cartProvider.notifier)
                                .setQuantity(index, newQty);
                            Navigator.pop(ctx);
                          },
                          icon: const Icon(Icons.check, size: 16),
                          label: const Text('Apply Quantity'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: dlgColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(qtyCtrl.dispose);
  }

  String _productUnitCacheKey(Product p) =>
      '${p.id ?? p.name}|${p.unit}|${p.subUnitIds ?? ''}|${p.secondaryUnit ?? ''}|${p.packSize}';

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
    return item.product.stockQuantity;
  }

  double _cartBaseQtyForId(int? productId, int? variationId,
      {int? excludeIndex}) {
    if (productId == null) return 0.0;
    double sum = 0.0;
    for (int i = 0; i < _cart.length; i++) {
      if (excludeIndex != null && i == excludeIndex) continue;
      final it = _cart[i];
      if (it.product.id == productId && it.variationId == variationId) {
        sum += it.quantity * it.unitMultiplier;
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
    if (widget.settings.allowOverselling || item.isReturnItem) return null;
    final maxStock = _maxStockForCartItem(item);
    final otherBase = _cartBaseQtyForId(
      item.product.id,
      item.variationId,
      excludeIndex: index,
    );
    final mult = newMultiplier > 0 ? newMultiplier : 1.0;
    final neededBase = otherBase + (newQty * mult);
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
      ScaffoldMessenger.of(context).showSnackBar(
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
      ScaffoldMessenger.of(context).showSnackBar(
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
          // Single-unit product: show clean static unit badge (no misleading dropdown arrow)
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                width: 0.8,
              ),
            ),
            child: Text(
              currentUnitLabel.isNotEmpty ? currentUnitLabel : 'Pc',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
              ),
            ),
          );
        }

        // Multi-unit product: Ultimate POS style inline dropdown (no modal dialog!)
        final group = ref.watch(cartProvider).activeCustomerGroup;
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 118),
          child: PopupMenuButton<Unit>(
            tooltip: 'Switch unit (${units.length} available)',
            position: PopupMenuPosition.under,
            constraints: const BoxConstraints(
              minWidth: 240,
              maxWidth: 320,
              maxHeight: 300,
            ),
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            onSelected: (u) => _onCartItemUnitChanged(item, index, u),
            itemBuilder: (menuCtx) {
              return units.map((u) {
                final isCur = currentUnitLabel.toLowerCase() ==
                    u.actualName.toLowerCase().trim();
                final rawRate = item.basePrice * u.baseUnitMultiplier;
                final rate =
                    group != null ? group.applyPricing(rawRate) : rawRate;
                final multLabel = u.baseUnitMultiplier == 1.0
                    ? 'Base (1x)'
                    : '${u.baseUnitMultiplier == u.baseUnitMultiplier.roundToDouble() ? u.baseUnitMultiplier.toInt() : u.baseUnitMultiplier}x ${item.product.unit}';
                return PopupMenuItem<Unit>(
                  value: u,
                  height: 44,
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
                        '${widget.settings.currencySymbol} ${rate.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList();
            },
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
    final priceCtrl =
        TextEditingController(text: item.unitPrice.toStringAsFixed(2));
    final bonusCtrl = TextEditingController(
      text: item.bonusQuantity > 0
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
    final currency = widget.settings.currencySymbol;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final curUnitPrice =
              double.tryParse(priceCtrl.text.trim()) ?? item.unitPrice;
          final curBonus = double.tryParse(bonusCtrl.text.trim()) ?? 0.0;
          final curDiscVal = double.tryParse(discCtrl.text.trim()) ?? 0.0;
          final packVal = curUnitPrice * item.quantity;
          double lineDiscAmt = 0.0;
          if (lineDiscType == 'percentage') {
            lineDiscAmt = (packVal * (curDiscVal / 100.0)).clamp(0.0, packVal);
          } else {
            lineDiscAmt = curDiscVal.clamp(0.0, packVal);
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
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.lock_rounded,
                                  size: 10, color: Color(0xFFD97706)),
                              SizedBox(width: 3),
                              Text('Locked by Owner',
                                  style: TextStyle(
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
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: TextStyle(
                        fontSize: 14,
                        color: !canEditPrice
                            ? const Color(0xFF94A3B8)
                            : textPrimary),
                    decoration: InputDecoration(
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
                      child: const Row(
                        children: [
                          Icon(Icons.lock_outline, color: Colors.red, size: 16),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Discounts are restricted for this account by the Business Owner.',
                              style: TextStyle(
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
                        Text('Discount Type',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: textSecondary)),
                        const SizedBox(width: 16),
                        Text('Max Limit: ${maxDiscPercent.toStringAsFixed(0)}%',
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
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(fontSize: 14, color: textPrimary),
                      decoration: InputDecoration(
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          PosLocalization.tr('Bonus / Free Qty',
                              settings: widget.settings),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: textSecondary),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: bonusCtrl,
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
                          onChanged: (_) => setDlgState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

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
                            'Line Subtotal (${item.quantity.toInt()} + ${curBonus.toInt()} free):',
                            style:
                                TextStyle(fontSize: 12, color: textSecondary)),
                        Text('$currency ${lineSubtotal.toStringAsFixed(2)}',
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
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              'Permission Denied: Changing unit prices is not authorized for this salesman account.'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (newDisc > 0 && !canGiveDiscount) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text(
                              'Permission Denied: Discounts are disabled for this account.'),
                          backgroundColor: Colors.red),
                    );
                    return;
                  }

                  if (lineDiscType == 'percentage' &&
                      newDisc > maxDiscPercent) {
                    ScaffoldMessenger.of(context).showSnackBar(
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
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                            content: Text(
                                'Fixed discount exceeds maximum allowed rate of ${maxDiscPercent.toStringAsFixed(0)}%!'),
                            backgroundColor: Colors.red),
                      );
                      return;
                    }
                  }

                  double effectiveDiscAmt = 0.0;
                  if (lineDiscType == 'percentage') {
                    effectiveDiscAmt = (newPrice * (newDisc / 100.0));
                  } else {
                    effectiveDiscAmt =
                        item.quantity > 0 ? (newDisc / item.quantity) : newDisc;
                  }
                  final netSellingPerUnit = newPrice - effectiveDiscAmt;
                  final minCostPrice = item.product.purchasePrice *
                      (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);

                  if (minCostPrice > 0 &&
                      netSellingPerUnit < minCostPrice - 0.01) {
                    final isSuper = currentUser?.isSuperAdmin == true;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isSuper
                              ? 'Loss Guard Blocked: Net selling price ($currency${netSellingPerUnit.toStringAsFixed(2)}) cannot be lower than purchase cost ($currency${minCostPrice.toStringAsFixed(2)}) to prevent business loss!'
                              : PosLocalization.tr(
                                  'Loss Guard Blocked: Net selling price cannot be lower than purchase cost price!',
                                  settings: widget.settings),
                        ),
                        backgroundColor: Colors.red,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                    return;
                  }

                  final newBonus =
                      (double.tryParse(bonusCtrl.text.trim()) ?? 0.0)
                          .clamp(0.0, 99999.0);
                  ref.read(cartProvider.notifier).updateLineItem(
                        index,
                        unitPrice: newPrice,
                        discount: lineDiscType == 'percentage' ? 0.0 : newDisc,
                        packDiscount:
                            lineDiscType == 'percentage' ? newDisc : 0.0,
                        discountType: lineDiscType,
                        discountValue: newDisc,
                        bonusQuantity: newBonus,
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

  Future<void> _showOrderTaxDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    if (_taxRates.isEmpty || _taxGroups.isEmpty) {
      final db = await _dbFuture;
      final rates = await db.getTaxRates();
      final groups = await db.getTaxGroups();
      if (mounted) {
        setState(() {
          _taxRates = rates;
          _taxGroups = groups;
        });
      }
    }
    if (!mounted) return;

    final cartSnap = ref.read(cartProvider);
    final taxableBase = cartSnap.taxableSubtotal;
    final controller = TextEditingController(
        text: _orderTax > 0 ? _orderTax.toStringAsFixed(2) : '');
    final currency = widget.settings.currencySymbol;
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
          title: Text('Order Tax & Compound Tax Groups',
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
                  if (_taxGroups.isNotEmpty) ...[
                    Text(
                        'Compound / Group Taxes (Taxable: $currency${taxableBase.toStringAsFixed(2)}):',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _taxGroups.map((g) {
                        final selected = chosenGroup?.id == g.id;
                        final eff = g.computeEffectiveRate(_taxRates);
                        return ChoiceChip(
                          label: Text(
                            '${g.name} (${g.isCompound ? "Compound" : "Additive"} ${eff.toStringAsFixed(2)}%)',
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: selected,
                          onSelected: (_) {
                            final bd =
                                g.calculateBreakdown(taxableBase, _taxRates);
                            final tot =
                                g.calculateTotalTax(taxableBase, _taxRates);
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
                  if (_taxRates.isNotEmpty) ...[
                    Text('Single Tax Rates:',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _taxRates.map((r) {
                        final selected =
                            chosenRate?.id == r.id && chosenGroup == null;
                        return ChoiceChip(
                          label: Text(
                              '${r.name} (${r.amount.toStringAsFixed(1)}%)',
                              style: const TextStyle(fontSize: 11)),
                          selected: selected,
                          onSelected: (_) {
                            final amt = double.parse(
                                (taxableBase * (r.amount / 100.0))
                                    .toStringAsFixed(2));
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
                                Text('$currency${e.value.toStringAsFixed(2)}',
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
                  notifier.applyTaxGroup(chosenGroup, _taxRates);
                } else if (chosenRate != null) {
                  notifier.applyTaxRate(chosenRate);
                } else {
                  final parsed = double.tryParse(controller.text.trim()) ?? 0.0;
                  notifier.setOrderTax(parsed < 0.0 ? 0.0 : parsed);
                }
                Navigator.pop(ctx);
              },
              child: const Text('Apply Tax'),
            ),
          ],
        ),
      ),
    );
  }

  void _showShippingDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    final controller = TextEditingController(
        text: _shippingCharge > 0 ? _shippingCharge.toString() : '');
    final currency = widget.settings.currencySymbol;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('Shipping & Delivery Charges',
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 16, color: textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Enter Delivery / Shipping Charge:',
                style: TextStyle(fontSize: 12, color: textSecondary)),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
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
            child: const Text('Clear'),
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
            child: const Text('Save'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  int? _getDaysUntilExpiry(String? expiryDate) =>
      calculateDaysUntilExpiry(expiryDate);

  bool _isControlledDrug(dynamic item) {
    final name = (item is CartItem
            ? item.product.name
            : (item is Product ? item.name : ''))
        .toLowerCase();
    final cat = (item is CartItem
            ? item.product.categoryName
            : (item is Product ? item.categoryName : ''))
        .toLowerCase();
    return cat.contains('narcotic') ||
        cat.contains('controlled') ||
        cat.contains('sedative') ||
        cat.contains('psychotropic') ||
        name.contains('alprazolam') ||
        name.contains('diazepam') ||
        name.contains('morphine') ||
        name.contains('tramadol') ||
        name.contains('lorazepam') ||
        name.contains('clonazepam') ||
        name.contains('xanax') ||
        name.contains('lexotanil') ||
        name.contains('codeine');
  }

  Future<Map<String, dynamic>?> _showNarcoticPrescriptionDialog(
      List<CartItem> controlledItems) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final docNameCtrl = TextEditingController();
    final docLicCtrl = TextEditingController();
    final clinicCtrl = TextEditingController();
    final patientNameCtrl = TextEditingController(
      text: !_isCurrentCustomerWalkIn ? (_selectedCustomer?.name ?? '') : '',
    );
    final patientCnicCtrl = TextEditingController();
    final patientPhoneCtrl = TextEditingController(
      text: !_isCurrentCustomerWalkIn ? (_selectedCustomer?.phone ?? '') : '',
    );
    final prescDateCtrl = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );

    return await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.security_rounded,
                  color: Color(0xFFDC2626), size: 24),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Prescription Required (Controlled Drug)',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFDC2626)),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Under DRAP & Pharmacy Narcotic Control Rules, recording prescribing physician & patient identification is mandatory for dispensing the following controlled items:',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFF991B1B)),
                      ),
                      const SizedBox(height: 6),
                      ...controlledItems.map((c) => Text(
                          '• ${c.quantity.toInt()}x ${c.displayName}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13))),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: docNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Prescribing Doctor Name *',
                          hintText: 'e.g. Dr. Aamir Khan',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: docLicCtrl,
                        decoration: const InputDecoration(
                          labelText: 'PMDC / Medical Reg #',
                          hintText: 'e.g. PMDC-48291',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: clinicCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Clinic / Hospital Name',
                    hintText: 'e.g. Shifa Hospital / City Clinic',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: patientNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Patient Full Name *',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: patientCnicCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Patient CNIC / National ID',
                          hintText: 'e.g. 37405-1234567-1',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: patientPhoneCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Patient Contact Phone',
                          hintText: 'e.g. +92 300 1234567',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: prescDateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Prescription Date',
                          hintText: 'YYYY-MM-DD',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel Sale'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.verified_user_rounded, size: 16),
            label: const Text('Authorize & Dispense'),
            onPressed: () {
              if (docNameCtrl.text.trim().isEmpty ||
                  patientNameCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Doctor Name and Patient Name are required!'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              Navigator.pop(ctx, {
                'doctor_name': docNameCtrl.text.trim(),
                'doctor_license_no': docLicCtrl.text.trim(),
                'clinic_hospital': clinicCtrl.text.trim(),
                'patient_name': patientNameCtrl.text.trim(),
                'patient_cnic': patientCnicCtrl.text.trim(),
                'patient_phone': patientPhoneCtrl.text.trim(),
                'prescription_date': prescDateCtrl.text.trim(),
              });
            },
          ),
        ],
      ),
    ).whenComplete(() {
      docNameCtrl.dispose();
      docLicCtrl.dispose();
      clinicCtrl.dispose();
      patientNameCtrl.dispose();
      patientCnicCtrl.dispose();
      patientPhoneCtrl.dispose();
      prescDateCtrl.dispose();
    });
  }

  Future<void> _showNarcoticRegisterDialog() async {
    final db = await DatabaseService.initialize();
    final records = await db.getNarcoticPrescriptions(limit: 200);
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        String filter = '';
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final displayed = records.where((r) {
              if (filter.isEmpty) return true;
              final q = filter.toLowerCase();
              return (r['patient_name'] ?? '')
                      .toString()
                      .toLowerCase()
                      .contains(q) ||
                  (r['doctor_name'] ?? '')
                      .toString()
                      .toLowerCase()
                      .contains(q) ||
                  (r['product_name'] ?? '')
                      .toString()
                      .toLowerCase()
                      .contains(q) ||
                  (r['invoice_no'] ?? '').toString().toLowerCase().contains(q);
            }).toList();

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.menu_book_rounded,
                        color: Color(0xFFDC2626), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Narcotic & Controlled Drug Register',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Text(
                            'Official Drug Inspection & Dispensation Audit Trail (${displayed.length} records)',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.print_rounded, size: 16),
                    label: const Text('Export / Print Report'),
                    onPressed: displayed.isEmpty
                        ? null
                        : () {
                            String esc(Object? v) => (v ?? '')
                                .toString()
                                .replaceAll('&', '&amp;')
                                .replaceAll('<', '&lt;')
                                .replaceAll('>', '&gt;')
                                .replaceAll('"', '&quot;')
                                .replaceAll("'", '&#39;');
                            final html = StringBuffer();
                            html.writeln(
                                '<h2>Narcotic &amp; Controlled Substances Dispensation Register</h2>');
                            html.writeln(
                                '<p>Pharmacy: ${esc(widget.settings.businessName)} &bull; Drug License: ${esc(widget.settings.drugLicenseNo)}</p>');
                            html.writeln(
                                '<table border="1" cellspacing="0" cellpadding="6" width="100%">');
                            html.writeln(
                                '<tr><th>Date</th><th>Invoice #</th><th>Medicine / Qty</th><th>Patient &amp; CNIC</th><th>Prescribing Doctor</th><th>Hospital / Clinic</th></tr>');
                            for (final r in displayed) {
                              final rawDisp =
                                  (r['dispensed_at'] ?? '').toString();
                              final dispDate = rawDisp.length >= 10
                                  ? rawDisp.substring(0, 10)
                                  : rawDisp;
                              html.writeln('<tr>'
                                  '<td>${esc(dispDate)}</td>'
                                  '<td>${esc(r['invoice_no'])}</td>'
                                  '<td><strong>${esc(r['product_name'])}</strong> (${esc(r['quantity'])})</td>'
                                  '<td>${esc(r['patient_name'])} &bull; ${esc(r['patient_cnic'])}</td>'
                                  '<td>${esc(r['doctor_name'])} (${esc(r['doctor_license_no'])})</td>'
                                  '<td>${esc(r['clinic_hospital'])}</td>'
                                  '</tr>');
                            }
                            html.writeln('</table>');
                            showDialog(
                              context: context,
                              builder: (_) => UniversalPrintPreviewDialog(
                                title: 'Narcotic Register Audit Report',
                                htmlContent: html.toString(),
                                defaultPaperSize: 'a4',
                                settings: widget.settings,
                              ),
                            );
                          },
                  ),
                ],
              ),
              content: SizedBox(
                width: 900,
                height: 500,
                child: Column(
                  children: [
                    TextField(
                      decoration: InputDecoration(
                        labelText:
                            'Search by Patient, Doctor, Medicine or Invoice #',
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        isDense: true,
                      ),
                      onChanged: (val) => setDlgState(() => filter = val),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: displayed.isEmpty
                          ? const Center(
                              child: Text(
                                  'No controlled drug dispensations recorded yet.',
                                  style: TextStyle(color: Colors.grey)))
                          : SingleChildScrollView(
                              scrollDirection: Axis.vertical,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  columns: const [
                                    DataColumn(label: Text('Date & Time')),
                                    DataColumn(label: Text('Invoice #')),
                                    DataColumn(label: Text('Drug / Qty')),
                                    DataColumn(
                                        label: Text('Patient Name & CNIC')),
                                    DataColumn(
                                        label: Text('Doctor Name & Reg #')),
                                    DataColumn(
                                        label: Text('Clinic / Hospital')),
                                  ],
                                  rows: displayed.map((r) {
                                    return DataRow(
                                      cells: [
                                        DataCell(Text((r['dispensed_at'] ?? '')
                                                    .toString()
                                                    .length >=
                                                16
                                            ? (r['dispensed_at'] ?? '')
                                                .toString()
                                                .substring(0, 16)
                                            : (r['dispensed_at'] ?? '')
                                                .toString())),
                                        DataCell(Text(r['invoice_no'] ?? '',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold))),
                                        DataCell(Text(
                                            '${r['product_name']} (${r['quantity']})',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFFDC2626)))),
                                        DataCell(Text(
                                            '${r['patient_name']}\n${r['patient_cnic'] ?? ''}',
                                            style:
                                                const TextStyle(fontSize: 12))),
                                        DataCell(Text(
                                            '${r['doctor_name']}\n${r['doctor_license_no'] ?? ''}',
                                            style:
                                                const TextStyle(fontSize: 12))),
                                        DataCell(Text(
                                            r['clinic_hospital'] ?? '',
                                            style:
                                                const TextStyle(fontSize: 12))),
                                      ],
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<ProductVariation?> _showVariationSelectorDialog(
    Product product,
    List<ProductVariation> variations,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;
    return showDialog<ProductVariation>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            ProductThumbnail(
              imagePath: product.resolvedImagePath,
              imageColor: product.imageColor,
              size: 44,
              borderRadius: 8,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Select Variation â€¢ SKU: ${product.sku}',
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
        content: SizedBox(
          width: 440,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: variations.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final v = variations[idx];
                final outOfStock = v.stockQuantity <= 0;
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (outOfStock) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text(
                              '${product.name} (${v.name}) is OUT OF STOCK!'),
                          backgroundColor: const Color(0xFFEF4444),
                          duration: const Duration(seconds: 1),
                        ),
                      );
                      return;
                    }
                    Navigator.pop(ctx, v);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: outOfStock
                          ? (isDark
                              ? const Color(0xFF450A0A).withValues(alpha: 0.35)
                              : const Color(0xFFFEF2F2))
                          : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: outOfStock
                            ? const Color(0xFFFCA5A5)
                            : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'SKU: ${v.subSku} â€¢ Stock: ${v.stockQuantity % 1 == 0 ? v.stockQuantity.toInt() : v.stockQuantity.toStringAsFixed(1)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: outOfStock
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF16A34A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF4F46E5).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$currency ${v.sellingPrice.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              color: Color(0xFF4F46E5),
                            ),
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
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<ProductSerialBatch?> _showFefoBatchSelectorDialog(
    Product product,
    List<ProductSerialBatch> batches,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol.isNotEmpty
        ? widget.settings.currencySymbol
        : 'Rs';
    return showDialog<ProductSerialBatch>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.medication_rounded,
                  color: Color(0xFF10B981), size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select Batch (FEFO Pick)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    '${product.name} â€¢ First-Expiry-First-Out',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: batches.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final b = batches[idx];
                final isFirst = idx == 0;
                final expDays = _getDaysUntilExpiry(b.expiryDate);
                final isExpired = expDays != null && expDays < 0;
                final isNearExpiry =
                    expDays != null && expDays <= 60 && !isExpired;

                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (isExpired) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Warning: Batch ${b.batchNumber} is EXPIRED (${b.expiryDate})!'),
                          backgroundColor: const Color(0xFFEF4444),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                    Navigator.pop(ctx, b);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isFirst
                          ? (isDark
                              ? const Color(0xFF064E3B).withValues(alpha: 0.3)
                              : const Color(0xFFECFDF5))
                          : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isFirst
                            ? const Color(0xFF10B981)
                            : isExpired
                                ? const Color(0xFFEF4444)
                                : (isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                        width: isFirst ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    b.batchNumber.isNotEmpty
                                        ? b.batchNumber
                                        : 'Batch #${b.id}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isFirst)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'FEFO RECOMMENDED',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 9),
                                      ),
                                    ),
                                  if (isExpired)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF4444),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'EXPIRED',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 9),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(Icons.event_outlined,
                                      size: 13,
                                      color: isExpired
                                          ? const Color(0xFFEF4444)
                                          : isNearExpiry
                                              ? const Color(0xFFF59E0B)
                                              : const Color(0xFF64748B)),
                                  const SizedBox(width: 4),
                                  Text(
                                    b.expiryDate.isNotEmpty
                                        ? 'Expiry: ${b.expiryDate}'
                                        : 'No Expiry Set',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isExpired
                                          ? const Color(0xFFEF4444)
                                          : isNearExpiry
                                              ? const Color(0xFFF59E0B)
                                              : const Color(0xFF64748B),
                                    ),
                                  ),
                                  if (expDays != null && !isExpired) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      '($expDays days left)',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: isNearExpiry
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (b.sellingPrice > 0)
                          Text(
                            '$currency${b.sellingPrice.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Auto-Pick Earliest (FEFO)'),
          ),
        ],
      ),
    );
  }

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

    final effectiveStock = chosen?.stockQuantity ?? product.stockQuantity;
    final labelName =
        chosen != null ? '${product.name} (${chosen.name})' : product.name;
    final alreadyInCart = _cartBaseQtyFor(product, chosen);
    if (!widget.settings.allowOverselling &&
        (effectiveStock <= 0 || alreadyInCart + 1.0 > effectiveStock)) {
      ScaffoldMessenger.of(context).showSnackBar(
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

    final expDays = _getDaysUntilExpiry(product.expiryDate);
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
              'Expiry Date: ${product.expiryDate} ($expDays days expired).\n\n'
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            expDays < 0
                ? 'WARNING: ${product.name} is EXPIRED (${product.expiryDate})!'
                : 'NOTICE: ${product.name} nearing expiry ($expDays days left â€¢ ${product.expiryDate}).',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor:
              expDays < 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    String? selectedBatchNumber = product.batchNumber;
    String? selectedExpiryDate = product.expiryDate;

    if (product.id != null &&
        (widget.settings.isPharmacy || widget.settings.isBatchExpiryEnabled)) {
      final db = await _dbFuture;
      final activeBatches = await db.getActiveBatchesForProduct(product.id!);
      if (!mounted) return;
      if (activeBatches.isNotEmpty) {
        if (activeBatches.length > 1) {
          final chosenBatch =
              await _showFefoBatchSelectorDialog(product, activeBatches);
          if (!mounted) return;
          if (chosenBatch != null) {
            selectedBatchNumber = chosenBatch.batchNumber;
            selectedExpiryDate = chosenBatch.expiryDate;
          } else {
            selectedBatchNumber = activeBatches.first.batchNumber;
            selectedExpiryDate = activeBatches.first.expiryDate;
          }
        } else {
          selectedBatchNumber = activeBatches.first.batchNumber;
          selectedExpiryDate = activeBatches.first.expiryDate;
        }
      }
    }

    if (!mounted) return;
    ref.read(cartProvider.notifier).addProduct(
          product,
          variation: chosen,
          batchNumber: selectedBatchNumber,
          expiryDate: selectedExpiryDate,
        );
    _applyProductTaxIfConfigured(product);
    _checkAndApplyNearExpiryDiscount(product, selectedExpiryDate);
    PosSoundService.playAddProduct(enabled: widget.settings.enablePosSounds);
    _evaluatePromotionalPricing(product);
    _refreshRestaurantServiceChargeIfDineIn();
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.discount_rounded,
                    color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'âš¡ Auto-applied ${discPercent.toInt()}% Near-Expiry Clearance Discount for ${product.name} ($expDays days left â€¢ $targetExp)!',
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Dine-In mode: 5% Service Charge (${widget.settings.currencySymbol}${serviceCharge.toStringAsFixed(2)}) applied to order.'),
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.stacked_line_chart_rounded,
                      color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ðŸŽ‰ Bulk Volume Discount: ${volDiscount.toInt()}% OFF applied for ${item.quantity.toInt()}x ${product.name}!',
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.card_giftcard_rounded,
                      color: Colors.white, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ðŸŽ ${promo.bogoRuleName}: $freeUnits free item(s) discounted on ${product.name}!',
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
      ScaffoldMessenger.of(context).showSnackBar(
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
                            'Active Window: ${promo.happyHourStartHour}:00 to ${promo.happyHourEndHour}:00 â€¢ Discount: ${promo.happyHourDiscountPercent.toInt()}% OFF',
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
                                  ? 'ðŸ”¥ CURRENTLY ACTIVE (Auto-applied to cart)'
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
                                      'â€¢ ${t.minQty}${t.maxQty != null ? ' - ${t.maxQty}' : '+'} units in cart line',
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
                  ScaffoldMessenger.of(context).showSnackBar(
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
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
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
            0.0, (sum, item) => sum + (item.quantity * item.unitMultiplier));
  }

  void _tryIncrementCartItem(int index) {
    if (index < 0 || index >= _cart.length) return;
    final item = _cart[index];
    if (!widget.settings.allowOverselling && !item.isReturnItem) {
      final step = (item.quantity < 1 && item.quantity >= 0.25) ? 0.25 : 1.0;
      final addBase = step * item.unitMultiplier;
      final maxStock = _maxStockForCartItem(item);
      final existingBase = _cartBaseQtyForId(item.product.id, item.variationId);
      if (existingBase + addBase > maxStock + 0.0001) {
        ScaffoldMessenger.of(context).showSnackBar(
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
  }

  void _applyProductTaxIfConfigured(Product product) {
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
    if (qty != qty.roundToDouble()) {
      final units = await _getCachedConversionUnits(product);
      if (units.isNotEmpty && !units.first.allowDecimal) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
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
    final effectiveStock =
        preselectedVariation?.stockQuantity ?? product.stockQuantity;
    final alreadyInCart = _cartBaseQtyFor(product, preselectedVariation);
    if (!widget.settings.allowOverselling &&
        (effectiveStock <= 0 || alreadyInCart + qty > effectiveStock)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            effectiveStock <= 0
                ? '${product.name} is OUT OF STOCK!'
                : 'Insufficient stock for ${product.name} (Available: ${effectiveStock.toStringAsFixed(effectiveStock % 1 == 0 ? 0 : 2)}).',
          ),
          backgroundColor: const Color(0xFFEF4444),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final expDays = _getDaysUntilExpiry(product.expiryDate);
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
              'Expiry Date: ${product.expiryDate} ($expDays days expired).\n\n'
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            expDays < 0
                ? 'WARNING: ${product.name} is EXPIRED (${product.expiryDate})!'
                : 'NOTICE: ${product.name} nearing expiry ($expDays days left â€¢ ${product.expiryDate}).',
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
          variation: preselectedVariation,
          mergeByUnitPrice: true,
          batchNumber: product.batchNumber,
          expiryDate: product.expiryDate,
        );
    _applyProductTaxIfConfigured(product);
    _checkAndApplyNearExpiryDiscount(product, product.expiryDate);
    PosSoundService.playAddProduct(enabled: widget.settings.enablePosSounds);
    _evaluatePromotionalPricing(product);
    _refreshRestaurantServiceChargeIfDineIn();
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              scale.isPriceEmbedded
                  ? 'Scale Price parsed: ${scaleItem.name} â€” ${computedQty.toStringAsFixed(3)} ${scaleItem.unit}'
                  : 'Weight-Scale parsed: ${scaleItem.name} â€” ${computedQty.toStringAsFixed(3)} kg',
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
      _applyProductFilter(immediate: true);
    }
  }

  // Quick Price & Stock Lookup (Ctrl+L) without adding to active cart
  void _openPriceCheckDialog() {
    final queryCtrl = TextEditingController();
    List<Product> matches = _products.take(8).toList();
    final currency = widget.settings.currencySymbol;
    final canViewCost =
        AuthService.currentUser?.hasPermission('report.view_cost_price') ??
            true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0284C7).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.price_check_rounded,
                              color: Color(0xFF0284C7), size: 22),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Quick Price & Stock Check (Ctrl+L)',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800)),
                              Text(
                                  'Scan barcode or type product name / SKU to verify price & stock',
                                  style: TextStyle(
                                      fontSize: 11, color: Color(0xFF64748B))),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: queryCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Scan barcode or search item...',
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onChanged: (raw) async {
                        final q = raw.trim();
                        if (q.isEmpty) {
                          setDlg(() => matches = _products.take(8).toList());
                          return;
                        }
                        final db = await _dbFuture;
                        final res = await db.getProductsPaged(
                          search: q,
                          page: 1,
                          pageSize: 12,
                          includeTotalCount: false,
                        );
                        if (ctx.mounted) {
                          setDlg(() => matches = res.items);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: matches.isEmpty
                          ? const Center(
                              child: Text('No matching item found.',
                                  style: TextStyle(color: Color(0xFF64748B))),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: matches.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final p = matches[idx];
                                return ListTile(
                                  dense: true,
                                  title: Text(p.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13)),
                                  subtitle: Text(
                                    [
                                      'SKU: ${p.sku}',
                                      'Stock: ${p.stockQuantity.toStringAsFixed(1)} ${p.unit}',
                                      if (p.batchNumber?.isNotEmpty == true)
                                        'Batch: ${p.batchNumber}',
                                      if (p.expiryDate?.isNotEmpty == true)
                                        'Exp: ${p.expiryDate}',
                                      if (canViewCost)
                                        'Cost: $currency ${p.purchasePrice.toStringAsFixed(2)}',
                                    ].join(' â€¢ '),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '$currency ${p.sellingPrice.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        tooltip: 'Add to Cart',
                                        icon: const Icon(
                                            Icons.add_shopping_cart_rounded,
                                            size: 18,
                                            color: Color(0xFF4F46E5)),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _addToCart(p);
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).then((_) => queryCtrl.dispose());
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
            title: const Row(
              children: [
                Icon(Icons.restaurant_menu_rounded, color: Color(0xFFEA580C)),
                SizedBox(width: 10),
                Text('Order Type, Dining Table & Waiter',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                          value: 'Dine-In',
                          icon: Icon(Icons.table_restaurant_rounded, size: 16),
                          label: Text('Dine-In')),
                      ButtonSegment(
                          value: 'Takeaway',
                          icon: Icon(Icons.takeout_dining_rounded, size: 16),
                          label: Text('Takeaway')),
                      ButtonSegment(
                          value: 'Delivery',
                          icon: Icon(Icons.delivery_dining_rounded, size: 16),
                          label: Text('Delivery')),
                    ],
                    selected: {tempMode},
                    onSelectionChanged: (s) => setDlg(() => tempMode = s.first),
                  ),
                  if (tempMode == 'Dine-In') ...[
                    const SizedBox(height: 14),
                    const Text('Select Table',
                        style: TextStyle(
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
    waiterCtrl.dispose();
  }

  void _openKotDialog() {
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
          ScaffoldMessenger.of(context).showSnackBar(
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
  }) async {
    if (_isSubmittingCheckout) return;
    _isSubmittingCheckout = true;
    try {
      final requiredPerm =
          saleStatus == 'quotation' ? 'quotation.manage' : 'sale.create';
      final currentUser = AuthService.currentUser;
      if (currentUser != null && !currentUser.hasPermission(requiredPerm)) {
        ScaffoldMessenger.of(context).showSnackBar(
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
        ScaffoldMessenger.of(context).showSnackBar(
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
              ScaffoldMessenger.of(context).showSnackBar(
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
      final invoiceNo =
          _resumedInvoiceNo ?? await db.generateNextInvoiceNumber();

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
            'Loyalty Rewards: ${redeemedPoints > 0 ? "Redeemed ${redeemedPoints.toInt()} pts (-${widget.settings.currencySymbol}${loyaltyDiscount.toStringAsFixed(2)}). " : ""}Earned +${earnedPoints.toInt()} pts';
        note = note.isEmpty ? loyaltySummary : '$note • $loyaltySummary';
      }
      if (isNegativeExchange && exchangeRefundAmt > 0) {
        final exchangeSummary =
            'Exchange Net Refund: ${widget.settings.currencySymbol}${exchangeRefundAmt.toStringAsFixed(2)} (${resolvedRefundMethod.toUpperCase()})';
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

      final taxableBase =
          (_subtotal - _calculatedDiscount).clamp(0.0, double.infinity);
      final resolvedTaxRate = cartSnapshot.selectedTaxGroup != null
          ? cartSnapshot.selectedTaxGroup!.computeEffectiveRate(_taxRates)
          : (cartSnapshot.selectedTaxRate?.amount ??
              (_orderTax > 0 && taxableBase > 0
                  ? double.parse(
                      ((_orderTax / taxableBase) * 100.0).toStringAsFixed(2))
                  : 0.0));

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
        taxGroupId: cartSnapshot.selectedTaxGroup?.id,
        taxBreakdownJson: cartSnapshot.taxBreakdown.isNotEmpty
            ? jsonEncode(cartSnapshot.taxBreakdown)
            : '',
      );

      final Sale completedSale;
      if (_resumedSaleId != null) {
        completedSale = await db.updateSale(
          saleId: _resumedSaleId!,
          sale: sale,
          items: List.from(_cart),
          splitTenders: isNegativeExchange ? null : splitTenders,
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
            ScaffoldMessenger.of(context).showSnackBar(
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
            pointsRedeemed: redeemedPoints.round(),
            pointsEarned: earnedPoints.round(),
            enforceStock: !widget.settings.allowOverselling,
            netExchangeRefund: exchangeRefundAmt,
            exchangeRefundMethod: resolvedRefundMethod,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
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
          _appliedPromoRuleName = '';
          _manualOrderDiscountOverride = false;
        });
        _loadInitialData();
        _refocusBarcodeIfEnabled();

        if (saleStatus == 'draft') {
          ScaffoldMessenger.of(context).showSnackBar(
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
          final prevBalance = _selectedCustomer?.balance ?? 0.0;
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
          showDialog(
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
          );
        }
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
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
              '${expiredItems.map((e) => 'â€¢ ${e.displayName} (Exp: ${e.expiryDate})').join('\n')}\n\n'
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

    _processCheckout(
      paymentMethod: 'cash',
      paidAmount: _grandTotal,
      tendered: _grandTotal,
      changeReturn: 0.0,
      paymentStatus: 'paid',
    );
  }

  void _quickCardCheckout() {
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Cart is empty! Add products first',
                settings: widget.settings)),
            backgroundColor: Colors.orange),
      );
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
              Text(
                PosLocalization.tr('Card Payment (Debit / Credit Card)',
                    settings: widget.settings),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFF59E0B)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off_rounded,
                            color: Color(0xFFB45309), size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            PosLocalization.tr(
                              'System is running offline. Swipe card on external bank EDC terminal and enter authorization code below.',
                              settings: widget.settings,
                            ),
                            style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF78350F),
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  '${PosLocalization.tr('TOTAL PAYABLE', settings: widget.settings)}: ${widget.settings.currencySymbol} ${_grandTotal.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Color(0xFF0F172A)),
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
                DropdownButtonFormField<String>(
                  initialValue: selectedCardType,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'Visa / Mastercard',
                        child: Text('Visa / Mastercard')),
                    DropdownMenuItem(
                        value: 'PayPak / 1Link', child: Text('PayPak / 1Link')),
                    DropdownMenuItem(
                        value: 'UnionPay', child: Text('UnionPay')),
                    DropdownMenuItem(
                        value: 'Other Bank EDC',
                        child: Text('Other Bank EDC Terminal')),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setModalState(() => selectedCardType = val);
                    }
                  },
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
                  ScaffoldMessenger.of(context).showSnackBar(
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
      ScaffoldMessenger.of(context).showSnackBar(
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
            '${_selectedCustomer!.name} has a credit limit of $currency${creditLimit.toStringAsFixed(2)}.\n'
            'Current balance: $currency${currentBalance.toStringAsFixed(2)}\n'
            'Projected balance after this sale: $currency${projectedBalance.toStringAsFixed(2)}\n\n'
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
      ScaffoldMessenger.of(context).showSnackBar(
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
                  'Returned items exceed new purchases by ${widget.settings.currencySymbol}${refundAmt.toStringAsFixed(2)}. Select how to settle this refund:',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: selectedRefundMethod,
                  decoration: const InputDecoration(
                    labelText: 'Refund Settlement Method',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'cash',
                      child: Text('Cash Refund (Deduct from Cash Drawer)'),
                    ),
                    if (!isWalkIn)
                      const DropdownMenuItem(
                        value: 'credit_note',
                        child: Text('Credit Note (Reduce Customer Balance)'),
                      ),
                    const DropdownMenuItem(
                      value: 'bank_transfer',
                      child: Text('Bank / Digital Refund'),
                    ),
                  ],
                  onChanged: (val) =>
                      setDlgState(() => selectedRefundMethod = val ?? 'cash'),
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
                  'Confirm Refund (${widget.settings.currencySymbol}${refundAmt.toStringAsFixed(2)})'),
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
      ScaffoldMessenger.of(context).showSnackBar(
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
        multiCurrencyEnabled: widget.settings.multiCurrencyEnabled,
        availableRates: CurrencyRateService.parseRatesJson(
          widget.settings.exchangeRatesJson,
          widget.settings.currencyCode,
        ),
        settings: widget.settings,
        customWalkInName: _customWalkInNameCtrl.text.trim(),
      ),
    );

    if (result != null) {
      if (result['customWalkInName'] != null) {
        _customWalkInNameCtrl.text =
            (result['customWalkInName'] as String).trim();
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Token Bill Loaded into Cash Counter: ${match.note} (${match.getItems().length} items, Total: ${widget.settings.currencySymbol} ${match.total.toStringAsFixed(2)})',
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
      ScaffoldMessenger.of(context).showSnackBar(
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
      note: '$tokenNum â€¢ $counterTag',
      total: _grandTotal,
      createdAt: now,
      itemsJson: jsonEncode(itemsMap),
      discountType: cartSnapshot.discountType,
      discountValue: cartSnapshot.discountValue,
      orderTax: cartSnapshot.orderTax,
      shippingCharge: cartSnapshot.shippingCharge,
      isWholesale: cartSnapshot.isWholesaleMode,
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
        ScaffoldMessenger.of(context).showSnackBar(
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Sent to Cash Counter ($tokenNum) â€” Customer can pay at Main Counter!',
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
      ScaffoldMessenger.of(context).showSnackBar(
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
              );
          final foundCust = parked.customerId != null
              ? _customers.where((c) => c.id == parked.customerId)
              : _customers.where((c) => c.name == parked.customerName);
          if (foundCust.isNotEmpty) {
            await _selectCustomer(foundCust.first);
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

  void _loadResumedSale(Sale sale) {
    final loadedItems = <CartItem>[];
    if (sale.items != null && sale.items!.isNotEmpty) {
      for (final item in sale.items!) {
        final prod = _products.cast<Product?>().firstWhere(
              (p) => p!.id == item.productId,
              orElse: () => null,
            );
        loadedItems.add(CartItem.fromSaleItem(item, prod));
      }
    }

    final loadedTaxGroup = sale.taxGroupId != null
        ? _taxGroups
            .where((g) => g.id == sale.taxGroupId)
            .cast<TaxGroup?>()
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

    ref.read(cartProvider.notifier).loadFromSaved(
          items: loadedItems,
          discountValue: sale.discount,
          orderTax: sale.taxAmount,
          shippingCharge: sale.shipping,
          activeCustomerGroup: matchedGroup,
          selectedTaxGroup: loadedTaxGroup,
          taxBreakdown: sale.taxBreakdownMap,
        );

    setState(() {
      _resumedSaleId = sale.id;
      _resumedInvoiceNo = sale.invoiceNo;

      if (matchedCustomer != null) {
        _selectedCustomer = matchedCustomer;
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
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
      ScaffoldMessenger.of(context).showSnackBar(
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
      setState(() {
        _resumedSaleId = null;
        _resumedInvoiceNo = null;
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
              setState(() {
                _resumedSaleId = null;
                _resumedInvoiceNo = null;
              });
            },
            child: const Text('Yes, Clear Cart'),
          ),
        ],
      ),
    );
  }

  Future<void> _selectCustomer(Contact cust, {bool showBanner = false}) async {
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
        );
    if (cust.creditLimit > 0 && cust.balance >= cust.creditLimit && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Warning: ${cust.name} has reached credit limit (${widget.settings.currencySymbol}${cust.balance.toStringAsFixed(0)} / ${widget.settings.currencySymbol}${cust.creditLimit.toStringAsFixed(0)})',
          ),
          duration: const Duration(seconds: 3),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
    } else if (showBanner && group != null && mounted) {
      final signLabel = group.amount >= 0
          ? '+${group.amount.toStringAsFixed(1)}%'
          : '${group.amount.toStringAsFixed(1)}%';
      ScaffoldMessenger.of(context).showSnackBar(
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

  void _openRecentTransactionsModal() async {
    final saleToResume = await showDialog<Sale>(
      context: context,
      builder: (_) => RecentTransactionsDialog(settings: widget.settings),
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
  }

  void _showOrUpdateProductDropdown() {
    if (!mounted) return;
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
        final queryLower = _searchController.text.trim().toLowerCase();
        final matches = _products.where((p) {
          if (queryLower.isEmpty) return false;
          return p.name.toLowerCase().contains(queryLower) ||
              p.sku.toLowerCase().contains(queryLower) ||
              p.barcode.toLowerCase().contains(queryLower);
        }).toList();
        final displayList = matches.isNotEmpty ? matches : _products;

        return Positioned(
          width: width,
          child: CompositedTransformFollower(
            link: _productDropdownLink,
            showWhenUnlinked: false,
            offset: const Offset(0, 48),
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
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            PosLocalization.tr('No matching products found',
                                settings: widget.settings),
                            style:
                                TextStyle(fontSize: 13, color: textSecondary),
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
                            final stockColor = p.stockQuantity <= 0
                                ? const Color(0xFFEF4444)
                                : (p.stockQuantity <= p.alertQuantity
                                    ? const Color(0xFFD97706)
                                    : const Color(0xFF10B981));
                            return InkWell(
                              onTap: () {
                                _addToCart(p);
                                _searchController.clear();
                                _closeProductDropdown();
                                _applyProductFilter(immediate: true);
                                _searchFocusNode.requestFocus();
                              },
                              child: Padding(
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
                                            'SKU: ${p.sku}${p.barcode.isNotEmpty ? ' â€¢ ${p.barcode}' : ''}',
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
                                        color:
                                            stockColor.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Stock: ${p.stockQuantity % 1 == 0 ? p.stockQuantity.toInt() : p.stockQuantity.toStringAsFixed(1)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: stockColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      CurrencyFormatter.exact(p.sellingPrice,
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
        );
      },
    );

    Overlay.of(context).insert(_productDropdownOverlay!);
  }

  void _openCustomerSearchModal() {
    if (_customerDropdownOverlay != null) {
      _closeCustomerDropdown();
      return;
    }

    final boxContext = _customerBoxKey.currentContext;
    final box = boxContext?.findRenderObject() as RenderBox?;
    if (box == null) {
      showDialog(
        context: context,
        builder: (_) => CustomerSearchDialog(
          customers: _customers,
          selectedCustomer: _selectedCustomer,
          currencySymbol: widget.settings.currencySymbol,
          onCustomerSelected: (c) => _selectCustomer(c, showBanner: true),
        ),
      );
      return;
    }

    final rawWidth = box.size.width;
    final width = rawWidth < 320.0 ? 320.0 : rawWidth;
    String searchQuery = '';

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
            child: TapRegion(
              groupId: _customerDropdownTapGroup,
              onTapOutside: (_) => _closeCustomerDropdown(),
              child: StatefulBuilder(
                builder: (ctx, setDropState) {
                  final q = searchQuery.trim().toLowerCase();
                  final filtered = _customers.where((c) {
                    if (q.isEmpty) return true;
                    return c.name.toLowerCase().contains(q) ||
                        c.phone.toLowerCase().contains(q);
                  }).toList();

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
                              autofocus: true,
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
                              onChanged: (v) =>
                                  setDropState(() => searchQuery = v),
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
                                          fontSize: 12.5, color: textSecondary),
                                    ),
                                  )
                                : ListView.separated(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                    shrinkWrap: true,
                                    itemCount: filtered.length,
                                    separatorBuilder: (_, __) => Divider(
                                        height: 1,
                                        color:
                                            borderCol.withValues(alpha: 0.35)),
                                    itemBuilder: (_, i) {
                                      final c = filtered[i];
                                      final isSel =
                                          _selectedCustomer?.id == c.id;
                                      return InkWell(
                                        onTap: () {
                                          _selectCustomer(c, showBanner: true);
                                          _closeCustomerDropdown();
                                        },
                                        child: Container(
                                          color: isSel
                                              ? const Color(0xFF4F46E5)
                                                  .withValues(alpha: 0.08)
                                              : null,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 9),
                                          child: Row(
                                            children: [
                                              Icon(
                                                isSel
                                                    ? Icons.check_circle_rounded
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
                                                      CrossAxisAlignment.start,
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
                                                    fontWeight: FontWeight.bold,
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
        );
      },
    );

    Overlay.of(context).insert(_customerDropdownOverlay!);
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
              const Text(
                'Optionally enter customer name, phone, or address to print on receipt/bill without registering a khata account.',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Customer Name (Optional)',
                  hintText: 'e.g. Haji Aslam, Ahmed Solar, etc.',
                  prefixIcon: Icon(Icons.person),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => applyFields(ctx),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number (Optional)',
                  hintText: 'e.g. 0300-1234567',
                  prefixIcon: Icon(Icons.phone_outlined),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => applyFields(ctx),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: addressCtrl,
                decoration: const InputDecoration(
                  labelText: 'Address (Optional)',
                  hintText: 'e.g. Gulberg III, Lahore',
                  prefixIcon: Icon(Icons.location_on_outlined),
                  border: OutlineInputBorder(),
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
              child: const Text('Clear', style: TextStyle(color: Colors.red)),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            onPressed: () => applyFields(ctx),
            child: const Text('Apply'),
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
        return _openCustomerSearchModal;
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
      ScaffoldMessenger.of(context).showSnackBar(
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

    // Ctrl+F -> focus Product Search
    if (event.logicalKey == LogicalKeyboardKey.keyF &&
        HardwareKeyboard.instance.isControlPressed) {
      _closeCustomerDropdown();
      _searchFocusNode.requestFocus();
      return true;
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
      onIncrementLastItem: () => _tryIncrementCartItem(_cart.length - 1),
      onDecrementLastItem: () =>
          ref.read(cartProvider.notifier).decrementQuantity(_cart.length - 1),
      onRemoveLastItem: () =>
          ref.read(cartProvider.notifier).removeAt(_cart.length - 1),
      onEscape: () {
        _closeCustomerDropdown();
        _closeProductDropdown();
        _searchFocusNode.requestFocus();
      },
      onShowShortcuts: _showShortcutsDialog,
      isCartNotEmpty: _cart.isNotEmpty,
      isEditingText: _isEditingText,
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
                                    'Customer Facing Display â€¢ ${_selectedCustomer?.name ?? 'Walk-in Customer'}',
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey)),
                              ],
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Open in Browser / External Dual-Screen',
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
                                        '$currency ${item.subtotal.toStringAsFixed(2)}',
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
                        const Text('Subtotal',
                            style: TextStyle(fontSize: 13, color: Colors.grey)),
                        Text(
                            '$currency ${liveCart.subtotal.toStringAsFixed(2)}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                    if (liveCart.calculatedDiscount > 0) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Discount',
                              style: TextStyle(
                                  fontSize: 13, color: Color(0xFF059669))),
                          Text(
                              '-$currency ${liveCart.calculatedDiscount.toStringAsFixed(2)}',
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
                              '$currency ${liveCart.grandTotal.toStringAsFixed(2)}',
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
    final codeCtrl = TextEditingController();
    final currency = widget.settings.currencySymbol;
    Product? found;
    ProductVariation? foundVar;
    String status = 'Scan barcode or enter SKU to check live price & stock.';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> lookup(String query) async {
            final clean = query.trim();
            if (clean.isEmpty) return;
            final db = await _dbFuture;
            final match = await db.getProductWithMatchedVariationByCode(clean);
            if (!ctx.mounted) return;
            if (match != null) {
              setModalState(() {
                found = match.$1;
                foundVar = match.$2;
                status = '';
              });
            } else {
              final paged = await db.getProductsPaged(
                  search: clean, pageSize: 1, includeTotalCount: false);
              if (!ctx.mounted) return;
              setModalState(() {
                found = paged.items.isNotEmpty ? paged.items.first : null;
                foundVar = null;
                status = found == null ? 'No product found for "$clean".' : '';
              });
            }
          }

          final effectivePrice =
              foundVar?.sellingPrice ?? found?.sellingPrice ?? 0.0;
          final effectiveStock =
              foundVar?.stockQuantity ?? found?.stockQuantity ?? 0.0;

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Row(
              children: [
                Icon(Icons.qr_code_2_rounded, color: Color(0xFF0D9488)),
                SizedBox(width: 8),
                Text('Fast Price & Stock Checker',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: codeCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Barcode / SKU / Name',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: () => lookup(codeCtrl.text),
                      ),
                    ),
                    onSubmitted: lookup,
                  ),
                  const SizedBox(height: 16),
                  if (found != null) ...[
                    Builder(
                      builder: (_) {
                        final prod = found!;
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0D9488).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: const Color(0xFF0D9488)
                                    .withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                foundVar != null
                                    ? '${prod.name} (${foundVar!.name})'
                                    : prod.name,
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                  'SKU: ${foundVar?.subSku ?? prod.sku} â€¢ Unit: ${prod.unit}',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.grey)),
                              if ((prod.rackLocation ?? '').isNotEmpty)
                                Text('Aisle / Rack: ${prod.rackLocation}',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF4F46E5))),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '$currency ${effectivePrice.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF059669)),
                                  ),
                                  Text(
                                    'Stock: ${effectiveStock % 1 == 0 ? effectiveStock.toInt() : effectiveStock.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: effectiveStock > 0
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ] else
                    Text(status,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close')),
              if (found != null)
                ElevatedButton.icon(
                  icon: const Icon(Icons.add_shopping_cart, size: 16),
                  label: const Text('Add to Cart'),
                  onPressed: () {
                    final item = found!;
                    final itemVar = foundVar;
                    Navigator.pop(ctx);
                    _addToCart(item, preselectedVariation: itemVar);
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  void _showShortcutsDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    bool isCustomizing = false;
    final draftBindings = Map<String, String>.from(_shortcutBindings);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 8,
          backgroundColor: cardBg,
          child: Container(
            width: 560,
            constraints: const BoxConstraints(maxHeight: 620),
            padding: const EdgeInsets.all(24),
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
                                  ? const Color(0xFF312E81)
                                  : const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.keyboard_rounded,
                                color: isDark
                                    ? const Color(0xFFA5B4FC)
                                    : const Color(0xFF4F46E5),
                                size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        PosLocalization.tr(
                                            'POS Terminal Shortcuts',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 17,
                                            color: textPrimary),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _posShortcutBadge('F1 / ?', isDark: isDark),
                                  ],
                                ),
                                Text(
                                  isCustomizing
                                      ? 'Reassign F-keys for cashier operations and save'
                                      : 'Quick keyboard hotkeys for rapid cashier operation',
                                  style: TextStyle(
                                      fontSize: 12, color: textSecondary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton.icon(
                          onPressed: () =>
                              setDlgState(() => isCustomizing = !isCustomizing),
                          icon: Icon(
                              isCustomizing
                                  ? Icons.visibility_outlined
                                  : Icons.tune_rounded,
                              size: 16),
                          label: Text(
                              isCustomizing ? 'Preview' : 'Customize F-Keys',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                        IconButton(
                          icon:
                              Icon(Icons.close, size: 20, color: textSecondary),
                          onPressed: () => Navigator.pop(ctx),
                          splashRadius: 18,
                        ),
                      ],
                    ),
                  ],
                ),
                Divider(height: 20, color: borderColor),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        ...KeyboardShortcutsService.actions.map((spec) {
                          final currentKey =
                              draftBindings[spec.id] ?? spec.defaultKeyLabel;
                          if (!isCustomizing || spec.isGlobalOrForm) {
                            return _shortcutRow(currentKey, spec.label, isDark);
                          }
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 96,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: KeyboardShortcutsService
                                            .customizableFKeys
                                            .contains(currentKey)
                                        ? currentKey
                                        : spec.defaultKeyLabel,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                      border: OutlineInputBorder(),
                                      contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                    ),
                                    items: KeyboardShortcutsService
                                        .customizableFKeys
                                        .map((k) => DropdownMenuItem(
                                            value: k,
                                            child: Text(k,
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12))))
                                        .toList(),
                                    onChanged: (newKey) {
                                      if (newKey != null) {
                                        setDlgState(() =>
                                            draftBindings[spec.id] = newKey);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    spec.label,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                        color: textPrimary),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        _shortcutRow(
                            'F11', 'Custom Product / Ad-hoc Item', isDark),
                        _shortcutRow(
                            'F12', 'Toggle Wholesale Pricing Mode', isDark),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (isCustomizing)
                      TextButton(
                        onPressed: () {
                          setDlgState(() {
                            for (final a in KeyboardShortcutsService.actions) {
                              draftBindings[a.id] = a.defaultKeyLabel;
                            }
                          });
                        },
                        child: const Text('Reset Defaults'),
                      )
                    else
                      const SizedBox.shrink(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isCustomizing) ...[
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 11),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.save_rounded, size: 16),
                            label: const Text('Save Bindings',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            onPressed: () async {
                              final encoded =
                                  KeyboardShortcutsService.encodeBindings(
                                      draftBindings);
                              final db = await _dbFuture;
                              final updated = widget.settings
                                  .copyWith(keyboardShortcutsJson: encoded);
                              await db.updateBusinessSettings(updated);
                              if (mounted) {
                                ref
                                    .read(settingsProvider.notifier)
                                    .setSettings(updated);
                                setState(() {
                                  _shortcutsJson = encoded;
                                  _shortcutBindings =
                                      KeyboardShortcutsService.resolveBindings(
                                          encoded);
                                });
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                          ),
                          const SizedBox(width: 10),
                        ],
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 22, vertical: 11),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Close',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _shortcutRow(String key, String description, [bool isDark = false]) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 46,
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF312E81) : const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF4338CA)
                      : const Color(0xFFC7D2FE)),
            ),
            alignment: Alignment.center,
            child: Text(key,
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: isDark
                        ? const Color(0xFFA5B4FC)
                        : const Color(0xFF4F46E5),
                    fontSize: 12)),
          ),
          const SizedBox(width: 14),
          Expanded(
              child: Text(description,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF334155)))),
        ],
      ),
    );
  }

  Widget _topIconBtn(
      {required IconData icon,
      required VoidCallback onTap,
      Color? color,
      String? tooltip,
      bool isDark = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: tooltip ?? '',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Icon(icon,
                size: 16,
                color: color ??
                    (isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF475569))),
          ),
        ),
      ),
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
    final screenWidth = MediaQuery.of(context).size.width;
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

    return CallbackShortcuts(
      bindings: _buildDynamicShortcuts(),
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: screenBg,
          body: Column(
            children: [
              // ================= TOP POS BAR =================
              Container(
                height: _isFullscreen ? 42 : 52,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: cardBg,
                  border: Border(bottom: BorderSide(color: borderColor)),
                ),
                child: Row(
                  children: [
                    if (!_isFullscreen) ...[
                      // Location / Active Branch Switcher
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                              '${PosLocalization.tr('Location', settings: widget.settings)}: ',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: textPrimary)),
                          if (_locations.length > 1)
                            DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value: _locations
                                        .any((l) => l.id == _selectedLocationId)
                                    ? _selectedLocationId
                                    : _locations.first.id,
                                isDense: true,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: textSecondary,
                                ),
                                dropdownColor: cardBg,
                                items: _locations
                                    .where((l) => l.id != null)
                                    .map((loc) => DropdownMenuItem<int>(
                                          value: loc.id!,
                                          child: Text(loc.name,
                                              overflow: TextOverflow.ellipsis),
                                        ))
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedLocationId = val);
                                  }
                                },
                              ),
                            )
                          else
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: Text(
                                _locations.isNotEmpty
                                    ? _locations.first.name
                                    : widget.settings.businessName,
                                style: TextStyle(
                                    fontSize: 12.5, color: textSecondary),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 14),

                      // Date & Time Pill
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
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
                    if (widget.settings.isRestaurantEnabled) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          side: const BorderSide(color: Color(0xFFEA580C)),
                          foregroundColor: const Color(0xFFEA580C),
                        ),
                        icon:
                            const Icon(Icons.restaurant_menu_rounded, size: 14),
                        label: Text('$_diningMode: $_selectedTable',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: _openDiningTablePickerDialog,
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                        icon: const Icon(Icons.print_rounded, size: 14),
                        label: const Text('KOT',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: _openKotDialog,
                      ),
                    ],

                    if (widget.settings.isPharmacy) ...[
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                        ),
                        icon: const Icon(Icons.medical_services_rounded,
                            size: 14),
                        label: const Text('Narcotic Register',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: _showNarcoticRegisterDialog,
                      ),
                    ],

                    if (widget.settings.isMobileElectronicsEnabled) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          side: const BorderSide(color: Color(0xFF4F46E5)),
                          foregroundColor: const Color(0xFF4F46E5),
                        ),
                        icon:
                            const Icon(Icons.qr_code_scanner_rounded, size: 14),
                        label: const Text('IMEI',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: _openImeiModal,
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
                                if (widget.onBackToDashboard != null) {
                                  widget.onBackToDashboard!();
                                } else {
                                  Navigator.of(context).maybePop();
                                }
                              },
                              color: const Color(0xFF4F46E5),
                              tooltip: 'Back to Dashboard',
                              isDark: isDark,
                            ),

                            // [ â†¶ ] Undo / Clear
                            _topIconBtn(
                              icon: Icons.undo,
                              onTap: _clearCart,
                              tooltip: 'Reset Order',
                              isDark: isDark,
                            ),

                            // [ || ] Pause / Suspend bills drawer with badge
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 3),
                              child: Tooltip(
                                message: 'Suspended Bills ($_parkedCount held)',
                                child: InkWell(
                                  onTap: _openParkedSales,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 32,
                                    padding: EdgeInsets.symmetric(
                                        horizontal: _parkedCount > 0 ? 8 : 6),
                                    decoration: BoxDecoration(
                                      color: _parkedCount > 0
                                          ? (isDark
                                              ? const Color(0xFF451A03)
                                              : const Color(0xFFFEF3C7))
                                          : (isDark
                                              ? const Color(0xFF1E293B)
                                              : Colors.white),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: _parkedCount > 0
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
                                          color: _parkedCount > 0
                                              ? const Color(0xFFD97706)
                                              : (isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF475569)),
                                        ),
                                        if (_parkedCount > 0) ...[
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
                                              '$_parkedCount',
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
                                  builder: (_) => RegisterDetailsDialog(
                                      settings: widget.settings),
                                );
                              },
                              color: const Color(0xFF10B981),
                              tooltip: 'Cash Register Details',
                              isDark: isDark,
                            ),

                            // [ âŒ§ ] Close
                            _topIconBtn(
                              icon: Icons.highlight_off,
                              onTap: _clearCart,
                              color: const Color(0xFFEF4444),
                              tooltip: 'Cancel Order',
                              isDark: isDark,
                            ),

                            // [ ] Price Check [Ctrl+L]
                            _topIconBtn(
                              icon: Icons.price_check_rounded,
                              onTap: _openPriceCheckDialog,
                              color: const Color(0xFF0284C7),
                              tooltip:
                                  '${PosLocalization.tr('Quick Price & Stock Check', settings: widget.settings)} [Ctrl+L]',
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
                                  settings: widget.settings,
                                  locationId: _selectedLocationId,
                                  onReturnSuccess: _loadInitialData,
                                ),
                              ),
                              color: const Color(0xFFEF4444),
                              tooltip: 'Sales Return / Refund',
                              isDark: isDark,
                            ),

                            // [ ] Fullscreen
                            _topIconBtn(
                              icon: _isFullscreen
                                  ? Icons.fullscreen_exit
                                  : Icons.fullscreen,
                              onTap: () => setState(
                                  () => _isFullscreen = !_isFullscreen),
                              tooltip: _isFullscreen
                                  ? 'Exit Compact Fullscreen'
                                  : 'Fullscreen Toggle',
                              color: _isFullscreen
                                  ? const Color(0xFF4F46E5)
                                  : null,
                              isDark: isDark,
                            ),

                            // [ ï¸ ] Screen
                            _topIconBtn(
                              icon: Icons.desktop_windows_outlined,
                              onTap: _openCustomerFacingDisplay,
                              color: const Color(0xFF0D9488),
                              tooltip: 'Customer Facing Display',
                              isDark: isDark,
                            ),
                            _topIconBtn(
                              icon: Icons.point_of_sale_rounded,
                              onTap: _openCashDrawer,
                              color: const Color(0xFF10B981),
                              tooltip:
                                  '${PosLocalization.tr('Open Cash Drawer', settings: widget.settings)} [Ctrl+D]',
                              isDark: isDark,
                            ),
                            const SizedBox(width: 6),

                            // [ âŠž / ] Toggle Grid / List Layout
                            if (_showProductPanel) ...[
                              _topIconBtn(
                                icon: _isGridView
                                    ? Icons.view_list_rounded
                                    : Icons.grid_view_rounded,
                                onTap: _toggleProductLayout,
                                tooltip: _isGridView
                                    ? 'Switch to List View [F5]'
                                    : 'Switch to Grid View [F5]',
                                color: const Color(0xFF4F46E5),
                                isDark: isDark,
                              ),
                              const SizedBox(width: 4),
                            ],

                            // Show / Hide Product Catalog Panel (Barcode Superstore Mode)
                            _topIconBtn(
                              icon: _showProductPanel
                                  ? Icons.view_sidebar_rounded
                                  : Icons.view_sidebar_outlined,
                              onTap: _toggleProductPanelVisibility,
                              tooltip: _showProductPanel
                                  ? 'Hide Product Panel (Full-Width Cart + Barcode)'
                                  : 'Show Product Grid / List Panel',
                              color: _showProductPanel
                                  ? const Color(0xFF0D9488)
                                  : const Color(0xFF4F46E5),
                              isDark: isDark,
                            ),
                            if (widget.settings.isLanSecondaryTerminal ||
                                LocalApiService.instance.isRunning) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: widget.settings.isLanSecondaryTerminal
                                    ? (_lanWsConnected
                                        ? 'LAN Live Sync Connected (${widget.settings.serverHost}:${widget.settings.serverPort})'
                                        : 'LAN Offline / Reconnecting to ${widget.settings.serverHost}')
                                    : 'LAN Multi-Counter Hub Active (${LocalApiService.instance.connectedClientCount} counters live)',
                                child: Container(
                                  height: 30,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  decoration: BoxDecoration(
                                    color:
                                        (widget.settings.isLanSecondaryTerminal
                                                ? _lanWsConnected
                                                : true)
                                            ? const Color(0xFF10B981)
                                                .withValues(alpha: 0.14)
                                            : const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: (widget.settings
                                                  .isLanSecondaryTerminal
                                              ? _lanWsConnected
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
                                        color: (widget.settings
                                                    .isLanSecondaryTerminal
                                                ? _lanWsConnected
                                                : true)
                                            ? const Color(0xFF10B981)
                                            : const Color(0xFFD97706),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        widget.settings.isLanSecondaryTerminal
                                            ? (_lanWsConnected
                                                ? 'LAN LIVE'
                                                : 'LAN SYNC')
                                            : 'HUB',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: (widget.settings
                                                      .isLanSecondaryTerminal
                                                  ? _lanWsConnected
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
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => AddExpenseDialog(
                                    settings: widget.settings,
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
                                          settings: widget.settings),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(width: 6),
                                  _posShortcutBadge('F9', isDark: isDark),
                                ],
                              ),
                              onPressed: _openRecentTransactionsModal,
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
                              icon: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 15,
                                  color: Color(0xFF10B981)),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                      PosLocalization.tr('Till',
                                          settings: widget.settings),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(width: 6),
                                  _posShortcutBadge('F10', isDark: isDark),
                                ],
                              ),
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (_) => RegisterDetailsDialog(
                                      settings: widget.settings),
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
                              icon:
                                  const Icon(Icons.keyboard_outlined, size: 14),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                      PosLocalization.tr('Shortcuts',
                                          settings: widget.settings),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(width: 6),
                                  _posShortcutBadge('F1',
                                      onSolid: true, isDark: isDark),
                                ],
                              ),
                              onPressed: _showShortcutsDialog,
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: cardBg,
                    border: Border(bottom: BorderSide(color: borderColor)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          selected: _mobileTabIndex == 1,
                          onSelected: (_) =>
                              setState(() => _mobileTabIndex = 1),
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              'Catalog (${_products.length})',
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
                          selected: _mobileTabIndex == 0,
                          onSelected: (_) =>
                              setState(() => _mobileTabIndex = 0),
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              'Cart (${cartState.items.length}) â€¢ $currency${_grandTotal.toStringAsFixed(0)}',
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

              // ================= MAIN TERMINAL SPLIT LAYOUT =================
              Expanded(
                child: Row(
                  children: [
                    // ================= LEFT: ORDER CART & CHECKOUT =================
                    if (!isTabletCompact || _mobileTabIndex == 0)
                      Expanded(
                        flex: isTabletCompact ? 1 : (_showProductPanel ? 7 : 1),
                        child: Container(
                          color: cardBg,
                          child: Column(
                            children: [
                              // Row 1: Dedicated Full-Width Customer Selector & Live Search (F3)
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(color: borderColor)),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_commissionAgents.isNotEmpty ||
                                        _appliedPromoRuleName.isNotEmpty)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 8),
                                        child: Row(
                                          children: [
                                            if (_commissionAgents
                                                .isNotEmpty) ...[
                                              const Icon(Icons.badge_outlined,
                                                  size: 15,
                                                  color: Color(0xFF4F46E5)),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child:
                                                    DropdownButtonHideUnderline(
                                                  child: DropdownButton<
                                                      CommissionAgent?>(
                                                    isDense: true,
                                                    isExpanded: true,
                                                    value:
                                                        _selectedCommissionAgent,
                                                    hint: const Text(
                                                        'Assign Commission Agent (optional)',
                                                        style: TextStyle(
                                                            fontSize: 11.5)),
                                                    items: [
                                                      const DropdownMenuItem<
                                                          CommissionAgent?>(
                                                        value: null,
                                                        child: Text(
                                                            'No Commission Agent',
                                                            style: TextStyle(
                                                                fontSize:
                                                                    11.5)),
                                                      ),
                                                      ..._commissionAgents.map(
                                                        (a) => DropdownMenuItem<
                                                            CommissionAgent?>(
                                                          value: a,
                                                          child: Text(
                                                            'Agent: ${a.name} (${a.commissionPercent.toStringAsFixed(1)}%)',
                                                            style: const TextStyle(
                                                                fontSize: 11.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600),
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                    onChanged: (val) =>
                                                        setState(() =>
                                                            _selectedCommissionAgent =
                                                                val),
                                                  ),
                                                ),
                                              ),
                                            ],
                                            if (_appliedPromoRuleName
                                                .isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF10B981)
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                      color: const Color(
                                                          0xFF10B981)),
                                                ),
                                                child: Text(
                                                  'Promo Applied: $_appliedPromoRuleName',
                                                  style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFF10B981)),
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
                                                  groupId:
                                                      _customerDropdownTapGroup,
                                                  child:
                                                      CompositedTransformTarget(
                                                    link: _customerDropdownLink,
                                                    child: Container(
                                                      key: _customerBoxKey,
                                                      height: 40,
                                                      decoration: BoxDecoration(
                                                        color: inputBg,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                        border: Border.all(
                                                            color: inputBorder),
                                                      ),
                                                      child: Row(
                                                        children: [
                                                          Expanded(
                                                            child: InkWell(
                                                              onTap:
                                                                  _openCustomerSearchModal,
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          6),
                                                              child: Padding(
                                                                padding:
                                                                    const EdgeInsets
                                                                        .only(
                                                                        left: 8,
                                                                        right:
                                                                            2),
                                                                child: Row(
                                                                  children: [
                                                                    const Icon(
                                                                        Icons
                                                                            .person_outline_rounded,
                                                                        size:
                                                                            17,
                                                                        color: Color(
                                                                            0xFF4F46E5)),
                                                                    const SizedBox(
                                                                        width:
                                                                            5),
                                                                    Expanded(
                                                                      child:
                                                                          Text(
                                                                        (_selectedCustomer == null || _selectedCustomer!.name.toLowerCase().contains('walk-in') || _selectedCustomer!.name.toLowerCase().contains('walk in')) &&
                                                                                _customWalkInNameCtrl.text.trim().isNotEmpty
                                                                            ? 'Walk-in: ${_customWalkInNameCtrl.text.trim()}'
                                                                            : PosLocalization.tr(
                                                                                _selectedCustomer?.name ?? 'General Walk-in Shopper',
                                                                                settings: widget.settings,
                                                                              ),
                                                                        style: TextStyle(
                                                                            fontSize:
                                                                                13,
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
                                                                      const SizedBox(
                                                                          width:
                                                                              6),
                                                                      Builder(
                                                                        builder:
                                                                            (_) {
                                                                          final grp = ref
                                                                              .watch(cartProvider)
                                                                              .activeCustomerGroup!;
                                                                          final pctTag = grp.amount == 0
                                                                              ? ''
                                                                              : (grp.amount < 0 ? ' ${grp.amount.toStringAsFixed(0)}%' : ' +${grp.amount.toStringAsFixed(0)}%');
                                                                          return Container(
                                                                            padding:
                                                                                const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                                            decoration:
                                                                                BoxDecoration(
                                                                              color: const Color(0xFF4F46E5),
                                                                              borderRadius: BorderRadius.circular(4),
                                                                            ),
                                                                            child:
                                                                                Text(
                                                                              '${grp.name}$pctTag',
                                                                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                                                                            ),
                                                                          );
                                                                        },
                                                                      ),
                                                                    ],
                                                                    const SizedBox(
                                                                        width:
                                                                            2),
                                                                    Icon(
                                                                        Icons
                                                                            .arrow_drop_down,
                                                                        size:
                                                                            16,
                                                                        color:
                                                                            textSecondary),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          if (_selectedCustomer !=
                                                                  null &&
                                                              !_selectedCustomer!
                                                                  .name
                                                                  .toLowerCase()
                                                                  .contains(
                                                                      'walk-in'))
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .only(
                                                                      right: 6),
                                                              child: Tooltip(
                                                                message:
                                                                    'Reset to Walk-in Customer',
                                                                child: InkWell(
                                                                  onTap:
                                                                      _resetToWalkInCustomer,
                                                                  borderRadius:
                                                                      BorderRadius
                                                                          .circular(
                                                                              12),
                                                                  child:
                                                                      Container(
                                                                    padding:
                                                                        const EdgeInsets
                                                                            .all(
                                                                            2),
                                                                    decoration:
                                                                        BoxDecoration(
                                                                      color: isDark
                                                                          ? const Color(
                                                                              0xFF450A0A)
                                                                          : const Color(
                                                                              0xFFFEE2E2),
                                                                      shape: BoxShape
                                                                          .circle,
                                                                    ),
                                                                    child: const Icon(
                                                                        Icons
                                                                            .close,
                                                                        size:
                                                                            13,
                                                                        color: Color(
                                                                            0xFFDC2626)),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          if (_selectedCustomer ==
                                                                  null ||
                                                              _selectedCustomer!
                                                                  .name
                                                                  .toLowerCase()
                                                                  .contains(
                                                                      'walk-in') ||
                                                              _selectedCustomer!
                                                                  .name
                                                                  .toLowerCase()
                                                                  .contains(
                                                                      'walk in'))
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .only(
                                                                      right: 6),
                                                              child: Tooltip(
                                                                message: _customWalkInNameCtrl
                                                                        .text
                                                                        .trim()
                                                                        .isEmpty
                                                                    ? 'Add Customer Name to Bill'
                                                                    : 'Change Customer Name on Bill (${_customWalkInNameCtrl.text.trim()})',
                                                                child: InkWell(
                                                                  onTap:
                                                                      _showPromptWalkInNameDialog,
                                                                  borderRadius:
                                                                      BorderRadius
                                                                          .circular(
                                                                              6),
                                                                  child:
                                                                      Container(
                                                                    padding: const EdgeInsets
                                                                        .symmetric(
                                                                        horizontal:
                                                                            6,
                                                                        vertical:
                                                                            4),
                                                                    decoration:
                                                                        BoxDecoration(
                                                                      color: _customWalkInNameCtrl
                                                                              .text
                                                                              .trim()
                                                                              .isNotEmpty
                                                                          ? const Color(0xFF10B981).withValues(
                                                                              alpha:
                                                                                  0.15)
                                                                          : (isDark
                                                                              ? const Color(0xFF334155)
                                                                              : const Color(0xFFE2E8F0)),
                                                                      borderRadius:
                                                                          BorderRadius.circular(
                                                                              6),
                                                                      border:
                                                                          Border
                                                                              .all(
                                                                        color: _customWalkInNameCtrl.text.trim().isNotEmpty
                                                                            ? const Color(0xFF10B981)
                                                                            : borderColor,
                                                                      ),
                                                                    ),
                                                                    child: Icon(
                                                                      _customWalkInNameCtrl
                                                                              .text
                                                                              .trim()
                                                                              .isNotEmpty
                                                                          ? Icons
                                                                              .badge
                                                                          : Icons
                                                                              .badge_outlined,
                                                                      size: 15,
                                                                      color: _customWalkInNameCtrl
                                                                              .text
                                                                              .trim()
                                                                              .isNotEmpty
                                                                          ? const Color(
                                                                              0xFF10B981)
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
                                                    '${PosLocalization.tr('Add New Customer', settings: widget.settings)} [F6]',
                                                child: InkWell(
                                                  onTap:
                                                      _openQuickCustomerModal,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  child: Container(
                                                    width: 38,
                                                    height: 38,
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFF4F46E5),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: const Icon(
                                                        Icons
                                                            .person_add_rounded,
                                                        color: Colors.white,
                                                        size: 18),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),

                                              // Customer Balance Due & Loyalty Badges
                                              if (_selectedCustomer != null &&
                                                  !_selectedCustomer!.name
                                                      .toLowerCase()
                                                      .contains('walk-in')) ...[
                                                if (_selectedCustomer!
                                                        .balance !=
                                                    0)
                                                  Container(
                                                    height: 38,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8),
                                                    decoration: BoxDecoration(
                                                      color: _selectedCustomer!
                                                                  .balance >
                                                              0
                                                          ? (isDark
                                                              ? const Color(
                                                                  0xFF451A03)
                                                              : const Color(
                                                                  0xFFFEF3C7))
                                                          : (isDark
                                                              ? const Color(
                                                                  0xFF052E16)
                                                              : const Color(
                                                                  0xFFDCFCE7)),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                        color: _selectedCustomer!
                                                                    .balance >
                                                                0
                                                            ? (isDark
                                                                ? const Color(
                                                                    0xFF78350F)
                                                                : const Color(
                                                                    0xFFFDE68A))
                                                            : (isDark
                                                                ? const Color(
                                                                    0xFF065F46)
                                                                : const Color(
                                                                    0xFFA7F3D0)),
                                                      ),
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: Text(
                                                      'Due: ${widget.settings.currencySymbol}${_selectedCustomer!.balance.toStringAsFixed(0)}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _selectedCustomer!
                                                                    .balance >
                                                                0
                                                            ? (isDark
                                                                ? const Color(
                                                                    0xFFFCD34D)
                                                                : const Color(
                                                                    0xFFD97706))
                                                            : (isDark
                                                                ? const Color(
                                                                    0xFF6EE7B7)
                                                                : const Color(
                                                                    0xFF16A34A)),
                                                      ),
                                                    ),
                                                  ),
                                                if (_selectedCustomer!
                                                        .loyaltyPoints >
                                                    0)
                                                  Container(
                                                    height: 38,
                                                    margin:
                                                        const EdgeInsets.only(
                                                            left: 6),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF451A03)
                                                          : const Color(
                                                              0xFFFFFBEB),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFF78350F)
                                                              : const Color(
                                                                  0xFFFDE68A)),
                                                    ),
                                                    alignment: Alignment.center,
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        const Icon(
                                                            Icons.stars_rounded,
                                                            color: Color(
                                                                0xFFD97706),
                                                            size: 14),
                                                        const SizedBox(
                                                            width: 4),
                                                        Text(
                                                          '${_selectedCustomer!.loyaltyPoints.toInt()} pts',
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFFFDE68A)
                                                                : const Color(
                                                                    0xFF92400E),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                              ] else ...[
                                                Tooltip(
                                                  message:
                                                      'Customer Outstanding Due & Ledger',
                                                  child: InkWell(
                                                    onTap: () {
                                                      if (_selectedCustomer !=
                                                          null) {
                                                        final due =
                                                            _selectedCustomer!
                                                                .balance;
                                                        ScaffoldMessenger.of(
                                                                context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                              'Customer: ${_selectedCustomer!.name} | Outstanding Due: ${widget.settings.currencySymbol} ${due.toStringAsFixed(2)}',
                                                            ),
                                                            backgroundColor: due >
                                                                    0
                                                                ? const Color(
                                                                    0xFFD97706)
                                                                : const Color(
                                                                    0xFF16A34A),
                                                          ),
                                                        );
                                                      }
                                                    },
                                                    child: Container(
                                                      width: 38,
                                                      height: 40,
                                                      decoration: BoxDecoration(
                                                        color: isDark
                                                            ? const Color(
                                                                0xFF312E81)
                                                            : const Color(
                                                                0xFFEEF2FF),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                        border: Border.all(
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFF4338CA)
                                                                : const Color(
                                                                    0xFFC7D2FE)),
                                                      ),
                                                      child: Icon(
                                                          Icons
                                                              .payments_outlined,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFFA5B4FC)
                                                              : const Color(
                                                                  0xFF4F46E5),
                                                          size: 18),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        if (!isTabletCompact) ...[
                                          const SizedBox(width: 10),
                                          Expanded(
                                            flex: 6,
                                            child: _buildBarcodeSearchRow(
                                              isDark: isDark,
                                              inputBg: inputBg,
                                              inputBorder: inputBorder,
                                              textPrimary: textPrimary,
                                              textSecondary: textSecondary,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                              // Universal POS Bar: Wholesale/Retail Mode Toggle + Open Item Quick Button
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF1F5F9),
                                  border: Border(
                                    top: BorderSide(
                                        color: borderColor, width: 0.8),
                                    bottom: BorderSide(
                                        color: borderColor, width: 0.8),
                                  ),
                                ),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // Retail / Wholesale Pill Toggle
                                      InkWell(
                                        onTap: _toggleWholesaleMode,
                                        borderRadius: BorderRadius.circular(20),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: _isWholesaleMode
                                                ? const Color(0xFF0891B2)
                                                : (isDark
                                                    ? const Color(0xFF334155)
                                                    : Colors.white),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            border: Border.all(
                                              color: _isWholesaleMode
                                                  ? const Color(0xFF0891B2)
                                                  : (isDark
                                                      ? const Color(0xFF475569)
                                                      : const Color(
                                                          0xFFCBD5E1)),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                _isWholesaleMode
                                                    ? Icons.inventory_2_rounded
                                                    : Icons.storefront_rounded,
                                                size: 14,
                                                color: _isWholesaleMode
                                                    ? Colors.white
                                                    : (isDark
                                                        ? const Color(
                                                            0xFFA5B4FC)
                                                        : const Color(
                                                            0xFF4F46E5)),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                _isWholesaleMode
                                                    ? PosLocalization.tr(
                                                        'Wholesale Tier (Active)',
                                                        settings:
                                                            widget.settings)
                                                    : PosLocalization.tr(
                                                        'Retail Mode',
                                                        settings:
                                                            widget.settings),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: _isWholesaleMode
                                                      ? Colors.white
                                                      : textPrimary,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              _posShortcutBadge('F12',
                                                  onSolid: _isWholesaleMode,
                                                  isDark: isDark),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),

                                      // "+ Custom / Open Item" Pill
                                      InkWell(
                                        onTap: _openCustomProductDialog,
                                        borderRadius: BorderRadius.circular(20),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF312E81)
                                                : const Color(0xFFEEF2FF),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            border: Border.all(
                                                color: isDark
                                                    ? const Color(0xFF4338CA)
                                                    : const Color(0xFFC7D2FE)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                  Icons
                                                      .add_circle_outline_rounded,
                                                  size: 14,
                                                  color: Color(0xFF4F46E5)),
                                              const SizedBox(width: 5),
                                              Text(
                                                PosLocalization.tr(
                                                    'Custom Item',
                                                    settings: widget.settings),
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
                                        message: 'Undo Cart Change (Ctrl+Z)',
                                        child: InkWell(
                                          onTap: cartState.canUndo
                                              ? () => ref
                                                  .read(cartProvider.notifier)
                                                  .undo()
                                              : null,
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF1E293B)
                                                  : Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(18),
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
                                                      : textSecondary
                                                          .withValues(
                                                              alpha: 0.45),
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  PosLocalization.tr('Undo',
                                                      settings:
                                                          widget.settings),
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: cartState.canUndo
                                                        ? textPrimary
                                                        : textSecondary
                                                            .withValues(
                                                                alpha: 0.45),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Tooltip(
                                        message: 'Redo Cart Change (Ctrl+Y)',
                                        child: InkWell(
                                          onTap: cartState.canRedo
                                              ? () => ref
                                                  .read(cartProvider.notifier)
                                                  .redo()
                                              : null,
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF1E293B)
                                                  : Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(18),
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
                                                      : textSecondary
                                                          .withValues(
                                                              alpha: 0.45),
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  PosLocalization.tr('Redo',
                                                      settings:
                                                          widget.settings),
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: cartState.canRedo
                                                        ? textPrimary
                                                        : textSecondary
                                                            .withValues(
                                                                alpha: 0.45),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),

                                      const SizedBox(width: 14),

                                      // Universal Tag / Flexible Units Hint
                                      Text(
                                        PosLocalization.tr(
                                            'Multi-Unit & Decimal Scale Enabled',
                                            settings: widget.settings),
                                        style: TextStyle(
                                            fontSize: 10, color: textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              // Cart Table Header
                              Container(
                                color: subtleBg,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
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
                                            PosLocalization.tr('PRODUCT',
                                                settings: widget.settings),
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isDark
                                                    ? const Color(0xFFA5B4FC)
                                                    : const Color(
                                                        0xFF4F46E5)))),
                                    Expanded(
                                        flex: 3,
                                        child: Text(
                                            PosLocalization.tr('QUANTITY',
                                                settings: widget.settings),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: textSecondary))),
                                    Expanded(
                                        flex: 3,
                                        child: Text(
                                            PosLocalization.tr('PRICE INC. TAX',
                                                settings: widget.settings),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: textSecondary))),
                                    Expanded(
                                        flex: 2,
                                        child: Text(
                                            PosLocalization.tr('SUBTOTAL',
                                                settings: widget.settings),
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: textSecondary))),
                                    const SizedBox(width: 36),
                                  ],
                                ),
                              ),

                              // Cart Rows List
                              Expanded(
                                child: _cart.isEmpty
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
                                                PosLocalization.tr(
                                                    'No products in cart',
                                                    settings: widget.settings),
                                                style: TextStyle(
                                                    color: textSecondary,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            const SizedBox(height: 4),
                                            Text(
                                                PosLocalization.tr(
                                                    'Scan barcode or select products on the right',
                                                    settings: widget.settings),
                                                style: TextStyle(
                                                    color: textSecondary,
                                                    fontSize: 12)),
                                          ],
                                        ),
                                      )
                                    : ListView.separated(
                                        itemCount: _cart.length,
                                        separatorBuilder: (_, __) => Divider(
                                            height: 1, color: borderColor),
                                        itemBuilder: (context, index) {
                                          final item = _cart[index];
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 14, vertical: 8),
                                            child: Row(
                                              children: [
                                                // Index #
                                                SizedBox(
                                                    width: 20,
                                                    child: Text('${index + 1}',
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color:
                                                                textSecondary))),

                                                // Thumbnail image
                                                ProductThumbnail(
                                                  imagePath: item.product
                                                      .resolvedImagePath,
                                                  imageColor:
                                                      item.product.imageColor,
                                                  size: 36,
                                                  borderRadius: 6,
                                                ),
                                                const SizedBox(width: 10),

                                                // Product Name (Dark) + SKU & Stock + Batch & Expiry
                                                Expanded(
                                                  flex: 5,
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Row(
                                                        children: [
                                                          if (item.isReturnItem)
                                                            Container(
                                                              margin:
                                                                  const EdgeInsets
                                                                      .only(
                                                                      right: 6),
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          5,
                                                                      vertical:
                                                                          1),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: const Color(
                                                                    0xFFDC2626),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            4),
                                                              ),
                                                              child: Text(
                                                                PosLocalization.tr(
                                                                    'RETURN',
                                                                    settings: widget
                                                                        .settings),
                                                                style:
                                                                    const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 9,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                ),
                                                              ),
                                                            ),
                                                          Expanded(
                                                            child: Text(
                                                              item.displayName,
                                                              style: TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  fontSize: 13,
                                                                  color: item
                                                                          .isReturnItem
                                                                      ? const Color(
                                                                          0xFFEF4444)
                                                                      : textPrimary),
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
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
                                                            '${item.product.sku} â€¢ ${item.product.stockQuantity.toInt()} left',
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color:
                                                                    textSecondary),
                                                          ),
                                                          if (item.batchNumber !=
                                                                  null &&
                                                              item.batchNumber!
                                                                  .isNotEmpty)
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          5,
                                                                      vertical:
                                                                          1),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: isDark
                                                                    ? const Color(
                                                                        0xFF312E81)
                                                                    : const Color(
                                                                        0xFFEEF2FF),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            3),
                                                                border: Border.all(
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFF4338CA)
                                                                        : const Color(
                                                                            0xFFC7D2FE)),
                                                              ),
                                                              child: Text(
                                                                'Batch: ${item.batchNumber}',
                                                                style: TextStyle(
                                                                    fontSize:
                                                                        10,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .bold,
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFFA5B4FC)
                                                                        : const Color(
                                                                            0xFF4F46E5)),
                                                              ),
                                                            ),
                                                          if (item.expiryDate !=
                                                                  null &&
                                                              item.expiryDate!
                                                                  .isNotEmpty)
                                                            Builder(
                                                              builder: (_) {
                                                                final expDays =
                                                                    _getDaysUntilExpiry(
                                                                        item.expiryDate);
                                                                final isExp =
                                                                    expDays !=
                                                                            null &&
                                                                        expDays <
                                                                            0;
                                                                final isNear =
                                                                    expDays !=
                                                                            null &&
                                                                        expDays >=
                                                                            0 &&
                                                                        expDays <=
                                                                            60;
                                                                final bg = isExp
                                                                    ? (isDark
                                                                        ? const Color(
                                                                            0xFF450A0A)
                                                                        : const Color(
                                                                            0xFFFEE2E2))
                                                                    : (isNear
                                                                        ? (isDark
                                                                            ? const Color(
                                                                                0xFF451A03)
                                                                            : const Color(
                                                                                0xFFFEF3C7))
                                                                        : (isDark
                                                                            ? const Color(0xFF1E293B)
                                                                            : const Color(0xFFF1F5F9)));
                                                                final border = isExp
                                                                    ? (isDark
                                                                        ? const Color(
                                                                            0xFF7F1D1D)
                                                                        : const Color(
                                                                            0xFFFECACA))
                                                                    : (isNear
                                                                        ? (isDark
                                                                            ? const Color(
                                                                                0xFF78350F)
                                                                            : const Color(
                                                                                0xFFFDE68A))
                                                                        : (isDark
                                                                            ? const Color(0xFF334155)
                                                                            : const Color(0xFFCBD5E1)));
                                                                final textCol = isExp
                                                                    ? (isDark
                                                                        ? const Color(
                                                                            0xFFF87171)
                                                                        : const Color(
                                                                            0xFFDC2626))
                                                                    : (isNear
                                                                        ? (isDark
                                                                            ? const Color(0xFFFCD34D)
                                                                            : const Color(0xFFD97706))
                                                                        : textSecondary);
                                                                final label = isExp
                                                                    ? 'EXPIRED: ${item.expiryDate}'
                                                                    : (isNear
                                                                        ? 'Nearing Expiry: ${item.expiryDate} (${expDays}d left)'
                                                                        : 'Exp: ${item.expiryDate}');
                                                                return Container(
                                                                  padding: const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          5,
                                                                      vertical:
                                                                          1),
                                                                  decoration:
                                                                      BoxDecoration(
                                                                    color: bg,
                                                                    borderRadius:
                                                                        BorderRadius
                                                                            .circular(3),
                                                                    border: Border.all(
                                                                        color:
                                                                            border),
                                                                  ),
                                                                  child: Row(
                                                                    mainAxisSize:
                                                                        MainAxisSize
                                                                            .min,
                                                                    children: [
                                                                      if (isExp ||
                                                                          isNear) ...[
                                                                        Icon(
                                                                          isExp
                                                                              ? Icons.cancel_outlined
                                                                              : Icons.warning_amber_rounded,
                                                                          size:
                                                                              11,
                                                                          color:
                                                                              textCol,
                                                                        ),
                                                                        const SizedBox(
                                                                            width:
                                                                                3),
                                                                      ],
                                                                      Text(
                                                                        label,
                                                                        style: TextStyle(
                                                                            fontSize:
                                                                                10,
                                                                            fontWeight:
                                                                                FontWeight.bold,
                                                                            color: textCol),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                );
                                                              },
                                                            ),
                                                          if (item.bonusQuantity >
                                                              0)
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          5,
                                                                      vertical:
                                                                          1),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: isDark
                                                                    ? const Color(
                                                                        0xFF052E16)
                                                                    : const Color(
                                                                        0xFFECFDF5),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            3),
                                                                border: Border.all(
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFF065F46)
                                                                        : const Color(
                                                                            0xFFA7F3D0)),
                                                              ),
                                                              child: Text(
                                                                '+Bonus: ${item.bonusQuantity.toInt()}',
                                                                style: TextStyle(
                                                                    fontSize:
                                                                        10,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .bold,
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFF6EE7B7)
                                                                        : const Color(
                                                                            0xFF059669)),
                                                              ),
                                                            ),
                                                          if (item.calculatedDiscount >
                                                              0)
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          5,
                                                                      vertical:
                                                                          1),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: isDark
                                                                    ? const Color(
                                                                        0xFF450A0A)
                                                                    : const Color(
                                                                        0xFFFEE2E2),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            3),
                                                                border: Border.all(
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFF7F1D1D)
                                                                        : const Color(
                                                                            0xFFFECACA)),
                                                              ),
                                                              child: Text(
                                                                item.packDiscount >
                                                                        0
                                                                    ? 'Disc: ${item.packDiscount.toStringAsFixed(0)}% (-$currency ${item.calculatedDiscount.toStringAsFixed(2)})'
                                                                    : 'Disc: -$currency ${item.calculatedDiscount.toStringAsFixed(2)}',
                                                                style: TextStyle(
                                                                    fontSize:
                                                                        10,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .bold,
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFFF87171)
                                                                        : const Color(
                                                                            0xFFDC2626)),
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ),

                                                // Quantity Stepper: [-] 1.00 [+] Pieces
                                                Expanded(
                                                  flex: 3,
                                                  child: Column(
                                                    children: [
                                                      FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        child: Row(
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: [
                                                            // [-] Red button
                                                            InkWell(
                                                              onTap: () => ref
                                                                  .read(cartProvider
                                                                      .notifier)
                                                                  .decrementQuantity(
                                                                      index),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          4),
                                                              child: Container(
                                                                padding: const EdgeInsets
                                                                    .symmetric(
                                                                    horizontal:
                                                                        6,
                                                                    vertical:
                                                                        3),
                                                                decoration:
                                                                    BoxDecoration(
                                                                  color: isDark
                                                                      ? const Color(
                                                                          0xFF450A0A)
                                                                      : const Color(
                                                                          0xFFFEE2E2),
                                                                  borderRadius:
                                                                      BorderRadius
                                                                          .circular(
                                                                              4),
                                                                ),
                                                                child: const Text(
                                                                    '-',
                                                                    style: TextStyle(
                                                                        color: Color(
                                                                            0xFFEF4444),
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .bold,
                                                                        fontSize:
                                                                            16)),
                                                              ),
                                                            ),
                                                            Padding(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          6),
                                                              child: InkWell(
                                                                onTap: () =>
                                                                    _openQuantityDialog(
                                                                        item,
                                                                        index),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            4),
                                                                child:
                                                                    Container(
                                                                  padding: const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          6,
                                                                      vertical:
                                                                          2),
                                                                  decoration:
                                                                      BoxDecoration(
                                                                    color: isDark
                                                                        ? const Color(
                                                                            0xFF334155)
                                                                        : const Color(
                                                                            0xFFF1F5F9),
                                                                    borderRadius:
                                                                        BorderRadius
                                                                            .circular(4),
                                                                    border: Border.all(
                                                                        color: isDark
                                                                            ? const Color(
                                                                                0xFF475569)
                                                                            : const Color(
                                                                                0xFFCBD5E1),
                                                                        width:
                                                                            0.8),
                                                                  ),
                                                                  child: Row(
                                                                    mainAxisSize:
                                                                        MainAxisSize
                                                                            .min,
                                                                    children: [
                                                                      Text(
                                                                        item.quantity == item.quantity.toInt()
                                                                            ? item.quantity
                                                                                .toInt()
                                                                                .toString()
                                                                            : item.quantity.toStringAsFixed(widget.settings.quantityPrecision > 0
                                                                                ? widget.settings.quantityPrecision
                                                                                : 2),
                                                                        style: TextStyle(
                                                                            fontWeight: FontWeight
                                                                                .bold,
                                                                            fontSize:
                                                                                13,
                                                                            color:
                                                                                textPrimary),
                                                                      ),
                                                                      const SizedBox(
                                                                          width:
                                                                              3),
                                                                      Icon(
                                                                          Icons
                                                                              .edit_note_rounded,
                                                                          size:
                                                                              13,
                                                                          color:
                                                                              textSecondary),
                                                                    ],
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                            // [+] Green button
                                                            InkWell(
                                                              onTap: () =>
                                                                  _tryIncrementCartItem(
                                                                      index),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          4),
                                                              child: Container(
                                                                padding: const EdgeInsets
                                                                    .symmetric(
                                                                    horizontal:
                                                                        6,
                                                                    vertical:
                                                                        3),
                                                                decoration:
                                                                    BoxDecoration(
                                                                  color: isDark
                                                                      ? const Color(
                                                                          0xFF052E16)
                                                                      : const Color(
                                                                          0xFFDCFCE7),
                                                                  borderRadius:
                                                                      BorderRadius
                                                                          .circular(
                                                                              4),
                                                                ),
                                                                child: const Text(
                                                                    '+',
                                                                    style: TextStyle(
                                                                        color: Color(
                                                                            0xFF16A34A),
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .bold,
                                                                        fontSize:
                                                                            16)),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      const SizedBox(height: 3),
                                                      _buildCartItemUnitDropdown(
                                                          item, index, isDark),
                                                    ],
                                                  ),
                                                ),

                                                // Price Inc. Tax input field (Click to edit price / item discount)
                                                Expanded(
                                                  flex: 3,
                                                  child: Center(
                                                    child: Tooltip(
                                                      message:
                                                          'Click to edit item price or discount',
                                                      child: InkWell(
                                                        onTap: () =>
                                                            _showItemDiscountDialog(
                                                                item, index),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                        child: Container(
                                                          width: 86,
                                                          height: 32,
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal:
                                                                      6),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: inputBg,
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        4),
                                                            border: Border.all(
                                                                color: item.calculatedDiscount >
                                                                        0
                                                                    ? const Color(
                                                                        0xFFEF4444)
                                                                    : inputBorder),
                                                          ),
                                                          alignment:
                                                              Alignment.center,
                                                          child: FittedBox(
                                                            fit: BoxFit
                                                                .scaleDown,
                                                            child: Column(
                                                              mainAxisSize:
                                                                  MainAxisSize
                                                                      .min,
                                                              children: [
                                                                Row(
                                                                  mainAxisAlignment:
                                                                      MainAxisAlignment
                                                                          .center,
                                                                  children: [
                                                                    Text(
                                                                      item.unitPrice
                                                                          .toStringAsFixed(
                                                                              2),
                                                                      style:
                                                                          TextStyle(
                                                                        fontWeight:
                                                                            FontWeight.bold,
                                                                        fontSize:
                                                                            12,
                                                                        color: item.calculatedDiscount >
                                                                                0
                                                                            ? const Color(0xFFEF4444)
                                                                            : textPrimary,
                                                                      ),
                                                                    ),
                                                                    const SizedBox(
                                                                        width:
                                                                            3),
                                                                    Icon(
                                                                        Icons
                                                                            .edit,
                                                                        size:
                                                                            10,
                                                                        color:
                                                                            textSecondary),
                                                                  ],
                                                                ),
                                                                if (item.calculatedDiscount >
                                                                    0)
                                                                  Text(
                                                                    item.discountType ==
                                                                                'percentage' &&
                                                                            item.discountValue >
                                                                                0
                                                                        ? '-${item.discountValue.toStringAsFixed(item.discountValue == item.discountValue.roundToDouble() ? 0 : 1)}%'
                                                                        : '-$currency${item.calculatedDiscount.toStringAsFixed(0)}',
                                                                    style: const TextStyle(
                                                                        fontSize:
                                                                            9,
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .bold,
                                                                        color: Color(
                                                                            0xFFEF4444)),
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
                                                    '$currency ${item.subtotal.toStringAsFixed(2)}',
                                                    textAlign: TextAlign.right,
                                                    style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: 13,
                                                        color: item.isReturnItem
                                                            ? const Color(
                                                                0xFFEF4444)
                                                            : textPrimary),
                                                  ),
                                                ),

                                                // Return / Exchange Item Toggle Button
                                                IconButton(
                                                  icon: Icon(
                                                    item.isReturnItem
                                                        ? Icons
                                                            .assignment_return
                                                        : Icons
                                                            .assignment_return_outlined,
                                                    size: 18,
                                                    color: item.isReturnItem
                                                        ? const Color(
                                                            0xFFDC2626)
                                                        : textSecondary,
                                                  ),
                                                  tooltip: item.isReturnItem
                                                      ? 'Switch to Sale item'
                                                      : 'Mark as Customer Return / Exchange item',
                                                  onPressed: () => ref
                                                      .read(
                                                          cartProvider.notifier)
                                                      .toggleItemAsReturn(
                                                          index),
                                                ),

                                                // Trash Red button
                                                IconButton(
                                                  icon: const Icon(
                                                      Icons.delete_outline,
                                                      size: 18,
                                                      color: Color(0xFFEF4444)),
                                                  onPressed: () => ref
                                                      .read(
                                                          cartProvider.notifier)
                                                      .removeAt(index),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                              ),

                              // ================= CART BOTTOM SUMMARY BAR =================
                              PosSummaryBar(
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
                                onParkSale: _suspendSale,
                                onDraftQuote: _saveQuotation,
                                onSendToCashCounterToken:
                                    _sendToCashCounterToken,
                                onQuickCredit: _quickCreditCheckout,
                                onRecentTransactions:
                                    _openRecentTransactionsModal,
                                onQuickCard: _quickCardCheckout,
                                onMultiplePay: _handleMultiplePayClick,
                                onQuickCash: _quickCashCheckout,
                              ),
                            ],
                          ),
                        ),
                      ),

                    // ================= RIGHT: COMPACT PRODUCT CATALOG =================
                    if ((!isTabletCompact && _showProductPanel) ||
                        (isTabletCompact && _mobileTabIndex == 1))
                      Expanded(
                        flex: isTabletCompact ? 1 : 3,
                        child: Container(
                          color: subtleBg,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Row 2: Filter Pills & View Layout Switcher (Directly above products)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF1F5F9),
                                  border: Border(
                                    bottom: BorderSide(
                                        color: borderColor, width: 0.8),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          children: [
                                            _filterBtn(
                                              icon: Icons.grid_view_outlined,
                                              label: _selectedCategoryId != null
                                                  ? '${PosLocalization.tr('Category', settings: widget.settings)}: ${_categories.firstWhere((c) => c.id == _selectedCategoryId, orElse: () => Category(name: PosLocalization.tr('Category', settings: widget.settings), code: '')).name}'
                                                  : PosLocalization.tr(
                                                      'Category',
                                                      settings:
                                                          widget.settings),
                                              count: _selectedCategoryId != null
                                                  ? null
                                                  : _categories.length,
                                              isSelected:
                                                  _selectedCategoryId != null,
                                              onTap: _showCategoryFilterDialog,
                                              onClear:
                                                  _selectedCategoryId != null
                                                      ? () {
                                                          setState(() =>
                                                              _selectedCategoryId =
                                                                  null);
                                                          _applyProductFilter();
                                                        }
                                                      : null,
                                              isDark: isDark,
                                            ),
                                            const SizedBox(width: 8),
                                            _filterBtn(
                                              icon: Icons
                                                  .branding_watermark_outlined,
                                              label: _selectedBrandId != null
                                                  ? '${PosLocalization.tr('Brands', settings: widget.settings)}: ${_brands.firstWhere((b) => b.id == _selectedBrandId, orElse: () => Brand(name: 'Brand')).name}'
                                                  : PosLocalization.tr('Brands',
                                                      settings:
                                                          widget.settings),
                                              count: _selectedBrandId != null
                                                  ? null
                                                  : _brands.length,
                                              isSelected:
                                                  _selectedBrandId != null,
                                              onTap: _showBrandFilterDialog,
                                              onClear: _selectedBrandId != null
                                                  ? () {
                                                      setState(() =>
                                                          _selectedBrandId =
                                                              null);
                                                      _applyProductFilter();
                                                    }
                                                  : null,
                                              isDark: isDark,
                                            ),
                                            const SizedBox(width: 8),
                                            _filterBtn(
                                              icon: Icons.star_border,
                                              label: PosLocalization.tr(
                                                  'Featured Products',
                                                  settings: widget.settings),
                                              count: null,
                                              isSelected: _filterFeatured,
                                              onTap: () {
                                                setState(() => _filterFeatured =
                                                    !_filterFeatured);
                                                _applyProductFilter();
                                              },
                                              isDark: isDark,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),

                                    // Segmented Layout Switcher: [ ⊞ Grid ] [ List ]
                                    Container(
                                      height: 30,
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1E293B)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: inputBorder),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          // Grid View Button
                                          Tooltip(
                                            message: 'Grid View [F5]',
                                            child: InkWell(
                                              onTap: () {
                                                if (!_isGridView) {
                                                  _toggleProductLayout();
                                                }
                                              },
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: _isGridView
                                                      ? const Color(0xFF4F46E5)
                                                      : Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons.grid_view_rounded,
                                                      size: 13,
                                                      color: _isGridView
                                                          ? Colors.white
                                                          : textSecondary,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      PosLocalization.tr('Grid',
                                                          settings:
                                                              widget.settings),
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _isGridView
                                                            ? Colors.white
                                                            : textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 2),

                                          // List View Button
                                          Tooltip(
                                            message: 'List View [F5]',
                                            child: InkWell(
                                              onTap: () {
                                                if (_isGridView) {
                                                  _toggleProductLayout();
                                                }
                                              },
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: !_isGridView
                                                      ? const Color(0xFF4F46E5)
                                                      : Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .format_list_bulleted_rounded,
                                                      size: 14,
                                                      color: !_isGridView
                                                          ? Colors.white
                                                          : textSecondary,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      PosLocalization.tr('List',
                                                          settings:
                                                              widget.settings),
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: !_isGridView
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
                                  ],
                                ),
                              ),

                              // Switchable Product Layout: Grid OR List View
                              Expanded(
                                child: _loadingCatalog
                                    ? const Center(
                                        child: CircularProgressIndicator())
                                    : _products.isEmpty
                                        ? Center(
                                            child: Container(
                                              constraints: const BoxConstraints(
                                                  maxWidth: 450),
                                              padding: const EdgeInsets.all(28),
                                              decoration: BoxDecoration(
                                                color: cardBg,
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                border: Border.all(
                                                    color: borderColor),
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 60,
                                                    height: 60,
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                              0xFF4F46E5)
                                                          .withValues(
                                                              alpha: 0.12),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(
                                                        Icons
                                                            .point_of_sale_rounded,
                                                        color:
                                                            Color(0xFF4F46E5),
                                                        size: 30),
                                                  ),
                                                  const SizedBox(height: 14),
                                                  Text(
                                                    PosLocalization.tr(
                                                        'No Products in Catalog Yet',
                                                        settings:
                                                            widget.settings),
                                                    style: TextStyle(
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color: textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Text(
                                                    PosLocalization.tr(
                                                        'Add products with selling price and initial stock to start billing immediately!',
                                                        settings:
                                                            widget.settings),
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color: textSecondary,
                                                        height: 1.4),
                                                  ),
                                                  const SizedBox(height: 18),
                                                  ElevatedButton.icon(
                                                    style: ElevatedButton
                                                        .styleFrom(
                                                      backgroundColor:
                                                          const Color(
                                                              0xFF4F46E5),
                                                      foregroundColor:
                                                          Colors.white,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 20,
                                                          vertical: 12),
                                                      shape:
                                                          RoundedRectangleBorder(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          8)),
                                                    ),
                                                    icon: const Icon(
                                                        Icons.add_rounded,
                                                        size: 18),
                                                    label: Text(
                                                      PosLocalization.tr(
                                                          'Add First Product',
                                                          settings:
                                                              widget.settings),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 13),
                                                    ),
                                                    onPressed: () {
                                                      showDialog(
                                                        context: context,
                                                        builder: (_) =>
                                                            AddProductDialog(
                                                          onProductSaved:
                                                              () async {
                                                            await _reloadCatalogFromScratch();
                                                          },
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                        : _isGridView
                                            ? LayoutBuilder(
                                                builder:
                                                    (context, constraints) {
                                                  final width =
                                                      constraints.maxWidth;
                                                  // High-density responsive column count:
                                                  final int crossAxisCount =
                                                      width >= 1100
                                                          ? 6
                                                          : (width >= 880
                                                              ? 5
                                                              : (width >= 660
                                                                  ? 4
                                                                  : (width >=
                                                                          440
                                                                      ? 3
                                                                      : 2)));
                                                  // Fixed compact height so cards never stretch into giant blocks
                                                  const double cardHeight =
                                                      122.0;

                                                  return GridView.builder(
                                                    controller:
                                                        _catalogScrollController,
                                                    padding:
                                                        const EdgeInsets.all(8),
                                                    gridDelegate:
                                                        SliverGridDelegateWithFixedCrossAxisCount(
                                                      crossAxisCount:
                                                          crossAxisCount,
                                                      mainAxisExtent:
                                                          cardHeight,
                                                      crossAxisSpacing: 6,
                                                      mainAxisSpacing: 6,
                                                    ),
                                                    itemCount:
                                                        _products.length +
                                                            (_loadingMoreCatalog
                                                                ? 1
                                                                : 0),
                                                    itemBuilder:
                                                        (context, index) {
                                                      if (index >=
                                                          _products.length) {
                                                        return const Center(
                                                          child: Padding(
                                                            padding:
                                                                EdgeInsets.all(
                                                                    12),
                                                            child:
                                                                CircularProgressIndicator(
                                                                    strokeWidth:
                                                                        2),
                                                          ),
                                                        );
                                                      }
                                                      final p =
                                                          _products[index];
                                                      final currency = widget
                                                          .settings
                                                          .currencySymbol;
                                                      final isOutOfStock =
                                                          p.isOutOfStock;
                                                      final isLowStock =
                                                          !isOutOfStock &&
                                                              p.stockQuantity <=
                                                                  5;

                                                      return Material(
                                                        color: cardBg,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                        elevation: 0,
                                                        clipBehavior:
                                                            Clip.antiAlias,
                                                        child: InkWell(
                                                          onTap: () =>
                                                              _addToCart(p),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                          hoverColor:
                                                              const Color(
                                                                      0xFF4F46E5)
                                                                  .withValues(
                                                                      alpha:
                                                                          0.04),
                                                          child: Container(
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                                    horizontal:
                                                                        7,
                                                                    vertical:
                                                                        6),
                                                            decoration:
                                                                BoxDecoration(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          6),
                                                              border: Border.all(
                                                                  color:
                                                                      borderColor),
                                                            ),
                                                            child: Column(
                                                              crossAxisAlignment:
                                                                  CrossAxisAlignment
                                                                      .stretch,
                                                              mainAxisAlignment:
                                                                  MainAxisAlignment
                                                                      .spaceBetween,
                                                              children: [
                                                                // Top Row: Stock Badge & Unit
                                                                Row(
                                                                  mainAxisAlignment:
                                                                      MainAxisAlignment
                                                                          .spaceBetween,
                                                                  children: [
                                                                    Flexible(
                                                                      child:
                                                                          Container(
                                                                        padding: const EdgeInsets
                                                                            .symmetric(
                                                                            horizontal:
                                                                                4,
                                                                            vertical:
                                                                                1.5),
                                                                        decoration:
                                                                            BoxDecoration(
                                                                          color: isOutOfStock
                                                                              ? (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEE2E2))
                                                                              : (isLowStock ? (isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7)) : (isDark ? const Color(0xFF052E16) : const Color(0xFFDCFCE7))),
                                                                          borderRadius:
                                                                              BorderRadius.circular(3),
                                                                        ),
                                                                        child:
                                                                            Text(
                                                                          isOutOfStock
                                                                              ? 'Out of stock'
                                                                              : '${p.stockQuantity % 1 == 0 ? p.stockQuantity.toInt() : p.stockQuantity.toStringAsFixed(1)} ${PosLocalization.tr('in stock', settings: widget.settings)}',
                                                                          maxLines:
                                                                              1,
                                                                          overflow:
                                                                              TextOverflow.ellipsis,
                                                                          style:
                                                                              TextStyle(
                                                                            fontSize:
                                                                                8.5,
                                                                            fontWeight:
                                                                                FontWeight.bold,
                                                                            color: isOutOfStock
                                                                                ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626))
                                                                                : (isLowStock ? (isDark ? const Color(0xFFFCD34D) : const Color(0xFFD97706)) : (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF16A34A))),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                    const SizedBox(
                                                                        width:
                                                                            4),
                                                                    if (p.unit
                                                                        .isNotEmpty)
                                                                      Flexible(
                                                                        child:
                                                                            Text(
                                                                          p.unit,
                                                                          style: TextStyle(
                                                                              fontSize: 8.5,
                                                                              fontWeight: FontWeight.w600,
                                                                              color: textSecondary),
                                                                          overflow:
                                                                              TextOverflow.ellipsis,
                                                                        ),
                                                                      ),
                                                                  ],
                                                                ),

                                                                // Product Thumbnail, Title & Details
                                                                Expanded(
                                                                  child:
                                                                      Padding(
                                                                    padding: const EdgeInsets
                                                                        .symmetric(
                                                                        vertical:
                                                                            2),
                                                                    child: Row(
                                                                      crossAxisAlignment:
                                                                          CrossAxisAlignment
                                                                              .center,
                                                                      children: [
                                                                        ProductThumbnail(
                                                                          imagePath:
                                                                              p.resolvedImagePath,
                                                                          imageColor:
                                                                              p.imageColor,
                                                                          size:
                                                                              36,
                                                                          borderRadius:
                                                                              6,
                                                                        ),
                                                                        const SizedBox(
                                                                            width:
                                                                                7),
                                                                        Expanded(
                                                                          child:
                                                                              Column(
                                                                            crossAxisAlignment:
                                                                                CrossAxisAlignment.start,
                                                                            mainAxisAlignment:
                                                                                MainAxisAlignment.center,
                                                                            children: [
                                                                              Text(
                                                                                p.name,
                                                                                style: TextStyle(
                                                                                  fontWeight: FontWeight.bold,
                                                                                  fontSize: 11,
                                                                                  color: textPrimary,
                                                                                  height: 1.15,
                                                                                ),
                                                                                maxLines: 2,
                                                                                overflow: TextOverflow.ellipsis,
                                                                              ),
                                                                              const SizedBox(height: 1),
                                                                              Row(
                                                                                children: [
                                                                                  if (p.isVariable) ...[
                                                                                    Container(
                                                                                      margin: const EdgeInsets.only(right: 4),
                                                                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                                                                                      decoration: BoxDecoration(
                                                                                        color: const Color(0xFF4F46E5).withValues(alpha: 0.14),
                                                                                        borderRadius: BorderRadius.circular(3),
                                                                                      ),
                                                                                      child: const Text(
                                                                                        'VAR',
                                                                                        style: TextStyle(fontSize: 7.5, fontWeight: FontWeight.bold, color: Color(0xFF4F46E5)),
                                                                                      ),
                                                                                    ),
                                                                                  ],
                                                                                  Expanded(
                                                                                    child: Text(
                                                                                      p.sku,
                                                                                      style: TextStyle(fontSize: 9, color: textSecondary),
                                                                                      maxLines: 1,
                                                                                      overflow: TextOverflow.ellipsis,
                                                                                    ),
                                                                                  ),
                                                                                  if (p.expiryDate != null && p.expiryDate!.isNotEmpty) ...[
                                                                                    Builder(
                                                                                      builder: (_) {
                                                                                        final pExp = _getDaysUntilExpiry(p.expiryDate);
                                                                                        if (pExp == null || pExp > 60) return const SizedBox.shrink();
                                                                                        final isExp = pExp < 0;
                                                                                        return Container(
                                                                                          margin: const EdgeInsets.only(left: 3),
                                                                                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                                                                                          decoration: BoxDecoration(
                                                                                            color: isExp ? (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEE2E2)) : (isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7)),
                                                                                            borderRadius: BorderRadius.circular(3),
                                                                                            border: Border.all(
                                                                                              color: isExp ? const Color(0xFFEF4444) : const Color(0xFFF59E0B),
                                                                                              width: 0.5,
                                                                                            ),
                                                                                          ),
                                                                                          child: Row(
                                                                                            mainAxisSize: MainAxisSize.min,
                                                                                            children: [
                                                                                              Icon(
                                                                                                isExp ? Icons.cancel_outlined : Icons.warning_amber_rounded,
                                                                                                size: 8,
                                                                                                color: isExp ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626)) : (isDark ? const Color(0xFFFCD34D) : const Color(0xFFD97706)),
                                                                                              ),
                                                                                              const SizedBox(width: 1.5),
                                                                                              Text(
                                                                                                isExp ? 'Expired' : '${pExp}d',
                                                                                                style: TextStyle(
                                                                                                  fontSize: 7.5,
                                                                                                  fontWeight: FontWeight.bold,
                                                                                                  color: isExp ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626)) : (isDark ? const Color(0xFFFCD34D) : const Color(0xFFD97706)),
                                                                                                ),
                                                                                              ),
                                                                                            ],
                                                                                          ),
                                                                                        );
                                                                                      },
                                                                                    ),
                                                                                  ],
                                                                                ],
                                                                              ),
                                                                            ],
                                                                          ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  ),
                                                                ),

                                                                // Price & Add Button Row
                                                                Row(
                                                                  mainAxisAlignment:
                                                                      MainAxisAlignment
                                                                          .spaceBetween,
                                                                  crossAxisAlignment:
                                                                      CrossAxisAlignment
                                                                          .center,
                                                                  children: [
                                                                    Expanded(
                                                                      child:
                                                                          Text(
                                                                        '$currency ${p.sellingPrice.toStringAsFixed(2)}',
                                                                        style:
                                                                            TextStyle(
                                                                          fontSize:
                                                                              11.5,
                                                                          fontWeight:
                                                                              FontWeight.w900,
                                                                          color: isDark
                                                                              ? const Color(0xFFA5B4FC)
                                                                              : const Color(0xFF4F46E5),
                                                                        ),
                                                                        maxLines:
                                                                            1,
                                                                        overflow:
                                                                            TextOverflow.ellipsis,
                                                                      ),
                                                                    ),
                                                                    Container(
                                                                      width: 20,
                                                                      height:
                                                                          20,
                                                                      decoration:
                                                                          BoxDecoration(
                                                                        color: const Color(
                                                                            0xFF4F46E5),
                                                                        borderRadius:
                                                                            BorderRadius.circular(4),
                                                                      ),
                                                                      child: const Icon(
                                                                          Icons
                                                                              .add,
                                                                          color: Colors
                                                                              .white,
                                                                          size:
                                                                              13),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  );
                                                },
                                              )
                                            : ListView.separated(
                                                controller:
                                                    _catalogScrollController,
                                                padding: EdgeInsets.all(
                                                    isSmallScreen ? 6 : 10),
                                                itemCount: _products.length +
                                                    (_loadingMoreCatalog
                                                        ? 1
                                                        : 0),
                                                separatorBuilder: (_, __) =>
                                                    SizedBox(
                                                        height: isSmallScreen
                                                            ? 4
                                                            : 6),
                                                itemBuilder: (context, index) {
                                                  if (index >=
                                                      _products.length) {
                                                    return const Padding(
                                                      padding:
                                                          EdgeInsets.symmetric(
                                                              vertical: 12),
                                                      child: Center(
                                                        child: SizedBox(
                                                          width: 22,
                                                          height: 22,
                                                          child:
                                                              CircularProgressIndicator(
                                                                  strokeWidth:
                                                                      2),
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                  final p = _products[index];
                                                  final currency = widget
                                                      .settings.currencySymbol;
                                                  final isOutOfStock =
                                                      p.isOutOfStock;
                                                  final isLowStock =
                                                      !isOutOfStock &&
                                                          p.stockQuantity <= 5;
                                                  final isDenseCatalog =
                                                      isSmallScreen ||
                                                          widget.settings
                                                              .compactPosProductList;

                                                  return Material(
                                                    color: cardBg,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            isDenseCatalog
                                                                ? 6
                                                                : 8),
                                                    child: InkWell(
                                                      onTap: () =>
                                                          _addToCart(p),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              isDenseCatalog
                                                                  ? 6
                                                                  : 8),
                                                      child: Container(
                                                        padding: EdgeInsets
                                                            .symmetric(
                                                          horizontal:
                                                              isDenseCatalog
                                                                  ? 8
                                                                  : 14,
                                                          vertical:
                                                              isDenseCatalog
                                                                  ? 5
                                                                  : 10,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                  isDenseCatalog
                                                                      ? 6
                                                                      : 8),
                                                          border: Border.all(
                                                              color:
                                                                  borderColor),
                                                        ),
                                                        child: Row(
                                                          children: [
                                                            ProductThumbnail(
                                                              imagePath: p
                                                                  .resolvedImagePath,
                                                              imageColor:
                                                                  p.imageColor,
                                                              size:
                                                                  isDenseCatalog
                                                                      ? 28
                                                                      : 38,
                                                              borderRadius:
                                                                  isDenseCatalog
                                                                      ? 6
                                                                      : 8,
                                                              fallbackIcon: Icons
                                                                  .inventory_2_outlined,
                                                            ),
                                                            SizedBox(
                                                                width:
                                                                    isDenseCatalog
                                                                        ? 7
                                                                        : 12),
                                                            Expanded(
                                                              child: Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .start,
                                                                children: [
                                                                  Row(
                                                                    children: [
                                                                      if (p
                                                                          .isVariable) ...[
                                                                        Container(
                                                                          margin: const EdgeInsets
                                                                              .only(
                                                                              right: 6),
                                                                          padding: const EdgeInsets
                                                                              .symmetric(
                                                                              horizontal: 5,
                                                                              vertical: 1),
                                                                          decoration:
                                                                              BoxDecoration(
                                                                            color:
                                                                                const Color(0xFF4F46E5).withValues(alpha: 0.14),
                                                                            borderRadius:
                                                                                BorderRadius.circular(4),
                                                                          ),
                                                                          child:
                                                                              const Text(
                                                                            'VAR',
                                                                            style: TextStyle(
                                                                                fontSize: 8.5,
                                                                                fontWeight: FontWeight.bold,
                                                                                color: Color(0xFF4F46E5)),
                                                                          ),
                                                                        ),
                                                                      ],
                                                                      Expanded(
                                                                        child:
                                                                            Text(
                                                                          p.name,
                                                                          style:
                                                                              TextStyle(
                                                                            fontWeight:
                                                                                FontWeight.bold,
                                                                            fontSize: isSmallScreen
                                                                                ? 12
                                                                                : 13,
                                                                            color:
                                                                                textPrimary,
                                                                          ),
                                                                          maxLines:
                                                                              1,
                                                                          overflow:
                                                                              TextOverflow.ellipsis,
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                  const SizedBox(
                                                                      height:
                                                                          2),
                                                                  Wrap(
                                                                    spacing:
                                                                        isSmallScreen
                                                                            ? 6
                                                                            : 8,
                                                                    runSpacing:
                                                                        2,
                                                                    children: [
                                                                      Text(
                                                                          'SKU: ${p.sku}',
                                                                          style: TextStyle(
                                                                              fontSize: isSmallScreen ? 10 : 11,
                                                                              color: textSecondary)),
                                                                      if (p.unit
                                                                          .isNotEmpty)
                                                                        Text(
                                                                            '• ${PosLocalization.tr('Unit', settings: widget.settings)}: ${PosLocalization.tr(p.unit, settings: widget.settings)}',
                                                                            style:
                                                                                TextStyle(fontSize: isSmallScreen ? 10 : 11, color: textSecondary)),
                                                                      if (p.batchNumber !=
                                                                              null &&
                                                                          p.batchNumber!
                                                                              .isNotEmpty)
                                                                        Text(
                                                                            '• Batch: ${p.batchNumber}',
                                                                            style:
                                                                                TextStyle(fontSize: isSmallScreen ? 10 : 11, color: textSecondary)),
                                                                      if (p.expiryDate !=
                                                                              null &&
                                                                          p.expiryDate!
                                                                              .isNotEmpty)
                                                                        Builder(
                                                                          builder:
                                                                              (_) {
                                                                            final pExp =
                                                                                _getDaysUntilExpiry(p.expiryDate);
                                                                            if (pExp == null ||
                                                                                pExp > 60) {
                                                                              return const SizedBox.shrink();
                                                                            }
                                                                            final isExp =
                                                                                pExp < 0;
                                                                            return Text(
                                                                              isExp ? '• EXPIRED (${p.expiryDate})' : '• Exp: ${pExp}d (${p.expiryDate})',
                                                                              style: TextStyle(
                                                                                fontSize: isSmallScreen ? 10 : 11,
                                                                                fontWeight: FontWeight.bold,
                                                                                color: isExp ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                                                                              ),
                                                                            );
                                                                          },
                                                                        ),
                                                                    ],
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                            // Stock Status Pill
                                                            Container(
                                                              padding: EdgeInsets
                                                                  .symmetric(
                                                                horizontal:
                                                                    isSmallScreen
                                                                        ? 6
                                                                        : 8,
                                                                vertical:
                                                                    isSmallScreen
                                                                        ? 2
                                                                        : 3,
                                                              ),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: isOutOfStock
                                                                    ? (isDark
                                                                        ? const Color(
                                                                            0xFF450A0A)
                                                                        : const Color(
                                                                            0xFFFEE2E2))
                                                                    : (isLowStock
                                                                        ? (isDark
                                                                            ? const Color(
                                                                                0xFF451A03)
                                                                            : const Color(
                                                                                0xFFFEF3C7))
                                                                        : (isDark
                                                                            ? const Color(0xFF052E16)
                                                                            : const Color(0xFFDCFCE7))),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            4),
                                                              ),
                                                              child: Text(
                                                                isOutOfStock
                                                                    ? 'Out'
                                                                    : '${p.stockQuantity.toInt()} ${PosLocalization.tr('stk', settings: widget.settings)}',
                                                                style:
                                                                    TextStyle(
                                                                  fontSize:
                                                                      isDenseCatalog
                                                                          ? 9
                                                                          : 10,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  color: isOutOfStock
                                                                      ? (isDark
                                                                          ? const Color(
                                                                              0xFFF87171)
                                                                          : const Color(
                                                                              0xFFDC2626))
                                                                      : (isLowStock
                                                                          ? (isDark
                                                                              ? const Color(
                                                                                  0xFFFCD34D)
                                                                              : const Color(
                                                                                  0xFFD97706))
                                                                          : (isDark
                                                                              ? const Color(0xFF6EE7B7)
                                                                              : const Color(0xFF16A34A))),
                                                                ),
                                                              ),
                                                            ),
                                                            SizedBox(
                                                                width:
                                                                    isDenseCatalog
                                                                        ? 6
                                                                        : 14),
                                                            // Price
                                                            Text(
                                                              '$currency ${p.sellingPrice.toStringAsFixed(0)}',
                                                              style: TextStyle(
                                                                fontSize:
                                                                    isDenseCatalog
                                                                        ? 11.5
                                                                        : 13,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w900,
                                                                color:
                                                                    textPrimary,
                                                              ),
                                                            ),
                                                            SizedBox(
                                                                width:
                                                                    isDenseCatalog
                                                                        ? 6
                                                                        : 12),
                                                            // Add Button
                                                            Container(
                                                              width:
                                                                  isDenseCatalog
                                                                      ? 22
                                                                      : 28,
                                                              height:
                                                                  isDenseCatalog
                                                                      ? 22
                                                                      : 28,
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: const Color(
                                                                    0xFF4F46E5),
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                        isDenseCatalog
                                                                            ? 4
                                                                            : 6),
                                                              ),
                                                              child: Icon(
                                                                  Icons.add,
                                                                  color: Colors
                                                                      .white,
                                                                  size:
                                                                      isDenseCatalog
                                                                          ? 14
                                                                          : 16),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // ================= SPEED SHORTCUTS FOOTER BAR =================
              Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: cardBg,
                  border: Border(top: BorderSide(color: borderColor)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _shortcutPill(
                          _shortcutBindings['help'] ?? 'F1',
                          '${PosLocalization.tr('Shortcuts Help', settings: widget.settings)} (?)',
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          _shortcutBindings['quickCash'] ?? 'F2',
                          PosLocalization.tr('Cash Checkout',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          _shortcutBindings['customerSearch'] ?? 'F3',
                          PosLocalization.tr('Customer',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          _shortcutBindings['suspendSale'] ?? 'F4',
                          PosLocalization.tr('Hold Bill',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          _shortcutBindings['multiPay'] ?? 'F7',
                          PosLocalization.tr('Partial / Split Pay',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          _shortcutBindings['clearCart'] ?? 'F8',
                          PosLocalization.tr('Reset Order',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          _shortcutBindings['registerDetails'] ?? 'F10',
                          PosLocalization.tr('Shift Reconciliation',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          'Ctrl+Z',
                          PosLocalization.tr('Undo Cart',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 10),
                      _shortcutPill(
                          'Esc',
                          PosLocalization.tr('Search Focus',
                              settings: widget.settings),
                          isDark),
                      const SizedBox(width: 24),
                      Text(
                        isTouchFriendly
                            ? PosLocalization.tr(
                                'Smart POS • Touch Mode Active',
                                settings: widget.settings)
                            : PosLocalization.tr(
                                'Smart POS Engine • Multi-Industry',
                                settings: widget.settings),
                        style: TextStyle(
                            fontSize: 10,
                            color: textSecondary,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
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
  }) {
    final fg = onSolid
        ? Colors.white
        : (fgColor ?? (isDark ? Colors.white : const Color(0xFF334155)));
    final bg = onSolid
        ? Colors.white.withValues(alpha: 0.20)
        : (fgColor != null
            ? fgColor.withValues(alpha: 0.12)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)));
    final border = onSolid
        ? Colors.white.withValues(alpha: 0.35)
        : (fgColor != null
            ? fgColor.withValues(alpha: 0.35)
            : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)));

    return Directionality(
      textDirection: ui.TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: border, width: 0.8),
        ),
        child: Text(
          keyLabel,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            color: fg,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }

  Widget _shortcutPill(String keyLabel, String actionLabel, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Directionality(
          textDirection: ui.TextDirection.ltr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              keyLabel,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          actionLabel,
          style: TextStyle(
              fontSize: 10,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _filterBtn({
    required IconData icon,
    required String label,
    int? count,
    bool isSelected = false,
    VoidCallback? onTap,
    VoidCallback? onClear,
    bool isDark = false,
  }) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? const Color(0xFF312E81) : const Color(0xFFEEF2FF))
              : cardBg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color: isSelected ? const Color(0xFF4F46E5) : borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 14,
                color: isSelected
                    ? (isDark
                        ? const Color(0xFFA5B4FC)
                        : const Color(0xFF4F46E5))
                    : textSecondary),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isSelected
                      ? (isDark
                          ? const Color(0xFFA5B4FC)
                          : const Color(0xFF4F46E5))
                      : textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF4F46E5)
                      : (isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : textSecondary,
                  ),
                ),
              ),
            ],
            if (isSelected && onClear != null) ...[
              const SizedBox(width: 4),
              InkWell(
                onTap: onClear,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.close,
                      size: 12,
                      color: isDark
                          ? const Color(0xFFA5B4FC)
                          : const Color(0xFF4F46E5)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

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
                height: 40,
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
                  onSubmitted: (val) {
                    _closeProductDropdown();
                    _onBarcodeSubmitted(val);
                  },
                  onChanged: (val) {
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
                      fontSize: 13,
                      color: textSecondary,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded,
                        size: 20, color: Color(0xFF4F46E5)),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              _closeProductDropdown();
                              _applyProductFilter(immediate: true);
                            },
                            tooltip: 'Clear',
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: _posShortcutBadge('Esc', isDark: isDark),
                        ),
                      ],
                    ),
                    border: InputBorder.none,
                    filled: false,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    isDense: true,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: 'Fast Price & Stock Checker',
          child: InkWell(
            onTap: _openPriceCheckerDialog,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.qr_code_2_rounded,
                  color: Colors.white, size: 20),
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
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.add, color: Colors.white, size: 20),
            ),
          ),
        ),
      ],
    );
  }
}
