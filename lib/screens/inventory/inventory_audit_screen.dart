import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../models/models.dart';
import '../../navigation/app_routes.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

class InventoryAuditScreen extends StatefulWidget {
  final BusinessSettings settings;
  final int
      initialTab; // 0: Stock Overview, 1: Dead Stock, 2: Expiring Soon, 3: Out of Stock

  const InventoryAuditScreen({
    super.key,
    required this.settings,
    this.initialTab = 0,
  });

  @override
  State<InventoryAuditScreen> createState() => _InventoryAuditScreenState();
}

class _InventoryAuditScreenState extends State<InventoryAuditScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final List<ScrollController> _tabScrollControllers =
      List.generate(5, (_) => ScrollController());
  final TextEditingController _barcodeScanCtrl = TextEditingController();
  final TextEditingController _countReasonCtrl =
      TextEditingController(text: 'Physical Barcode Cycle Count');
  final FocusNode _barcodeFocusNode = FocusNode();
  final Map<int, double> _countedQuantities = {};
  final Map<int, TextEditingController> _qtyInputControllers = {};
  bool _isSubmittingCount = false;
  List<Product> _allProducts = [];
  List<Product> _deadStock = [];
  List<Product> _expiringProducts = [];
  List<Product> _outOfStock = [];
  List<BusinessLocation> _locations = [];
  int _selectedLocationId = 1;
  Map<int, double> _branchStockMap = {};
  bool _loading = true;
  String _searchQuery = '';

  double _systemQtyForProduct(Product p) {
    final pid = p.id;
    if (pid == null) return p.stockQuantity;
    if (_branchStockMap.containsKey(pid)) {
      return _branchStockMap[pid]!;
    }
    return _selectedLocationId <= 1 ? p.stockQuantity : 0.0;
  }

  String _fmtQty(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 5,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 4),
    );
    _loadInventoryData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _barcodeScanCtrl.dispose();
    _countReasonCtrl.dispose();
    _barcodeFocusNode.dispose();
    for (final c in _qtyInputControllers.values) {
      c.dispose();
    }
    for (final c in _tabScrollControllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInventoryData() async {
    try {
      final db = await DatabaseService.initialize();
      final prods = await db.getProducts();
      final dead = await db.getDeadStockProducts();
      final expiring = await db.getExpiringProducts(monthsAhead: 6);
      final locs = await db.getBusinessLocations();
      if (locs.isNotEmpty &&
          !locs.any((l) => (l.id ?? 1) == _selectedLocationId)) {
        _selectedLocationId = locs.first.id ?? 1;
      }
      final branchStock = await db.getProductsStockAtLocationBatch(
        prods.where((p) => p.id != null).map((p) => p.id!).toList(),
        _selectedLocationId,
      );
      final oos = prods
          .where(
              (p) => p.manageStock && (p.isOutOfStock || p.stockQuantity <= 0))
          .toList();

      if (mounted) {
        setState(() {
          _allProducts = prods;
          _deadStock = dead;
          _expiringProducts = expiring;
          _outOfStock = oos;
          _locations = locs;
          _branchStockMap = branchStock;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _onLocationChanged(int newLocId) async {
    if (newLocId == _selectedLocationId) return;
    final db = await DatabaseService.initialize();
    final branchStock = await db.getProductsStockAtLocationBatch(
      _allProducts.where((p) => p.id != null).map((p) => p.id!).toList(),
      newLocId,
    );
    if (!mounted) return;
    setState(() {
      _selectedLocationId = newLocId;
      _branchStockMap = branchStock;
      _countedQuantities.clear();
      for (final c in _qtyInputControllers.values) {
        c.dispose();
      }
      _qtyInputControllers.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.settings.currencySymbol;
    final canViewCost =
        RoutePermissions.canViewCostPrice(AuthService.currentUser);
    final totalUnits = _allProducts
        .where((p) => p.manageStock && p.stockQuantity > 0)
        .fold(0.0, (sum, p) => sum + p.stockQuantity);
    final totalValuation = _allProducts
        .where((p) => p.manageStock && p.stockQuantity > 0)
        .fold(0.0, (sum, p) => sum + (p.stockQuantity * p.purchasePrice));
    final deadValuation = _deadStock
        .where((p) => p.manageStock && p.stockQuantity > 0)
        .fold(0.0, (sum, p) => sum + (p.stockQuantity * p.purchasePrice));

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr(
                            'Stock Audit, Dead Stock & Expiry Center'),
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: textPrimary,
                            letterSpacing: -0.3),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Track current on-hand quantities, stagnant/dead inventory, and impending batch expiries.'),
                        style: TextStyle(fontSize: 13, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF059669),
                        side: const BorderSide(color: Color(0xFF059669)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                      label: const Text('Barcode Stock-Take',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () {
                        _tabController.animateTo(4);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _barcodeFocusNode.requestFocus();
                        });
                      },
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFDC2626)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.broken_image_outlined, size: 18),
                      label: Text(
                          PosLocalization.tr('Record Damage / Loss',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _openRecordDamageLossDialog,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(PosLocalization.tr('Refresh Stock Stats'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () {
                        setState(() => _loading = true);
                        _loadInventoryData();
                      },
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Top Stat Cards Row
            Row(
              children: [
                _metricCard(
                  title: 'Total Stock In Hand',
                  value: '${totalUnits.toInt()} Units',
                  subtitle: canViewCost
                      ? '${CurrencyFormatter.exact((totalValuation).toDouble(), currency: currency)} Cost Value'
                      : 'Active catalog stock units',
                  icon: Icons.inventory_2_rounded,
                  color: const Color(0xFF4F46E5),
                  bgColor: const Color(0xFFEEF2FF),
                ),
                const SizedBox(width: 14),
                _metricCard(
                  title: 'Dead Stock (No Sales)',
                  value: '${_deadStock.length} Items',
                  subtitle: canViewCost
                      ? '${CurrencyFormatter.exact((deadValuation).toDouble(), currency: currency)} Tied Up'
                      : 'Items with zero recent movement',
                  icon: Icons.hourglass_disabled_rounded,
                  color: const Color(0xFFD97706),
                  bgColor: const Color(0xFFFEF3C7),
                ),
                const SizedBox(width: 14),
                _metricCard(
                  title: 'Expiring In 6 Months',
                  value: '${_expiringProducts.length} Items',
                  subtitle: 'Immediate clearance needed',
                  icon: Icons.event_busy_rounded,
                  color: const Color(0xFFDC2626),
                  bgColor: const Color(0xFFFEF2F2),
                ),
                const SizedBox(width: 14),
                _metricCard(
                  title: 'Out of Stock Alert',
                  value: '${_outOfStock.length} Items',
                  subtitle: 'Restock order required',
                  icon: Icons.remove_shopping_cart_rounded,
                  color: const Color(0xFFE11D48),
                  bgColor: const Color(0xFFFFF1F2),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Tabs Header
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: borderColor)),
              ),
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: const Color(0xFF4F46E5),
                unselectedLabelColor: textSecondary,
                indicatorColor: const Color(0xFF4F46E5),
                indicatorWeight: 3,
                tabs: [
                  Tab(
                      icon: const Icon(Icons.list_alt_rounded),
                      text: 'Full Stock Inventory (${_allProducts.length})'),
                  Tab(
                      icon: const Icon(Icons.hourglass_bottom_rounded),
                      text: 'Dead Stock (${_deadStock.length})'),
                  Tab(
                      icon: const Icon(Icons.event_available_rounded),
                      text: 'Expiring Soon (6M) (${_expiringProducts.length})'),
                  Tab(
                      icon: const Icon(Icons.warning_amber_rounded),
                      text: 'Out of Stock / Critical (${_outOfStock.length})'),
                  Tab(
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      text:
                          'Physical Cycle Count (${_countedQuantities.length})'),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Search Bar
            Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: TextField(
                style: TextStyle(fontSize: 13, color: textPrimary),
                onChanged: (val) =>
                    setState(() => _searchQuery = val.trim().toLowerCase()),
                decoration: InputDecoration(
                  icon: Icon(Icons.search, size: 18, color: textSecondary),
                  hintText: PosLocalization.tr(
                      'Search product by name, SKU, or batch number...'),
                  hintStyle: TextStyle(fontSize: 13, color: textSecondary),
                  border: InputBorder.none,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // TabBar Views
            _loading
                ? const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(
                        child: CircularProgressIndicator(
                            color: Color(0xFF4F46E5))))
                : SizedBox(
                    height: 560,
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        // TAB 0: Full Stock
                        _buildProductTable(
                            _filterProducts(_allProducts), currency,
                            isDeadTab: false),
                        // TAB 1: Dead Stock
                        _buildProductTable(
                            _filterProducts(_deadStock), currency,
                            isDeadTab: true),
                        // TAB 2: Expiring Soon
                        _buildProductTable(
                            _filterProducts(_expiringProducts), currency,
                            isExpiringTab: true),
                        // TAB 3: Out of Stock
                        _buildProductTable(
                            _filterProducts(_outOfStock), currency,
                            isOutOfStockTab: true),
                        // TAB 4: Interactive Barcode Physical Cycle Count
                        _buildCycleCountTab(currency, canViewCost),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleBarcodeScan(String rawCode) async {
    final code = rawCode.trim().toLowerCase();
    if (code.isEmpty) return;
    Product? match = _allProducts
        .where((p) =>
            p.id != null &&
            p.manageStock &&
            (p.barcode.toLowerCase() == code || p.sku.toLowerCase() == code))
        .cast<Product?>()
        .firstOrNull;
    if (match == null) {
      try {
        final db = await DatabaseService.initialize();
        final varRows = await db.db.query(
          'variations',
          columns: ['product_id'],
          where: 'LOWER(sub_sku) = ?',
          whereArgs: [code],
          limit: 1,
        );
        if (varRows.isNotEmpty) {
          final parentId = varRows.first['product_id'] as int?;
          if (parentId != null) {
            match = _allProducts
                .where((p) => p.id == parentId && p.manageStock)
                .cast<Product?>()
                .firstOrNull;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    if (match == null) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text('No managed-stock product found for "$rawCode"'),
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    final pid = match.id!;
    final nextQty = (_countedQuantities[pid] ?? 0.0) + 1.0;
    setState(() {
      _countedQuantities[pid] = nextQty;
      final ctrl =
          _qtyInputControllers.putIfAbsent(pid, () => TextEditingController());
      ctrl.text = nextQty == nextQty.roundToDouble()
          ? nextQty.toInt().toString()
          : nextQty.toStringAsFixed(2);
      _barcodeScanCtrl.clear();
    });
    _barcodeFocusNode.requestFocus();
  }

  Future<void> _submitCycleCount() async {
    if (_isSubmittingCount || _countedQuantities.isEmpty) return;
    setState(() => _isSubmittingCount = true);
    try {
      final db = await DatabaseService.initialize();
      final locName = _locations
              .where((l) => (l.id ?? 1) == _selectedLocationId)
              .map((l) => l.name)
              .firstOrNull ??
          widget.settings.branchName;
      final res = await db.submitPhysicalStockCount(
        countedQuantities: Map<int, double>.from(_countedQuantities),
        locationId: _selectedLocationId,
        locationName: locName,
        reason: _countReasonCtrl.text.trim().isEmpty
            ? 'Physical Barcode Cycle Count'
            : _countReasonCtrl.text.trim(),
      );
      if (!mounted) return;
      final adj = res['adjustedCount'] as int? ?? 0;
      setState(() {
        _countedQuantities.clear();
        for (final c in _qtyInputControllers.values) {
          c.dispose();
        }
        _qtyInputControllers.clear();
      });
      await _loadInventoryData();
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              adj > 0
                  ? 'Stock-take posted: $adj item variances reconciled.'
                  : 'All counted quantities matched system stock — no adjustment needed.',
            ),
            backgroundColor: const Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed posting stock count: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingCount = false);
    }
  }

  Widget _buildCycleCountTab(String currency, bool canViewCost) {
    final curUser = AuthService.currentUser;
    final canPost = curUser != null &&
        (curUser.hasPermission('inventory.audit') ||
            curUser.hasPermission('inventory.adjust'));
    final countedProducts = _allProducts
        .where((p) => p.id != null && _countedQuantities.containsKey(p.id!))
        .toList();

    double shrinkageVal = 0.0;
    double surplusVal = 0.0;
    int varianceLines = 0;
    for (final p in countedProducts) {
      final counted = _countedQuantities[p.id!] ?? 0.0;
      final sysQty = _systemQtyForProduct(p);
      final diff = counted - sysQty;
      if (diff.abs() >= 0.0001) {
        varianceLines++;
        if (diff < 0) {
          shrinkageVal += diff.abs() * p.purchasePrice;
        } else {
          surplusVal += diff * p.purchasePrice;
        }
      }
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF334155);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_locations.length > 1)
                SizedBox(
                  width: 200,
                  child: SmartMenuDropdown<int>(
                    value: _locations
                            .any((l) => (l.id ?? 1) == _selectedLocationId)
                        ? _selectedLocationId
                        : (_locations.first.id ?? 1),
                    items: _locations.map((l) => l.id ?? 1).toList(),
                    decoration: InputDecoration(
                      labelText: 'Branch',
                      isDense: true,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    labelBuilder: (id) =>
                        _locations
                            .where((l) => (l.id ?? 1) == id)
                            .map((l) => l.name)
                            .firstOrNull ??
                        'Branch #$id',
                    onChanged: _onLocationChanged,
                  ),
                ),
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _barcodeScanCtrl,
                  focusNode: _barcodeFocusNode,
                  onSubmitted: _handleBarcodeScan,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.qr_code_scanner_rounded,
                        color: Color(0xFF4F46E5), size: 18),
                    hintText:
                        'Scan barcode or type exact SKU + Enter (+1 per scan)...',
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _countReasonCtrl,
                  decoration: InputDecoration(
                    labelText: 'Audit Reference / Note',
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    for (final p in _filterProducts(_allProducts)) {
                      if (p.id == null || !p.manageStock) continue;
                      _countedQuantities.putIfAbsent(
                          p.id!, () => _systemQtyForProduct(p));
                      final ctrl = _qtyInputControllers.putIfAbsent(
                          p.id!, () => TextEditingController());
                      final q = _countedQuantities[p.id!]!;
                      ctrl.text = q == q.roundToDouble()
                          ? q.toInt().toString()
                          : q.toStringAsFixed(2);
                    }
                  });
                },
                icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                label: const Text('Load Filtered'),
              ),
              if (_countedQuantities.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _countedQuantities.clear();
                    for (final c in _qtyInputControllers.values) {
                      c.dispose();
                    }
                    _qtyInputControllers.clear();
                  }),
                  child: const Text('Clear',
                      style: TextStyle(color: Color(0xFFDC2626))),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Counted Items: ${countedProducts.length}  •  Variances: $varianceLines'
                '${canViewCost ? '  •  Shrinkage: -${CurrencyFormatter.exact((shrinkageVal).toDouble(), currency: currency)}  •  Surplus: +${CurrencyFormatter.exact((surplusVal).toDouble(), currency: currency)}' : ''}',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: textPrimary),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                ),
                onPressed:
                    (!canPost || _isSubmittingCount || countedProducts.isEmpty)
                        ? null
                        : _submitCycleCount,
                icon: const Icon(Icons.fact_check_rounded, size: 16),
                label: Text(_isSubmittingCount
                    ? 'Posting...'
                    : 'Post Stock-Take Adjustment'),
              ),
            ],
          ),
          const Divider(height: 20),
          Expanded(
            child: countedProducts.isEmpty
                ? Center(
                    child: Text(
                      'Scan product barcodes above or click "Load Filtered" to begin physical cycle counting.',
                      style: TextStyle(color: textSecondary, fontSize: 13),
                    ),
                  )
                : Scrollbar(
                    controller: _tabScrollControllers[4],
                    thumbVisibility: true,
                    child: ListView.separated(
                      controller: _tabScrollControllers[4],
                      itemCount: countedProducts.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final p = countedProducts[index];
                        final pid = p.id!;
                        final counted = _countedQuantities[pid] ?? 0.0;
                        final sysQty = _systemQtyForProduct(p);
                        final diff = counted - sysQty;
                        final ctrl = _qtyInputControllers.putIfAbsent(
                          pid,
                          () => TextEditingController(text: _fmtQty(counted)),
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 8, horizontal: 6),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(p.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13)),
                                    Text(
                                        'SKU: ${p.sku} • Barcode: ${p.barcode}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B))),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'System: ${_fmtQty(sysQty)} ${p.unit}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12),
                                ),
                              ),
                              SizedBox(
                                width: 110,
                                child: TextField(
                                  controller: ctrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  onChanged: (v) {
                                    final trimmed = v.trim();
                                    if (trimmed.isEmpty) {
                                      setState(
                                          () => _countedQuantities[pid] = 0.0);
                                      return;
                                    }
                                    final parsed = double.tryParse(
                                        trimmed.replaceAll(',', ''));
                                    if (parsed != null &&
                                        parsed.isFinite &&
                                        parsed >= 0) {
                                      setState(() =>
                                          _countedQuantities[pid] = parsed);
                                    }
                                  },
                                  decoration: const InputDecoration(
                                    labelText: 'Counted',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 140,
                                child: Text(
                                  diff.abs() < 0.0001
                                      ? 'Match (0)'
                                      : (diff > 0
                                          ? '+${_fmtQty(diff)} Surplus'
                                          : '${_fmtQty(diff)} Short'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: diff.abs() < 0.0001
                                        ? const Color(0xFF059669)
                                        : (diff < 0
                                            ? const Color(0xFFDC2626)
                                            : const Color(0xFFD97706)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  List<Product> _filterProducts(List<Product> list) {
    if (_searchQuery.isEmpty) return list;
    return list.where((p) {
      final name = p.name.toLowerCase();
      final sku = p.sku.toLowerCase();
      final batch = (p.batchNumber ?? '').toLowerCase();
      return name.contains(_searchQuery) ||
          sku.contains(_searchQuery) ||
          batch.contains(_searchQuery);
    }).toList();
  }

  Widget _buildProductTable(
    List<Product> products,
    String currency, {
    bool isDeadTab = false,
    bool isExpiringTab = false,
    bool isOutOfStockTab = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (products.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        padding: const EdgeInsets.all(40),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isDeadTab
                    ? Icons.thumb_up_alt_outlined
                    : (isExpiringTab
                        ? Icons.verified_outlined
                        : Icons.check_circle_outline),
                size: 44,
                color: const Color(0xFF10B981),
              ),
              const SizedBox(height: 12),
              Text(
                isDeadTab
                    ? 'No Dead Stock Found! All inventory is turning over actively.'
                    : (isExpiringTab
                        ? 'No Products Expiring within 6 months! Shelf life is healthy.'
                        : 'No Products in this category.'),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: isDark
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF334155)),
              ),
            ],
          ),
        ),
      );
    }

    final scrollCtrl = _tabScrollControllers[
        isDeadTab ? 1 : (isExpiringTab ? 2 : (isOutOfStockTab ? 3 : 0))];

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Scrollbar(
          controller: scrollCtrl,
          thumbVisibility: true,
          trackVisibility: true,
          thickness: 9,
          radius: const Radius.circular(5),
          child: SingleChildScrollView(
            controller: scrollCtrl,
            scrollDirection: Axis.horizontal,
            physics: const AlwaysScrollableScrollPhysics(),
            child: SingleChildScrollView(
              primary: false,
              child: DataTable(
                columnSpacing: 22,
                horizontalMargin: 16,
                headingRowColor: WidgetStateProperty.all(
                  isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                ),
                headingTextStyle: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? const Color(0xFFCBD5E1)
                      : const Color(0xFF475569),
                  fontSize: 12,
                ),
                dataRowMinHeight: 50,
                dataRowMaxHeight: 56,
                columns: [
                  DataColumn(label: Text(PosLocalization.tr('PRODUCT ITEM'))),
                  DataColumn(label: Text(PosLocalization.tr('SKU / BATCH'))),
                  DataColumn(label: Text(PosLocalization.tr('EXPIRY DATE'))),
                  DataColumn(label: Text(PosLocalization.tr('ON HAND STOCK'))),
                  if (RoutePermissions.canViewCostPrice(
                      AuthService.currentUser))
                    DataColumn(label: Text(PosLocalization.tr('COST PRICE'))),
                  DataColumn(label: Text(PosLocalization.tr('SELLING PRICE'))),
                  if (RoutePermissions.canViewCostPrice(
                      AuthService.currentUser))
                    DataColumn(label: Text(PosLocalization.tr('STOCK VALUE'))),
                  DataColumn(label: Text(PosLocalization.tr('ALERT STATUS'))),
                ],
                rows: products.map((p) {
                  final stockValue = p.stockQuantity * p.purchasePrice;
                  return DataRow(
                    cells: [
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(p.name,
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A))),
                            Text('${p.categoryName} • ${p.brandName}',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B))),
                          ],
                        ),
                      ),
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(p.sku,
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155))),
                            if (p.batchNumber != null &&
                                p.batchNumber!.isNotEmpty)
                              Text('Batch: ${p.batchNumber}',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF0284C7),
                                      fontWeight: FontWeight.w600))
                            else
                              const Text('-',
                                  style: TextStyle(
                                      fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ),
                      DataCell(
                        p.expiryDate != null && p.expiryDate!.isNotEmpty
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isExpiringTab
                                      ? const Color(0xFFFEF2F2)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: isExpiringTab
                                          ? const Color(0xFFFECACA)
                                          : const Color(0xFFE2E8F0)),
                                ),
                                child: Text(
                                  p.expiryDate!,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: isExpiringTab
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF1E293B),
                                  ),
                                ),
                              )
                            : Text(PosLocalization.tr('Non-expiring'),
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.grey)),
                      ),
                      DataCell(
                        Text(
                          '${CurrencyFormatter.count(p.stockQuantity.toInt())} ${p.unit}',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: p.stockQuantity <= 0
                                ? const Color(0xFFEF4444)
                                : (isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                          ),
                        ),
                      ),
                      if (RoutePermissions.canViewCostPrice(
                          AuthService.currentUser))
                        DataCell(Text(
                            CurrencyFormatter.exact(
                                (p.purchasePrice).toDouble(),
                                currency: currency),
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF475569)))),
                      DataCell(Text(
                          CurrencyFormatter.exact((p.sellingPrice).toDouble(),
                              currency: currency),
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF10B981)))),
                      if (RoutePermissions.canViewCostPrice(
                          AuthService.currentUser))
                        DataCell(Text(
                            CurrencyFormatter.exact((stockValue).toDouble(),
                                currency: currency),
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF4F46E5)))),
                      DataCell(
                        _buildStockStatusBadge(p,
                            isDeadTab: isDeadTab, isExpiringTab: isExpiringTab),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStockStatusBadge(Product p,
      {bool isDeadTab = false, bool isExpiringTab = false}) {
    if (isDeadTab) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Text(PosLocalization.tr('Dead Stock (Slow)'),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFFB45309))),
      );
    }
    if (isExpiringTab) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFEE2E2),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Text(PosLocalization.tr('Expiring Soon'),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFFDC2626))),
      );
    }
    if (p.isOutOfStock || p.stockQuantity <= 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Text(PosLocalization.tr('OUT OF STOCK'),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFFDC2626))),
      );
    }
    if (p.isLowStock) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Text(PosLocalization.tr('LOW STOCK'),
            style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Color(0xFFD97706))),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Text(PosLocalization.tr('Optimal Stock'),
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF059669))),
    );
  }

  Future<void> _openRecordDamageLossDialog() async {
    final inStock = _allProducts.where((p) => p.stockQuantity > 0).toList();
    if (inStock.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('No in-stock products available to write off.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    Product? selected = inStock.first;
    final qtyCtrl = TextEditingController(text: '1');
    final noteCtrl = TextEditingController();
    String reason = 'Damaged / Broken';
    bool saving = false;
    const reasons = [
      'Damaged / Broken',
      'Expired',
      'Spoiled / Leaked',
      'Transit Damage',
      'Theft / Shrinkage',
      'Other Loss',
    ];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) {
            final qty = InputValidators.parseAmount(qtyCtrl.text);
            final maxQty = selected?.stockQuantity ?? 0.0;
            final costLoss = qty * (selected?.purchasePrice ?? 0.0);
            final invalidQty = qty <= 0 || qty > maxQty;

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              title: Row(
                children: [
                  const Icon(Icons.report_problem_rounded,
                      color: Color(0xFFDC2626), size: 22),
                  const SizedBox(width: 10),
                  Text(
                    PosLocalization.tr('Record Stock Damage / Loss',
                        settings: widget.settings),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SearchableDropdownField<Product>(
                      label: 'Product *',
                      selectedItem: selected,
                      items: inStock,
                      labelBuilder: (p) =>
                          '${p.name} (Stock: ${_fmtQty(_systemQtyForProduct(p))} ${p.unit})',
                      placeholder: 'Select Product...',
                      searchHint: 'Search product by name or SKU...',
                      prefixIcon: Icons.inventory_2_outlined,
                      onChanged: (p) => setDlg(() => selected = p),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: InputValidators.decimalFormatters,
                            onChanged: (_) => setDlg(() {}),
                            decoration: InputDecoration(
                              labelText: 'Lost Qty * (Max: ${_fmtQty(maxQty)})',
                              isDense: true,
                              border: const OutlineInputBorder(),
                              errorText: qty > maxQty
                                  ? 'Exceeds available stock'
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SmartMenuDropdown<String>(
                            value: reason,
                            items: reasons,
                            labelBuilder: (r) => r,
                            decoration: const InputDecoration(
                              labelText: 'Loss Reason *',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (v) => setDlg(() => reason = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Details / Remarks (Optional)',
                        hintText: 'e.g. Broken during unloading, expired batch',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: const Color(0xFFEF4444)
                                .withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Estimated Cost Loss:',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFEF4444)),
                          ),
                          Text(
                            CurrencyFormatter.exact(costLoss,
                                currency: currency),
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFEF4444)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 17),
                  label: Text(
                      saving ? 'Recording...' : 'Record Loss & Update Stock'),
                  onPressed: (saving || selected == null || invalidQty)
                      ? null
                      : () async {
                          setDlg(() => saving = true);
                          try {
                            final db = await DatabaseService.initialize();
                            final prod = selected!;
                            final refNo = await db.generateNextAdjustmentRef();
                            final item = StockAdjustmentItem(
                              productId: prod.id!,
                              productName: prod.name,
                              sku: prod.sku,
                              quantity: qty,
                              unitPrice: prod.purchasePrice,
                            );
                            final fullReason = noteCtrl.text.trim().isNotEmpty
                                ? '$reason — ${noteCtrl.text.trim()}'
                                : reason;
                            final locName = _locations
                                    .where((l) =>
                                        (l.id ?? 1) == _selectedLocationId)
                                    .map((l) => l.name)
                                    .firstOrNull ??
                                widget.settings.branchName;
                            await db.createStockAdjustment(StockAdjustment(
                              refNo: refNo,
                              locationId: _selectedLocationId,
                              locationName: locName,
                              adjustmentType: 'abnormal',
                              totalAmount: costLoss,
                              reason: fullReason,
                              date: DateFormat('yyyy-MM-dd HH:mm:ss')
                                  .format(DateTime.now()),
                              itemsJson: jsonEncode([item.toMap()]),
                            ));
                            if (ctx.mounted) Navigator.pop(ctx);
                            await _loadInventoryData();
                            if (mounted) {
                              AppToast.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFF10B981),
                                  content: Text(
                                    'Stock loss recorded ($refNo): ${_fmtQty(qty)} ${prod.unit} of "${prod.name}" deducted ($fullReason).',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            setDlg(() => saving = false);
                            if (mounted) {
                              AppToast.of(context).showSnackBar(
                                SnackBar(
                                    content: Text('Error: $e'),
                                    backgroundColor: Colors.red),
                              );
                            }
                          }
                        },
                ),
              ],
            );
          },
        ),
      );
    } finally {
      qtyCtrl.dispose();
      noteCtrl.dispose();
    }
  }

  Widget _metricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: isDark ? color.withValues(alpha: 0.16) : bgColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: color)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
