import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/print_service.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';
import '../../widgets/universal_print_preview_dialog.dart';

class _DemandDraftItem {
  final Product product;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;

  _DemandDraftItem({
    required this.product,
    required double defaultQty,
    String initialCostText = '',
  })  : qtyCtrl = TextEditingController(
          text: defaultQty == defaultQty.roundToDouble()
              ? defaultQty.toStringAsFixed(0)
              : defaultQty.toStringAsFixed(2),
        ),
        costCtrl = TextEditingController(text: initialCostText);

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
  }
}

/// Interactive Stock Demand & Reorder Builder allowing Admin/Procurement
/// to set custom demand quantities, leave upcoming supplier rates blank (TBD),
/// or enter agreed advance unit costs before previewing and printing.
class DemandListEditorDialog extends StatefulWidget {
  final BusinessSettings settings;
  final List<Product> initialProducts;

  const DemandListEditorDialog({
    super.key,
    required this.settings,
    this.initialProducts = const [],
  });

  @override
  State<DemandListEditorDialog> createState() => _DemandListEditorDialogState();
}

class _DemandListEditorDialogState extends State<DemandListEditorDialog> {
  final List<_DemandDraftItem> _drafts = [];
  List<Product> _catalog = [];
  final TextEditingController _supplierCtrl = TextEditingController();
  bool _prefillLastCost = false;

  bool get _canViewCost =>
      AuthService.currentUser?.hasPermission('report.view_cost_price') ?? true;

  @override
  void initState() {
    super.initState();
    for (final p in widget.initialProducts) {
      _addProduct(p, notify: false);
    }
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    final db = await DatabaseService.initialize();
    final list = await db.getProducts();
    if (mounted) {
      setState(() => _catalog = list);
    }
  }

