import 'dart:convert';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../navigation/app_routes.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

class StockTransfersScreen extends StatefulWidget {
  final BusinessSettings settings;
  final int initialTab; // 0: Transfers, 1: Adjustments

  const StockTransfersScreen(
      {super.key, required this.settings, this.initialTab = 0});

  @override
  State<StockTransfersScreen> createState() => _StockTransfersScreenState();
}

class _StockTransfersScreenState extends State<StockTransfersScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  List<StockTransfer> _transfers = [];
  List<StockAdjustment> _adjustments = [];
  List<BusinessLocation> _locations = [];
  List<Product> _products = [];
  bool _loading = true;

  bool get _canTransfer =>
      RoutePermissions.hasPerm(AuthService.currentUser, 'inventory.transfer');
  bool get _canAdjust =>
      RoutePermissions.hasPerm(AuthService.currentUser, 'inventory.adjust');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    _loadData();
  }

  @override
  void didUpdateWidget(covariant StockTransfersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextTab = widget.initialTab.clamp(0, 1);
    if (oldWidget.initialTab != widget.initialTab &&
        _tabController.index != nextTab) {
      _tabController.animateTo(nextTab);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    final db = await DatabaseService.initialize();
    final transfers = await db.getStockTransfers();
    final adjustments = await db.getStockAdjustments();
    final locations = await db.getBusinessLocations();
    final products = await db.getProducts();

    if (mounted) {
      setState(() {
        _transfers = transfers;
        _adjustments = adjustments;
        _locations = locations;
        _products = products;
        _loading = false;
      });
    }
  }

  Widget _fieldLabel(String text, {bool isRequired = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Text(
            text,
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155)),
          ),
          if (isRequired)
            const Text(
              ' *',
              style: TextStyle(
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.bold,
                  fontSize: 12),
            ),
        ],
      ),
    );
  }

  Future<void> _showAddTransferDialog() async {
    final db = await DatabaseService.initialize();
    final nextRef = await db.generateNextTransferRef();

    final refCtrl = TextEditingController(text: nextRef);
    final shippingCtrl = TextEditingController(text: '0.00');
    final noteCtrl = TextEditingController();

    BusinessLocation? fromLoc = _locations.isNotEmpty ? _locations.first : null;
    BusinessLocation? toLoc = _locations.length > 1 ? _locations[1] : fromLoc;
    String status = 'completed';

    Product? selectedProduct = _products.isNotEmpty ? _products.first : null;
    final qtyCtrl = TextEditingController(text: '5');
    final unitPriceCtrl = TextEditingController(
      text: selectedProduct != null
          ? selectedProduct.purchasePrice.toStringAsFixed(2)
          : '10.00',
    );

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final qty = InputValidators.parseAmount(qtyCtrl.text);
          final unitPrice = InputValidators.parseAmount(unitPriceCtrl.text);
          final shipping = InputValidators.parseAmount(shippingCtrl.text);
          final totalGoods = qty * unitPrice;
          final grandTotal = totalGoods + shipping;
          final currency = widget.settings.currencySymbol;

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              width: 560,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x1F000000),
                      blurRadius: 24,
                      offset: Offset(0, 8))
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
                    decoration: const BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: Color(0xFFF1F5F9)))),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.sync_alt_rounded,
                              color: Color(0xFF4F46E5), size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Add Stock Transfer'),
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A))),
                              const SizedBox(height: 2),
                              Text(
                                  PosLocalization.tr(
                                      'Move inventory between branches or warehouses'),
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF64748B))),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              size: 20, color: Color(0xFF94A3B8)),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),

                  // Form
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Reference No', isRequired: true),
                                  TextField(
                                    controller: refCtrl,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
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
                                  _fieldLabel('Transfer Status',
                                      isRequired: true),
                                  SmartMenuDropdown<String>(
                                    value: status,
                                    items: const [
                                      'completed',
                                      'in_transit',
                                      'pending'
                                    ],
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    labelBuilder: (val) =>
                                        PosLocalization.tr(switch (val) {
                                      'completed' =>
                                        'Completed (Immediate Stock Move)',
                                      'in_transit' => 'In Transit',
                                      _ => 'Pending Approval',
                                    }),
                                    onChanged: (val) =>
                                        setDlgState(() => status = val),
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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Transfer From (Source)',
                                      isRequired: true),
                                  SearchableDropdownField<BusinessLocation>(
                                    selectedItem: fromLoc,
                                    items: _locations,
                                    labelBuilder: (loc) => loc.name,
                                    placeholder: 'Select Source...',
                                    searchHint: 'Search location...',
                                    prefixIcon: Icons.location_on_outlined,
                                    height: 40,
                                    onChanged: (val) =>
                                        setDlgState(() => fromLoc = val),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Transfer To (Destination)',
                                      isRequired: true),
                                  SearchableDropdownField<BusinessLocation>(
                                    selectedItem: toLoc,
                                    items: _locations,
                                    labelBuilder: (loc) => loc.name,
                                    placeholder: 'Select Destination...',
                                    searchHint: 'Search location...',
                                    prefixIcon: Icons.location_on_outlined,
                                    height: 40,
                                    onChanged: (val) =>
                                        setDlgState(() => toLoc = val),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Product to Transfer', isRequired: true),
                        SearchableDropdownField<Product>(
                          selectedItem: selectedProduct,
                          items: _products,
                          labelBuilder: (p) =>
                              '${p.name} (Stock: ${p.stockQuantity.toInt()})',
                          subtitleBuilder: (p) => p.sku.isNotEmpty
                              ? 'SKU: ${p.sku}${p.barcode.isNotEmpty ? ' • ${p.barcode}' : ''}'
                              : null,
                          filter: (p, q) =>
                              p.name.toLowerCase().contains(q) ||
                              p.sku.toLowerCase().contains(q) ||
                              p.barcode.toLowerCase().contains(q),
                          placeholder: 'Search & select product...',
                          searchHint: 'Search product by name, SKU, barcode...',
                          prefixIcon: Icons.inventory_2_outlined,
                          height: 40,
                          onChanged: (val) {
                            setDlgState(() {
                              selectedProduct = val;
                              if (val != null) {
                                unitPriceCtrl.text =
                                    val.purchasePrice.toStringAsFixed(2);
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Quantity to Move',
                                      isRequired: true),
                                  TextField(
                                    controller: qtyCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    onChanged: (_) => setDlgState(() {}),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Unit Cost'),
                                  TextField(
                                    controller: unitPriceCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      prefixText: '$currency ',
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    onChanged: (_) => setDlgState(() {}),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Shipping Cost'),
                                  TextField(
                                    controller: shippingCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    style: const TextStyle(fontSize: 13),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      prefixText: '$currency ',
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    onChanged: (_) => setDlgState(() {}),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Transfer Note / Shipment details'),
                        TextField(
                          controller: noteCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'e.g. Sent via internal dispatch courier'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 11),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: Color(0xFFCBD5E1))),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: Color(0xFFE2E8F0))),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFC7D2FE)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  PosLocalization.tr(
                                      'Total Transfer Valuation:'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF4338CA),
                                      fontSize: 13)),
                              Text(
                                  CurrencyFormatter.exact(
                                      (grandTotal).toDouble(),
                                      currency: currency),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17,
                                      color: Color(0xFF312E81))),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Footer
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      borderRadius:
                          BorderRadius.vertical(bottom: Radius.circular(16)),
                      border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF475569),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(PosLocalization.tr('Cancel'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: Text(PosLocalization.tr('Save Stock Transfer'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: () async {
                            if (fromLoc == null ||
                                toLoc == null ||
                                selectedProduct == null ||
                                qty <= 0) {
                              AppToast.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Select valid source, destination, product, and quantity > 0.'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                              return;
                            }
                            if (fromLoc!.id == toLoc!.id) {
                              AppToast.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Source and destination locations must be different!'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                              return;
                            }
                            if (unitPrice < 0 || shipping < 0) {
                              AppToast.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Unit price and shipping charges cannot be negative.'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                              return;
                            }
                            if (!widget.settings.allowOverselling &&
                                selectedProduct!.manageStock &&
                                selectedProduct!.id != null) {
                              final locStocks =
                                  await db.getProductLocationStocks(
                                      selectedProduct!.id!);
                              final srcId = fromLoc!.id ?? 1;
                              final avail = locStocks.containsKey(srcId)
                                  ? locStocks[srcId]!
                                  : (srcId == 1
                                      ? selectedProduct!.stockQuantity
                                      : 0.0);
                              if (qty > avail) {
                                if (!mounted) return;
                                AppToast.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Insufficient stock at ${fromLoc!.name}: available ${avail.toStringAsFixed(2)}, requested ${qty.toStringAsFixed(2)}.'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }
                            }

                            final items = [
                              StockTransferItem(
                                productId: selectedProduct!.id ?? 1,
                                productName: selectedProduct!.name,
                                sku: selectedProduct!.sku,
                                quantity: qty,
                                unitPrice: unitPrice,
                              ),
                            ];

                            final transfer = StockTransfer(
                              refNo: refCtrl.text.trim(),
                              fromLocationId: fromLoc!.id ?? 1,
                              fromLocationName: fromLoc!.name,
                              toLocationId: toLoc!.id ?? 2,
                              toLocationName: toLoc!.name,
                              status: status,
                              shippingCharges: shipping,
                              finalTotal: grandTotal,
                              date: DateFormat('yyyy-MM-dd HH:mm:ss')
                                  .format(DateTime.now()),
                              note: noteCtrl.text.trim(),
                              itemsJson: jsonEncode(
                                  items.map((e) => e.toMap()).toList()),
                            );

                            try {
                              await db.createStockTransfer(transfer);
                              if (ctx.mounted) Navigator.pop(ctx);
                              _loadData();

                              if (mounted) {
                                AppToast.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Stock transfer ${transfer.refNo} saved successfully!'),
                                    backgroundColor: const Color(0xFF10B981),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (mounted) {
                                AppToast.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Failed to save stock transfer: $e'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showAddAdjustmentDialog() async {
    final db = await DatabaseService.initialize();
    final nextRef = await db.generateNextAdjustmentRef();

    final refCtrl = TextEditingController(text: nextRef);
    final reasonCtrl = TextEditingController(text: 'Damaged during handling');
    final recoveredCtrl = TextEditingController(text: '0.00');

    BusinessLocation? location =
        _locations.isNotEmpty ? _locations.first : null;
    String type = 'normal';

    Product? selectedProduct = _products.isNotEmpty ? _products.first : null;
    final qtyCtrl = TextEditingController(text: '2');
    final unitPriceCtrl = TextEditingController(
      text: selectedProduct != null
          ? selectedProduct.purchasePrice.toStringAsFixed(2)
          : '15.00',
    );

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final qty = InputValidators.parseAmount(qtyCtrl.text);
          final unitPrice = InputValidators.parseAmount(unitPriceCtrl.text);
          final recovered = InputValidators.parseAmount(recoveredCtrl.text);
          final totalAmount = qty * unitPrice;
          final currency = widget.settings.currencySymbol;

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              width: 540,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x1F000000),
                      blurRadius: 24,
                      offset: Offset(0, 8))
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
                    decoration: const BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: Color(0xFFF1F5F9)))),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.tune_rounded,
                              color: Color(0xFFDC2626), size: 22),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Add Stock Adjustment'),
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A))),
                              const SizedBox(height: 2),
                              Text(
                                  PosLocalization.tr(
                                      'Deduct damaged, expired, stolen or shrinkage stock'),
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF64748B))),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              size: 20, color: Color(0xFF94A3B8)),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),

                  // Form
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Reference No', isRequired: true),
                                  TextField(
                                    controller: refCtrl,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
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
                                  _fieldLabel('Adjustment Type',
                                      isRequired: true),
                                  SmartMenuDropdown<String>(
                                    value: type,
                                    items: const [
                                      'normal',
                                      'abnormal',
                                      'increase'
                                    ],
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    labelBuilder: (val) =>
                                        PosLocalization.tr(switch (val) {
                                      'abnormal' =>
                                        'Abnormal (Theft, Accident)',
                                      'increase' =>
                                        'Stock Addition / Surplus (+)',
                                      _ => 'Normal (Breakage, Spoiled)',
                                    }),
                                    onChanged: (val) =>
                                        setDlgState(() => type = val),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Business Location', isRequired: true),
                        SearchableDropdownField<BusinessLocation>(
                          selectedItem: location,
                          items: _locations,
                          labelBuilder: (loc) => loc.name,
                          placeholder: 'Select Location...',
                          searchHint: 'Search location...',
                          prefixIcon: Icons.location_on_outlined,
                          height: 40,
                          onChanged: (val) => setDlgState(() => location = val),
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Product to Adjust / Shrink',
                            isRequired: true),
                        SearchableDropdownField<Product>(
                          selectedItem: selectedProduct,
                          items: _products,
                          labelBuilder: (p) =>
                              '${p.name} (Stock: ${p.stockQuantity.toInt()})',
                          subtitleBuilder: (p) => p.sku.isNotEmpty
                              ? 'SKU: ${p.sku}${p.barcode.isNotEmpty ? ' • ${p.barcode}' : ''}'
                              : null,
                          filter: (p, q) =>
                              p.name.toLowerCase().contains(q) ||
                              p.sku.toLowerCase().contains(q) ||
                              p.barcode.toLowerCase().contains(q),
                          placeholder: 'Search & select product...',
                          searchHint: 'Search product by name, SKU, barcode...',
                          prefixIcon: Icons.inventory_2_outlined,
                          height: 40,
                          onChanged: (val) {
                            setDlgState(() {
                              selectedProduct = val;
                              if (val != null) {
                                unitPriceCtrl.text =
                                    val.purchasePrice.toStringAsFixed(2);
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Qty to Deduct',
                                      isRequired: true),
                                  TextField(
                                    controller: qtyCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    onChanged: (_) => setDlgState(() {}),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Unit Cost'),
                                  TextField(
                                    controller: unitPriceCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      prefixText: '$currency ',
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    onChanged: (_) => setDlgState(() {}),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldLabel('Recovered Value'),
                                  TextField(
                                    controller: recoveredCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    style: const TextStyle(fontSize: 13),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      prefixText: '$currency ',
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 11),
                                      filled: true,
                                      fillColor: const Color(0xFFF8FAFC),
                                      border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFCBD5E1))),
                                      enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          borderSide: const BorderSide(
                                              color: Color(0xFFE2E8F0))),
                                    ),
                                    onChanged: (_) => setDlgState(() {}),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _fieldLabel('Reason for Adjustment'),
                        TextField(
                          controller: reasonCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'e.g. Broken in storage or expired'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 11),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: Color(0xFFCBD5E1))),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: Color(0xFFE2E8F0))),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(PosLocalization.tr('Total Value Deducted:'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF991B1B),
                                      fontSize: 13)),
                              Text(
                                  CurrencyFormatter.exact(
                                      (totalAmount).toDouble(),
                                      currency: currency),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17,
                                      color: Color(0xFFDC2626))),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Footer
                  Container(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      borderRadius:
                          BorderRadius.vertical(bottom: Radius.circular(16)),
                      border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF475569),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(PosLocalization.tr('Cancel'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: Text(PosLocalization.tr('Record Adjustment'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: () async {
                            if (location == null ||
                                selectedProduct == null ||
                                qty <= 0) {
                              return;
                            }
                            if (unitPrice < 0 || recovered < 0) {
                              if (ctx.mounted) {
                                AppToast.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        'Unit cost and recovered amount cannot be negative.'),
                                    backgroundColor: Colors.orange,
                                  ),
                                );
                              }
                              return;
                            }

                            final items = [
                              StockAdjustmentItem(
                                productId: selectedProduct!.id ?? 1,
                                productName: selectedProduct!.name,
                                sku: selectedProduct!.sku,
                                quantity: qty,
                                unitPrice: unitPrice,
                              ),
                            ];

                            final adjustment = StockAdjustment(
                              refNo: refCtrl.text.trim(),
                              locationId: location!.id ?? 1,
                              locationName: location!.name,
                              adjustmentType: type,
                              totalAmount: totalAmount,
                              recoveredAmount: recovered,
                              reason: reasonCtrl.text.trim(),
                              date: DateFormat('yyyy-MM-dd HH:mm:ss')
                                  .format(DateTime.now()),
                              itemsJson: jsonEncode(
                                  items.map((e) => e.toMap()).toList()),
                            );

                            try {
                              await db.createStockAdjustment(adjustment);
                              if (ctx.mounted) Navigator.pop(ctx);
                              _loadData();

                              if (mounted) {
                                AppToast.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Stock adjustment ${adjustment.refNo} recorded and deducted from stock!'),
                                    backgroundColor: const Color(0xFF10B981),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (mounted) {
                                AppToast.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                        'Failed to record stock adjustment: $e'),
                                    backgroundColor: const Color(0xFFDC2626),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _deleteTransfer(StockTransfer transfer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(PosLocalization.tr('Delete Stock Transfer?')),
        content: Text(
            'Are you sure you want to remove transfer ${transfer.refNo}?\n\nIf stock was deducted (In Transit or Completed), it will be automatically restored back to the source inventory.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(PosLocalization.tr('Cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(PosLocalization.tr('Delete')),
          ),
        ],
      ),
    );

    if (confirmed == true && transfer.id != null) {
      final db = await DatabaseService.initialize();
      await db.deleteStockTransfer(transfer.id!);
      _loadData();
    }
  }

  Future<void> _showUpdateTransferStatusDialog(StockTransfer transfer) async {
    String selectedStatus = transfer.status.toLowerCase();

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.sync_alt_rounded,
                      color: Color(0xFF4F46E5), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PosLocalization.tr('Update Transfer Status'),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      Text(
                          '${transfer.refNo} (${transfer.fromLocationName} -> ${transfer.toLocationName})',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 3-Stage Workflow Progress Stepper
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 12, horizontal: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildWorkflowStep(
                          '1. Request',
                          Icons.inventory_2_outlined,
                          selectedStatus == 'pending' ||
                              selectedStatus == 'in_transit' ||
                              selectedStatus == 'completed',
                          selectedStatus == 'pending',
                        ),
                        const Icon(Icons.arrow_forward_rounded,
                            size: 14, color: Color(0xFF94A3B8)),
                        _buildWorkflowStep(
                          '2. In-Transit',
                          Icons.local_shipping_outlined,
                          selectedStatus == 'in_transit' ||
                              selectedStatus == 'completed',
                          selectedStatus == 'in_transit',
                        ),
                        const Icon(Icons.arrow_forward_rounded,
                            size: 14, color: Color(0xFF94A3B8)),
                        _buildWorkflowStep(
                          '3. Received',
                          Icons.task_alt_rounded,
                          selectedStatus == 'completed',
                          selectedStatus == 'completed',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(PosLocalization.tr('Select New Status:'),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  SmartMenuDropdown<String>(
                    value: selectedStatus,
                    items: const ['completed', 'in_transit', 'pending'],
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    labelBuilder: (val) => PosLocalization.tr(switch (val) {
                      'completed' => 'Completed (Delivered & Verified)',
                      'in_transit' => 'In Transit (Dispatched from Source)',
                      _ => 'Pending (Awaiting Dispatch)',
                    }),
                    selectedBuilder: (ctx, val) => _transferStatusRow(val),
                    itemBuilder: (ctx, val, _) => _transferStatusRow(val),
                    onChanged: (val) => setDlgState(() => selectedStatus = val),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: selectedStatus == 'completed'
                          ? const Color(0xFFECFDF5)
                          : selectedStatus == 'in_transit'
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selectedStatus == 'completed'
                            ? const Color(0xFFA7F3D0)
                            : selectedStatus == 'in_transit'
                                ? const Color(0xFFBFDBFE)
                                : const Color(0xFFFDE68A),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: selectedStatus == 'completed'
                              ? const Color(0xFF047857)
                              : selectedStatus == 'in_transit'
                                  ? const Color(0xFF1D4ED8)
                                  : const Color(0xFFB45309),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedStatus == 'completed'
                                ? 'Status "Completed" confirms delivery at the destination branch.'
                                : selectedStatus == 'in_transit'
                                    ? 'Status "In Transit" indicates stock has left the source warehouse and is on the road.'
                                    : 'Status "Pending" holds the order without decrementing source stock.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: selectedStatus == 'completed'
                                  ? const Color(0xFF065F46)
                                  : selectedStatus == 'in_transit'
                                      ? const Color(0xFF1E40AF)
                                      : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(PosLocalization.tr('Cancel')),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: Text(PosLocalization.tr('Update Status')),
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          );
        },
      ),
    );

    if (updated == true &&
        selectedStatus != transfer.status.toLowerCase() &&
        transfer.id != null) {
      final db = await DatabaseService.initialize();
      final success =
          await db.updateStockTransferStatus(transfer.id!, selectedStatus);
      if (success) {
        _loadData();
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Transfer ${transfer.refNo} updated to ${selectedStatus.toUpperCase()}!'),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      }
    }
  }

  Future<void> _deleteAdjustment(StockAdjustment adjustment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(PosLocalization.tr('Delete Stock Adjustment?')),
        content: Text(
            'Are you sure you want to remove adjustment ${adjustment.refNo}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(PosLocalization.tr('Cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(PosLocalization.tr('Delete')),
          ),
        ],
      ),
    );

    if (confirmed == true && adjustment.id != null) {
      try {
        final db = await DatabaseService.initialize();
        await db.deleteStockAdjustment(adjustment.id!);
        _loadData();
      } catch (e) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to delete adjustment: $e'),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final headerBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 660),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PosLocalization.tr('Stock Transfers & Adjustments'),
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                          PosLocalization.tr(
                              'Transfer stock between branches, warehouses, or record inventory shrinkage/damage.'),
                          style: TextStyle(fontSize: 13, color: textSecondary)),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (_canTransfer)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.sync_alt_rounded, size: 18),
                        label: Text(PosLocalization.tr('Add Transfer'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: _showAddTransferDialog,
                      ),
                    if (_canAdjust)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        label: Text(PosLocalization.tr('Add Adjustment'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: _showAddAdjustmentDialog,
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            TabBar(
              controller: _tabController,
              labelColor: const Color(0xFF4F46E5),
              unselectedLabelColor: textSecondary,
              indicatorColor: const Color(0xFF4F46E5),
              indicatorWeight: 3,
              tabs: [
                Tab(
                    icon: const Icon(Icons.local_shipping_outlined),
                    text: PosLocalization.tr('Stock Transfers',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.balance_outlined),
                    text: PosLocalization.tr('Stock Adjustments',
                        settings: widget.settings)),
              ],
            ),
            const SizedBox(height: 16),
            _loading
                ? const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()))
                : SizedBox(
                    height: 520,
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        // Tab 1: Transfers Table
                        Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderColor),
                          ),
                          child: _transfers.isEmpty
                              ? Center(
                                  child: Text(PosLocalization.tr(
                                      'No stock transfers recorded yet.')))
                              : SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    headingRowColor:
                                        WidgetStateProperty.all(headerBg),
                                    columns: [
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Date'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr(
                                                  'Reference No'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr(
                                                  'From Location'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('To Location'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Status'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Shipping'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr(
                                                  'Total Amount'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Action'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                    ],
                                    rows: _transfers.map((t) {
                                      final isCompleted =
                                          t.status == 'completed';
                                      return DataRow(cells: [
                                        DataCell(Text(t.date.split(' ').first)),
                                        DataCell(Text(t.refNo,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF004EEB)))),
                                        DataCell(Text(t.fromLocationName)),
                                        DataCell(Text(t.toLocationName)),
                                        DataCell(
                                          InkWell(
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            onTap: () =>
                                                _showUpdateTransferStatusDialog(
                                                    t),
                                            child: Tooltip(
                                              message: PosLocalization.trParams(
                                                'Click to change status ({status})',
                                                {
                                                  'status': PosLocalization.tr(
                                                      t.status.toUpperCase())
                                                },
                                              ),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: isCompleted
                                                      ? const Color(0xFFDCFCE7)
                                                      : t.status == 'in_transit'
                                                          ? const Color(
                                                              0xFFDBEAFE)
                                                          : const Color(
                                                              0xFFFEF3C7),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      t.status.toUpperCase(),
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: isCompleted
                                                            ? const Color(
                                                                0xFF16A34A)
                                                            : t.status ==
                                                                    'in_transit'
                                                                ? const Color(
                                                                    0xFF2563EB)
                                                                : const Color(
                                                                    0xFFD97706),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Icon(
                                                      Icons
                                                          .arrow_drop_down_rounded,
                                                      size: 14,
                                                      color: isCompleted
                                                          ? const Color(
                                                              0xFF16A34A)
                                                          : t.status ==
                                                                  'in_transit'
                                                              ? const Color(
                                                                  0xFF2563EB)
                                                              : const Color(
                                                                  0xFFD97706),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        DataCell(Text(CurrencyFormatter.exact(
                                            (t.shippingCharges).toDouble(),
                                            currency: currency))),
                                        DataCell(Text(
                                            CurrencyFormatter.exact(
                                                (t.finalTotal).toDouble(),
                                                currency: currency),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold))),
                                        DataCell(
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (t.status == 'pending' &&
                                                  t.id != null)
                                                IconButton(
                                                  icon: const Icon(
                                                      Icons
                                                          .local_shipping_rounded,
                                                      size: 20,
                                                      color: Color(0xFF3B82F6)),
                                                  tooltip: PosLocalization.tr(
                                                      'Approve & Dispatch Stock (Move to In-Transit)'),
                                                  onPressed: () async {
                                                    try {
                                                      final db =
                                                          await DatabaseService
                                                              .initialize();
                                                      await db
                                                          .updateStockTransferStatus(
                                                              t.id!,
                                                              'in_transit');
                                                      _loadData();
                                                      if (context.mounted) {
                                                        AppToast.of(context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                                'Transfer ${t.refNo} dispatched! Stock deducted from ${t.fromLocationName} and moved In-Transit.'),
                                                            backgroundColor:
                                                                const Color(
                                                                    0xFF3B82F6),
                                                          ),
                                                        );
                                                      }
                                                    } catch (e) {
                                                      if (context.mounted) {
                                                        AppToast.of(context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                                'Dispatch failed: $e'),
                                                            backgroundColor:
                                                                const Color(
                                                                    0xFFDC2626),
                                                          ),
                                                        );
                                                      }
                                                    }
                                                  },
                                                ),
                                              if (t.status == 'in_transit' &&
                                                  t.id != null)
                                                IconButton(
                                                  icon: const Icon(
                                                      Icons
                                                          .check_circle_rounded,
                                                      size: 20,
                                                      color: Color(0xFF10B981)),
                                                  tooltip: PosLocalization.tr(
                                                      'Verify & Receive Stock at Destination'),
                                                  onPressed: () async {
                                                    try {
                                                      final db =
                                                          await DatabaseService
                                                              .initialize();
                                                      await db
                                                          .updateStockTransferStatus(
                                                              t.id!,
                                                              'completed');
                                                      _loadData();
                                                      if (context.mounted) {
                                                        AppToast.of(context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                                'Transfer ${t.refNo} verified and received! Stock credited to ${t.toLocationName}.'),
                                                            backgroundColor:
                                                                const Color(
                                                                    0xFF10B981),
                                                          ),
                                                        );
                                                      }
                                                    } catch (e) {
                                                      if (context.mounted) {
                                                        AppToast.of(context)
                                                            .showSnackBar(
                                                          SnackBar(
                                                            content: Text(
                                                                'Receive failed: $e'),
                                                            backgroundColor:
                                                                const Color(
                                                                    0xFFDC2626),
                                                          ),
                                                        );
                                                      }
                                                    }
                                                  },
                                                ),
                                              if (_canTransfer) ...[
                                                IconButton(
                                                  icon: const Icon(
                                                      Icons.edit_note_rounded,
                                                      size: 20,
                                                      color: Color(0xFF4F46E5)),
                                                  onPressed: () =>
                                                      _showUpdateTransferStatusDialog(
                                                          t),
                                                  tooltip: PosLocalization.tr(
                                                      'Update Status (Pending / In Transit / Completed)'),
                                                ),
                                                IconButton(
                                                  icon: const Icon(
                                                      Icons.delete_outline,
                                                      size: 18,
                                                      color: Colors.red),
                                                  onPressed: () =>
                                                      _deleteTransfer(t),
                                                  tooltip: PosLocalization.tr(
                                                      'Delete Transfer'),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ]);
                                    }).toList(),
                                  ),
                                ),
                        ),

                        // Tab 2: Adjustments Table
                        Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderColor),
                          ),
                          child: _adjustments.isEmpty
                              ? Center(
                                  child: Text(PosLocalization.tr(
                                      'No stock adjustments recorded yet.')))
                              : SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    headingRowColor:
                                        WidgetStateProperty.all(headerBg),
                                    columns: [
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Date'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr(
                                                  'Reference No'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Location'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Type'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr(
                                                  'Total Amount'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr(
                                                  'Recovered Amount'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Reason'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                      DataColumn(
                                          label: Text(
                                              PosLocalization.tr('Action'),
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.bold))),
                                    ],
                                    rows: _adjustments.map((a) {
                                      final isNormal =
                                          a.adjustmentType == 'normal';
                                      return DataRow(cells: [
                                        DataCell(Text(a.date.split(' ').first)),
                                        DataCell(Text(a.refNo,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF004EEB)))),
                                        DataCell(Text(a.locationName)),
                                        DataCell(
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: isNormal
                                                  ? const Color(0xFFE0F2FE)
                                                  : const Color(0xFFFEE2E2),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              a.adjustmentType.toUpperCase(),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isNormal
                                                    ? const Color(0xFF0369A1)
                                                    : const Color(0xFFDC2626),
                                              ),
                                            ),
                                          ),
                                        ),
                                        DataCell(Text(
                                            CurrencyFormatter.exact(
                                                (a.totalAmount).toDouble(),
                                                currency: currency),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Colors.red))),
                                        DataCell(Text(
                                            CurrencyFormatter.exact(
                                                (a.recoveredAmount).toDouble(),
                                                currency: currency),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Colors.green))),
                                        DataCell(Text(a.reason)),
                                        DataCell(
                                          _canAdjust
                                              ? IconButton(
                                                  icon: const Icon(
                                                      Icons.delete_outline,
                                                      size: 18,
                                                      color: Colors.red),
                                                  onPressed: () =>
                                                      _deleteAdjustment(a),
                                                  tooltip: PosLocalization.tr(
                                                      'Delete Adjustment'),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ]);
                                    }).toList(),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkflowStep(
      String label, IconData icon, bool isPassed, bool isActive) {
    final color = isActive
        ? const Color(0xFF4F46E5)
        : isPassed
            ? const Color(0xFF10B981)
            : const Color(0xFF94A3B8);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight:
                isActive || isPassed ? FontWeight.bold : FontWeight.normal,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _transferStatusRow(String status) {
    final (icon, color, label) = switch (status) {
      'completed' => (
          Icons.check_circle_rounded,
          const Color(0xFF10B981),
          'Completed (Delivered & Verified)'
        ),
      'in_transit' => (
          Icons.local_shipping_rounded,
          const Color(0xFF3B82F6),
          'In Transit (Dispatched from Source)'
        ),
      _ => (
          Icons.hourglass_bottom_rounded,
          const Color(0xFFD97706),
          'Pending (Awaiting Dispatch)'
        ),
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            PosLocalization.tr(label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