  @override
  void dispose() {
    _supplierCtrl.dispose();
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  void _addProduct(Product p, {bool notify = true}) {
    if (_drafts.any((d) => d.product.id != null && d.product.id == p.id)) {
      return;
    }
    final alertQty = p.alertQuantity > 0 ? p.alertQuantity : 5.0;
    final defaultQty = ((alertQty * 2) - p.stockQuantity).clamp(1.0, 99999.0);
    final initialCost =
        (_prefillLastCost && _canViewCost && p.purchasePrice > 0)
            ? p.purchasePrice.toStringAsFixed(2)
            : '';
    _drafts.add(
      _DemandDraftItem(
        product: p,
        defaultQty: defaultQty,
        initialCostText: initialCost,
      ),
    );
    if (notify && mounted) setState(() {});
  }

  void _applyCostMode(bool useLastCost) {
    setState(() {
      _prefillLastCost = useLastCost;
      for (final d in _drafts) {
        if (useLastCost && _canViewCost && d.product.purchasePrice > 0) {
          d.costCtrl.text = d.product.purchasePrice.toStringAsFixed(2);
        } else {
          d.costCtrl.clear();
        }
      }
    });
  }

  void _openPrintPreview() {
    final activeProducts = <Product>[];
    final qtyOverrides = <int, double>{};
    final costOverrides = <int, double?>{};

    for (final d in _drafts) {
      final qty = InputValidators.parseAmount(d.qtyCtrl.text);
      if (qty <= 0 || !qty.isFinite) continue;
      final pid = d.product.id;
      if (pid == null) continue;
      activeProducts.add(d.product);
      qtyOverrides[pid] = qty;
      final parsedCost = d.costCtrl.text.trim().isEmpty
          ? null
          : InputValidators.parseAmount(d.costCtrl.text);
      costOverrides[pid] =
          (parsedCost != null && parsedCost.isFinite && parsedCost > 0)
              ? parsedCost
              : null;
    }

    if (activeProducts.isEmpty) return;

    final html = PrintService.generateDemandReorderSheetHtml(
      products: activeProducts,
      settings: widget.settings,
      demandQtyOverrides: qtyOverrides,
      upcomingCostOverrides: costOverrides,
      supplierName: _supplierCtrl.text.trim(),
    );

    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: PosLocalization.tr('Stock Reorder & Demand Sheet',
            settings: widget.settings),
        htmlContent: html,
        defaultPaperSize: 'a4',
        settings: widget.settings,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cur = widget.settings.currencySymbol;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    double totalUnits = 0.0;
    double totalQuotedBudget = 0.0;
    int quotedItems = 0;
    int activeItems = 0;

    for (final d in _drafts) {
      final q = InputValidators.parseAmount(d.qtyCtrl.text);
      if (q > 0 && q.isFinite) {
        activeItems++;
        totalUnits += q;
        if (d.costCtrl.text.trim().isNotEmpty) {
          final c = InputValidators.parseAmount(d.costCtrl.text);
          if (c > 0 && c.isFinite) {
            totalQuotedBudget += q * c;
            quotedItems++;
          }
        }
      }
    }

    return Dialog(
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960, maxHeight: 740),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.playlist_add_check_rounded,
                        color: Color(0xFFEA580C), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr(
                              'Customize Demand List & Supplier Rates',
                              settings: widget.settings),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          'Set custom Demand Qty per item. Leave Upcoming Unit Cost blank for Supplier Quote (TBD) or enter an advance agreed rate.',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: PosLocalization.tr('Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Controls: Add Product, Supplier Name, Cost Mode
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: Autocomplete<Product>(
                      displayStringForOption: (p) => '${p.name} (${p.sku})',
                      optionsBuilder: (val) {
                        final q = val.text.trim().toLowerCase();
                        if (q.isEmpty) return const Iterable<Product>.empty();
                        return _catalog.where((p) =>
                            p.name.toLowerCase().contains(q) ||
                            p.sku.toLowerCase().contains(q) ||
                            p.barcode.toLowerCase().contains(q));
                      },
                      onSelected: (p) => _addProduct(p),
                      fieldViewBuilder: (ctx, ctrl, focus, onSub) => TextField(
                        controller: ctrl,
                        focusNode: focus,
                        style: TextStyle(fontSize: 12.5, color: textPrimary),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: PosLocalization.tr(
                              'Add extra product to demand...'),
                          prefixIcon:
                              const Icon(Icons.add_box_outlined, size: 17),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _supplierCtrl,
                      style: TextStyle(fontSize: 12.5, color: textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText:
                            PosLocalization.tr('Supplier / Party (Optional)'),
                        hintText: PosLocalization.tr('e.g. Longi Distributor'),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 9),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: Text(
                        PosLocalization.tr('Supplier Quote Pending (TBD)'),
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600)),
                    selected: !_prefillLastCost,
                    onSelected: (_) => _applyCostMode(false),
                  ),
                  if (_canViewCost)
                    ChoiceChip(
                      label: Text(
                          PosLocalization.tr('Pre-fill Last Purchase Cost'),
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w600)),
                      selected: _prefillLastCost,
                      onSelected: (_) => _applyCostMode(true),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Table
              Expanded(
                child: _drafts.isEmpty
                    ? Center(
                        child: Text(
                          PosLocalization.tr(
                              'No products in demand queue. Search above to add items.'),
                          style: TextStyle(color: textSecondary, fontSize: 13),
                        ),
                      )
                    : Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: borderCol),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: SingleChildScrollView(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowHeight: 38,
                              dataRowMinHeight: 52,
                              dataRowMaxHeight: 60,
                              columnSpacing: 18,
                              columns: [
                                DataColumn(
                                    label: Text(PosLocalization.tr('Product'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('Stock Status'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                                DataColumn(
                                    numeric: true,
                                    label: Text(PosLocalization.tr('Min Alert'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('Demand Qty *'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr(
                                            'Upcoming Unit Cost'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                                DataColumn(
                                    numeric: true,
                                    label: Text(
                                        PosLocalization.tr('Est. Total'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                                const DataColumn(
                                    label: Text('',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12))),
                              ],
                              rows: _drafts.asMap().entries.map((entry) {
                                final idx = entry.key;
                                final d = entry.value;
                                final p = d.product;
                                final isOut = p.stockQuantity <= 0;
                                final stockLabel = isOut
                                    ? 'OUT OF STOCK'
                                    : '${p.stockQuantity == p.stockQuantity.roundToDouble() ? p.stockQuantity.toStringAsFixed(0) : p.stockQuantity.toStringAsFixed(2)} ${p.unit}';
                                final q =
                                    InputValidators.parseAmount(d.qtyCtrl.text);
                                final c = d.costCtrl.text.trim().isEmpty
                                    ? 0.0
                                    : InputValidators.parseAmount(
                                        d.costCtrl.text);
                                final lineTotal =
                                    (q > 0 && c > 0) ? q * c : 0.0;

                                return DataRow(cells: [
                                  DataCell(
                                    SizedBox(
                                      width: 205,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(p.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12.5,
                                                  color: textPrimary)),
                                          Text(
                                              p.sku.isNotEmpty
                                                  ? p.sku
                                                  : p.barcode,
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: textSecondary)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isOut
                                            ? const Color(0xFFEF4444)
                                                .withValues(alpha: 0.14)
                                            : const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: isOut
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFD97706),
                                        ),
                                      ),
                                      child: Text(
                                        stockLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: isOut
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(Text(
                                    (p.alertQuantity > 0
                                            ? p.alertQuantity
                                            : 5.0)
                                        .toStringAsFixed(0),
                                    style: const TextStyle(fontSize: 12),
                                  )),
                                  DataCell(
                                    SizedBox(
                                      width: 95,
                                      height: 36,
                                      child: TextField(
                                        controller: d.qtyCtrl,
                                        keyboardType: TextInputType.number,
                                        inputFormatters:
                                            InputValidators.decimalFormatters,
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: textPrimary),
                                        onChanged: (_) => setState(() {}),
                                        decoration: InputDecoration(
                                          isDense: true,
                                          suffixText: p.unit,
                                          suffixStyle: TextStyle(
                                              fontSize: 10,
                                              color: textSecondary),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 8),
                                          border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6)),
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    SizedBox(
                                      width: 130,
                                      height: 36,
                                      child: TextField(
                                        controller: d.costCtrl,
                                        keyboardType: TextInputType.number,
                                        inputFormatters:
                                            InputValidators.decimalFormatters,
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: textPrimary),
                                        onChanged: (_) => setState(() {}),
                                        decoration: InputDecoration(
                                          isDense: true,
                                          hintText: 'Quote TBD',
                                          hintStyle: TextStyle(
                                              fontSize: 11.5,
                                              color: textSecondary),
                                          prefixText: '$cur ',
                                          prefixStyle: TextStyle(
                                              fontSize: 11,
                                              color: textSecondary),
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 8),
                                          border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6)),
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(Text(
                                    lineTotal > 0
                                        ? CurrencyFormatter.exact(lineTotal,
                                            currency: cur)
                                        : 'TBD',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: lineTotal > 0
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: lineTotal > 0
                                          ? textPrimary
                                          : textSecondary,
                                    ),
                                  )),
                                  DataCell(
                                    IconButton(
                                      tooltip:
                                          PosLocalization.tr('Remove item'),
                                      icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 18,
                                          color: Color(0xFFEF4444)),
                                      onPressed: () {
                                        setState(() {
                                          final removed = _drafts.removeAt(idx);
                                          removed.dispose();
                                        });
                                      },
                                    ),
                                  ),
                                ]);
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 14),

              // Footer totals & actions
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Text(
                    PosLocalization.trParams(
                      'Active Items: {items} • Total Units: {units} • Budget: {budget}',
                      {
                        'items': '$activeItems',
                        'units': totalUnits == totalUnits.roundToDouble()
                            ? totalUnits.toStringAsFixed(0)
                            : totalUnits.toStringAsFixed(2),
                        'budget': quotedItems == 0
                            ? PosLocalization.tr('Pending Supplier Quote',
                                settings: widget.settings)
                            : CurrencyFormatter.exact(totalQuotedBudget,
                                currency: cur),
                      },
                      settings: widget.settings,
                    ),
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: textPrimary),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(PosLocalization.tr('Cancel',
                            settings: widget.settings)),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 12),
                        ),
                        onPressed: activeItems == 0 ? null : _openPrintPreview,
                        icon: const Icon(Icons.print_rounded, size: 17),
                        label: Text(
                          PosLocalization.tr('Preview & Print Demand Sheet',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
