import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

class PurchaseReturnScreen extends StatefulWidget {
  final BusinessSettings settings;
  final Purchase? initialPurchase;
  final VoidCallback? onBack;

  const PurchaseReturnScreen({
    super.key,
    required this.settings,
    this.initialPurchase,
    this.onBack,
  });

  @override
  State<PurchaseReturnScreen> createState() => _PurchaseReturnScreenState();
}

class _PurchaseReturnLine {
  final int productId;
  final int? variationId;
  final String? variationName;
  final String productName;
  final String sku;
  final String batchNumber;
  final double purchasedQty;
  final double unitMultiplier;
  final String unitName;
  final double unitCost;
  double returnQty;
  final TextEditingController qtyCtrl;

  _PurchaseReturnLine({
    required this.productId,
    this.variationId,
    this.variationName,
    required this.productName,
    required this.sku,
    this.batchNumber = '',
    required this.purchasedQty,
    this.unitMultiplier = 1.0,
    this.unitName = 'Pc',
    required this.unitCost,
    this.returnQty = 0.0,
  }) : qtyCtrl = TextEditingController(
          text: returnQty > 0
              ? (returnQty % 1 == 0
                  ? returnQty.toInt().toString()
                  : returnQty.toStringAsFixed(2))
              : '0',
        );

  double get subtotal =>
      double.parse((returnQty * unitCost).toStringAsFixed(2));

  void dispose() => qtyCtrl.dispose();
}

class _PurchaseReturnScreenState extends State<PurchaseReturnScreen> {
  final ScrollController _hScrollController = ScrollController();
  List<PurchaseReturn> _returns = [];
  List<Contact> _suppliers = [];
  List<Product> _products = [];
  bool _loading = true;
  String _search = '';

  // Direct Parent Purchase Return state (UltimatePOS full-page mode)
  final List<_PurchaseReturnLine> _parentLines = [];
  final TextEditingController _parentReasonCtrl =
      TextEditingController(text: 'Supplier Return / Defective Goods');
  final TextEditingController _parentRepCtrl = TextEditingController();
  String _parentRefundMethod = 'credit_note';
  String _nextReturnRef = '';
  bool _isSubmittingParent = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hScrollController.dispose();
    _parentReasonCtrl.dispose();
    _parentRepCtrl.dispose();
    for (final l in _parentLines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final db = await DatabaseService.initialize();
    final rets = await db.getPurchaseReturns();
    final supps = await db.getContacts(type: 'supplier');
    final prods = await db.getProducts();
    final nextRef = await db.generateNextPurchaseReturnRef();

    if (widget.initialPurchase != null && _parentLines.isEmpty) {
      final rawItems = widget.initialPurchase!.getItems();
      for (final raw in rawItems) {
        final pid = (raw['product_id'] as num?)?.toInt() ?? 0;
        final vid = (raw['variation_id'] as num?)?.toInt();
        final qty = (raw['quantity'] as num?)?.toDouble() ?? 0.0;
        final mult = (raw['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
        final cost = (raw['purchase_price'] as num?)?.toDouble() ??
            (raw['unit_cost'] as num?)?.toDouble() ??
            0.0;
        if (qty <= 0) continue;
        _parentLines.add(_PurchaseReturnLine(
          productId: pid,
          variationId: vid,
          variationName: raw['variation_name']?.toString(),
          productName: raw['product_name']?.toString() ?? 'Product',
          sku: raw['sku']?.toString() ?? '',
          batchNumber: raw['batch_number']?.toString() ?? '',
          purchasedQty: qty,
          unitMultiplier: mult > 0 ? mult : 1.0,
          unitName: raw['unit_name']?.toString().isNotEmpty == true
              ? raw['unit_name'].toString()
              : 'Pc',
          unitCost: cost,
          returnQty: 0.0,
        ));
      }
    }

    if (mounted) {
      setState(() {
        _returns = rets;
        _suppliers = supps;
        _products = prods;
        _nextReturnRef = nextRef;
        _loading = false;
      });
    }
  }

  Future<void> _submitParentPurchaseReturn() async {
    final parent = widget.initialPurchase;
    if (parent == null || _isSubmittingParent) return;
    final itemsToReturn = <PurchaseReturnItem>[];
    for (final l in _parentLines) {
      if (l.returnQty <= 0) continue;
      if (l.returnQty > l.purchasedQty + 0.0001) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Return quantity for "${l.productName}" cannot exceed purchased quantity (${l.purchasedQty}).'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
        return;
      }
      itemsToReturn.add(PurchaseReturnItem(
        returnId: 0,
        productId: l.productId,
        variationId: l.variationId,
        variationName: l.variationName,
        productName: l.productName,
        sku: l.sku,
        batchNumber: l.batchNumber,
        quantity: l.returnQty,
        unitMultiplier: l.unitMultiplier,
        unitPrice: l.unitCost,
        subtotal: l.subtotal,
      ));
    }
    if (itemsToReturn.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Please enter Return Quantity (> 0) for at least one item.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isSubmittingParent = true);
    try {
      final db = await DatabaseService.initialize();
      final total = itemsToReturn.fold<double>(0.0, (s, i) => s + i.subtotal);
      final pr = PurchaseReturn(
        returnNo: _nextReturnRef.isNotEmpty
            ? _nextReturnRef
            : await db.generateNextPurchaseReturnRef(),
        purchaseId: parent.id,
        purchaseRef: parent.refNo,
        supplierId: parent.supplierId,
        supplierName: parent.supplierName,
        totalAmount: double.parse(total.toStringAsFixed(2)),
        refundAmount: double.parse(total.toStringAsFixed(2)),
        refundMethod: _parentRefundMethod,
        status: 'completed',
        date: DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
        reason: _parentReasonCtrl.text.trim(),
        note: _parentReasonCtrl.text.trim(),
        representativeName: _parentRepCtrl.text.trim(),
        items: itemsToReturn,
      );
      await db.addPurchaseReturn(pr);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Purchase Return ${pr.returnNo} saved! Stock deducted & supplier ledger updated.',
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
        if (widget.onBack != null) {
          widget.onBack!();
        } else {
          Navigator.of(context).maybePop();
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Purchase Return failed: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingParent = false);
    }
  }

  Future<void> _openAddReturnDialog() async {
    final db = await DatabaseService.initialize();
    final nextRef = await db.generateNextPurchaseReturnRef();
    if (!mounted) return;

    final purchaseRefCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '5');
    final priceCtrl = TextEditingController(text: '100.00');
    final reasonCtrl =
        TextEditingController(text: 'Near Expiry / Distributor Return');
    final repCtrl = TextEditingController();
    String refundMethod = 'credit_note';
    bool isSubmitting = false;

    Contact? selectedSupplier = _suppliers.isNotEmpty ? _suppliers.first : null;
    Product? selectedProduct = _products.isNotEmpty ? _products.first : null;

    if (selectedProduct != null) {
      priceCtrl.text = selectedProduct.purchasePrice.toStringAsFixed(2);
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final qty = InputValidators.parseAmount(qtyCtrl.text);
          final price = InputValidators.parseAmount(priceCtrl.text);
          final total = qty * price;
          final currency = widget.settings.currencySymbol;

          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: 580,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.outbox_rounded,
                                color: Color(0xFF2563EB), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                PosLocalization.tr(
                                    'Debit Note / Purchase Return'),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                'Ref: $nextRef (Returns stock to vendor & reduces payables)',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ],
                      ),
                      IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label('Supplier / Distributor *', isDark),
                            SearchableDropdownField<Contact>(
                              selectedItem: selectedSupplier,
                              items: _suppliers,
                              labelBuilder: (s) => s.name,
                              subtitleBuilder: (s) =>
                                  s.phone.isNotEmpty ? s.phone : null,
                              filter: (s, q) =>
                                  s.name.toLowerCase().contains(q) ||
                                  s.phone.toLowerCase().contains(q),
                              placeholder: 'Select Supplier...',
                              searchHint: 'Search supplier...',
                              prefixIcon: Icons.storefront_outlined,
                              height: 40,
                              onChanged: (v) =>
                                  setDlgState(() => selectedSupplier = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label('Purchase Bill / PO Reference *', isDark),
                            TextFormField(
                                controller: purchaseRefCtrl,
                                decoration:
                                    const InputDecoration(isDense: true)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _label('Select Medicine / Item to Return *', isDark),
                  SearchableDropdownField<Product>(
                    selectedItem: selectedProduct,
                    items: _products,
                    labelBuilder: (p) =>
                        '${p.name} (${p.batchNumber ?? "No Batch"} - Exp: ${p.expiryDate ?? "N/A"}) - Stock: ${p.stockQuantity}',
                    filter: (p, q) =>
                        p.name.toLowerCase().contains(q) ||
                        p.sku.toLowerCase().contains(q) ||
                        p.barcode.toLowerCase().contains(q) ||
                        (p.batchNumber ?? '').toLowerCase().contains(q),
                    placeholder: 'Search & select item...',
                    searchHint: 'Search by name, SKU, barcode, batch...',
                    prefixIcon: Icons.inventory_2_outlined,
                    height: 40,
                    onChanged: (v) {
                      setDlgState(() {
                        selectedProduct = v;
                        if (v != null) {
                          priceCtrl.text = v.purchasePrice.toStringAsFixed(2);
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
                            _label('Return Quantity *', isDark),
                            TextFormField(
                              controller: qtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(isDense: true),
                              onChanged: (_) => setDlgState(() {}),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _label('Purchase Unit Cost *', isDark),
                            TextFormField(
                              controller: priceCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                  prefixText: '$currency ', isDense: true),
                              onChanged: (_) => setDlgState(() {}),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _label('Settlement / Refund Method *', isDark),
                  SmartMenuDropdown<String>(
                    value: refundMethod,
                    items: const ['credit_note', 'cash', 'bank'],
                    decoration: const InputDecoration(isDense: true),
                    labelBuilder: (val) => switch (val) {
                      'cash' => 'Cash Refund (Add to Open Cash Register)',
                      'bank' => 'Bank Refund (Credit Bank Account)',
                      _ => 'Debit Note (Reduce Vendor Payable Balance)',
                    },
                    onChanged: (v) => setDlgState(() => refundMethod = v),
                  ),
                  const SizedBox(height: 14),
                  _label('Return Reason / Damage Report', isDark),
                  TextFormField(
                      controller: reasonCtrl,
                      decoration: InputDecoration(
                          hintText: PosLocalization.tr(
                              'e.g. Near expiry medicine returned to manufacturer'),
                          isDense: true)),
                  const SizedBox(height: 12),
                  _label('Handover / Supplier Salesman (Audit — Optional)',
                      isDark),
                  TextFormField(
                      controller: repCtrl,
                      decoration: const InputDecoration(
                          hintText:
                              'e.g. Usman (Distributor salesman collecting return)',
                          isDense: true)),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(PosLocalization.tr('Total Debit Note Value:'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E40AF))),
                        Text(
                            CurrencyFormatter.exact((total).toDouble(),
                                currency: currency),
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                                color: Color(0xFF2563EB))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(PosLocalization.tr('Cancel'))),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                        ),
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: Text(
                            PosLocalization.tr('Confirm Purchase Return'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                if (selectedProduct == null || qty <= 0) {
                                  AppToast.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(PosLocalization.tr(
                                            'Please select product and quantity')),
                                        backgroundColor: Colors.orange),
                                  );
                                  return;
                                }
                                if (price <= 0) {
                                  AppToast.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Purchase unit cost must be greater than zero.'),
                                        backgroundColor: Colors.orange),
                                  );
                                  return;
                                }

                                if (selectedProduct?.id == null) {
                                  AppToast.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'Please select a valid product.'),
                                        backgroundColor: Colors.orange),
                                  );
                                  return;
                                }

                                if (qty > selectedProduct!.stockQuantity) {
                                  AppToast.of(context).showSnackBar(
                                    SnackBar(
                                        content: Text(
                                            'Cannot return more than current stock (${selectedProduct!.stockQuantity})'),
                                        backgroundColor: Colors.red),
                                  );
                                  return;
                                }

                                setDlgState(() => isSubmitting = true);
                                final messenger = AppToast.of(context);
                                try {
                                  final pr = PurchaseReturn(
                                    returnNo: nextRef,
                                    purchaseRef:
                                        purchaseRefCtrl.text.trim().isNotEmpty
                                            ? purchaseRefCtrl.text.trim()
                                            : 'DIRECT-PR',
                                    supplierId: selectedSupplier?.id,
                                    supplierName: selectedSupplier?.name ??
                                        'Standard Distributor',
                                    date: DateFormat('yyyy-MM-dd HH:mm:ss')
                                        .format(DateTime.now()),
                                    totalAmount: total,
                                    refundAmount: total,
                                    refundMethod: refundMethod,
                                    reason: reasonCtrl.text.trim(),
                                    representativeName: repCtrl.text.trim(),
                                    items: [
                                      PurchaseReturnItem(
                                        returnId: 0,
                                        productId: selectedProduct!.id!,
                                        productName: selectedProduct!.name,
                                        sku: selectedProduct!.sku,
                                        batchNumber:
                                            selectedProduct!.batchNumber ?? '',
                                        quantity: qty,
                                        unitPrice: price,
                                        subtotal: total,
                                      ),
                                    ],
                                  );

                                  await db.addPurchaseReturn(pr);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  _load();

                                  if (mounted) {
                                    messenger.showSnackBar(
                                      SnackBar(
                                          content: Text(
                                              'Debit note $nextRef issued successfully!'),
                                          backgroundColor:
                                              const Color(0xFF10B981)),
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content:
                                            Text('Purchase Return failed: $e'),
                                        backgroundColor:
                                            const Color(0xFFDC2626),
                                      ),
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) {
                                    setDlgState(() => isSubmitting = false);
                                  }
                                }
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _label(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(text,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color:
                  isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155))),
    );
  }

  Widget _buildParentPurchaseReturnPage(bool isDark, String currency) {
    final parent = widget.initialPurchase!;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final totalRefund =
        _parentLines.fold<double>(0.0, (s, l) => s + l.subtotal);

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Row
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          if (widget.onBack != null) {
                            widget.onBack!();
                          } else {
                            Navigator.of(context).maybePop();
                          }
                        },
                        icon: const Icon(Icons.arrow_back_rounded, size: 17),
                        label: const Text('Back to Purchases',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Purchase Return',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: textPrimary,
                              ),
                            ),
                            Text(
                              'Return Ref: $_nextReturnRef',
                              style:
                                  TextStyle(fontSize: 12, color: textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Parent Purchase Summary Card (UltimatePOS Style)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(PosLocalization.tr('Parent Purchase'),
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: textPrimary)),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 36,
                          runSpacing: 8,
                          children: [
                            Text(
                                PosLocalization.trParams('Reference No.: {ref}',
                                    {'ref': parent.refNo}),
                                style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary)),
                            Text(
                                PosLocalization.trParams('Supplier: {name}',
                                    {'name': parent.supplierName}),
                                style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary)),
                            Text(
                                PosLocalization.trParams('Date: {date}',
                                    {'date': parent.purchaseDate}),
                                style: TextStyle(color: textSecondary)),
                            Text(
                                PosLocalization.trParams('Location: {loc}',
                                    {'loc': parent.locationName}),
                                style: TextStyle(color: textSecondary)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Items Table Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderCol),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Table(
                          columnWidths: const {
                            0: FixedColumnWidth(44),
                            1: FlexColumnWidth(3),
                            2: FixedColumnWidth(130),
                            3: FixedColumnWidth(140),
                            4: FixedColumnWidth(150),
                            5: FixedColumnWidth(150),
                          },
                          defaultVerticalAlignment:
                              TableCellVerticalAlignment.middle,
                          children: [
                            TableRow(
                              decoration: const BoxDecoration(
                                color: Color(0xFF0F766E),
                              ),
                              children: [
                                const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: Text('#',
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(
                                      PosLocalization.tr('Product Name'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(PosLocalization.tr('Unit Cost'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(
                                      PosLocalization.tr('Purchase Qty'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(PosLocalization.tr('Return Qty'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Text(
                                      PosLocalization.tr('Return Subtotal'),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12)),
                                ),
                              ],
                            ),
                            ..._parentLines.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final l = entry.value;
                              final qStr = l.purchasedQty % 1 == 0
                                  ? l.purchasedQty.toInt().toString()
                                  : l.purchasedQty.toStringAsFixed(2);
                              return TableRow(
                                decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(color: borderCol)),
                                ),
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text('${idx + 1}',
                                        style: TextStyle(color: textSecondary)),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(l.productName,
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: textPrimary)),
                                        if (l.sku.isNotEmpty)
                                          Text('SKU: ${l.sku}',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: textSecondary)),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text(
                                        CurrencyFormatter.exact(
                                            (l.unitCost).toDouble(),
                                            currency: currency),
                                        style: TextStyle(color: textPrimary)),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text('$qStr ${l.unitName}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: textPrimary)),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 6),
                                    child: TextFormField(
                                      controller: l.qtyCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: const InputDecoration(
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 8),
                                      ),
                                      onChanged: (v) {
                                        final parsed =
                                            double.tryParse(v.trim()) ?? 0.0;
                                        setState(() {
                                          l.returnQty = parsed
                                              .clamp(0.0, l.purchasedQty)
                                              .toDouble();
                                        });
                                      },
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text(
                                      CurrencyFormatter.exact(
                                          (l.subtotal).toDouble(),
                                          currency: currency),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFDC2626),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _parentReasonCtrl,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Return Reason / Note'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: TextField(
                                controller: _parentRepCtrl,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Handover / Salesman (Audit)'),
                                  hintText: PosLocalization.tr(
                                      'Party rep collecting return'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: SmartMenuDropdown<String>(
                                value: _parentRefundMethod,
                                decoration: InputDecoration(
                                  labelText:
                                      PosLocalization.tr('Refund Settlement'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  'credit_note',
                                  'cash',
                                  'bank_transfer',
                                ],
                                labelBuilder: (v) => switch (v) {
                                  'cash' => PosLocalization.tr('Cash Refund'),
                                  'bank_transfer' =>
                                    PosLocalization.tr('Bank Transfer'),
                                  _ => PosLocalization.tr(
                                      'Deduct Supplier Balance'),
                                },
                                onChanged: (v) =>
                                    setState(() => _parentRefundMethod = v),
                              ),
                            ),
                            const SizedBox(width: 18),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(PosLocalization.tr('Total Return Amount'),
                                    style: TextStyle(
                                        fontSize: 12, color: textSecondary)),
                                Text(
                                  CurrencyFormatter.exact(
                                      (totalRefund).toDouble(),
                                      currency: currency),
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                if (widget.onBack != null) {
                                  widget.onBack!();
                                } else {
                                  Navigator.of(context).maybePop();
                                }
                              },
                              child: Text(PosLocalization.tr('Cancel')),
                            ),
                            const SizedBox(width: 12),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFDC2626),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 22, vertical: 14),
                              ),
                              onPressed:
                                  (totalRefund > 0 && !_isSubmittingParent)
                                      ? _submitParentPurchaseReturn
                                      : null,
                              icon: _isSubmittingParent
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.assignment_return_rounded,
                                      size: 18),
                              label: Text(
                                  PosLocalization.tr('Confirm Purchase Return'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;
    if (widget.initialPurchase != null) {
      return _buildParentPurchaseReturnPage(isDark, currency);
    }
    final totalRecovered = _returns.fold(0.0, (sum, r) => sum + r.refundAmount);

    final filtered = _returns.where((r) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return r.returnNo.toLowerCase().contains(q) ||
          r.purchaseRef.toLowerCase().contains(q) ||
          r.supplierName.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Purchase Returns & Debit Notes'),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Return near-expiry, damaged or recall medicines back to distributors and debit vendor balance'),
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: Text(PosLocalization.tr('Add Purchase Return'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: _openAddReturnDialog,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Top KPI Strip
            Row(
              children: [
                _kpiCard('TOTAL DEBIT NOTES', '${_returns.length}',
                    Icons.outbox_rounded, const Color(0xFF2563EB), isDark),
                const SizedBox(width: 14),
                _kpiCard(
                    'VENDOR RECOVERED VALUE',
                    CurrencyFormatter.exact((totalRecovered).toDouble(),
                        currency: currency),
                    Icons.account_balance_wallet_rounded,
                    const Color(0xFF059669),
                    isDark),
                const SizedBox(width: 14),
                _kpiCard(
                    'TOTAL DEDUCTED ITEMS',
                    '${_returns.fold(0, (s, r) => s + r.items.length)}',
                    Icons.inventory_2_rounded,
                    const Color(0xFF7C3AED),
                    isDark),
              ],
            ),
            const SizedBox(height: 20),

            // Search
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: TextField(
                onChanged: (v) => setState(() => _search = v.trim()),
                decoration: InputDecoration(
                  hintText: PosLocalization.tr(
                      'Search by debit note reference, purchase bill no, or supplier name...'),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Table
            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()))
                  : filtered.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(40),
                          child: Center(
                              child: Text(PosLocalization.tr(
                                  'No purchase return records recorded yet.'))),
                        )
                      : Scrollbar(
                          controller: _hScrollController,
                          thumbVisibility: true,
                          trackVisibility: true,
                          child: SingleChildScrollView(
                            controller: _hScrollController,
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columnSpacing: 22,
                              horizontalMargin: 16,
                              headingRowColor: WidgetStateProperty.all(isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC)),
                              columns: [
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('DEBIT NOTE REF'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                const DataColumn(
                                    label: Text('DATE',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('PURCHASE BILL'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr(
                                            'DISTRIBUTOR / VENDOR'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('ITEMS RETURNED'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(
                                        PosLocalization.tr('DEBIT AMOUNT'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('STATUS'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                                DataColumn(
                                    label: Text(PosLocalization.tr('REASON'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold))),
                              ],
                              rows: filtered.map((r) {
                                return DataRow(cells: [
                                  DataCell(Text(r.returnNo,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF2563EB)))),
                                  DataCell(Text(r.date.split(' ').first)),
                                  DataCell(Text(r.purchaseRef,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F46E5)))),
                                  DataCell(Text(r.supplierName)),
                                  DataCell(Text('${r.items.length} items')),
                                  DataCell(Text(
                                      CurrencyFormatter.exact(
                                          (r.refundAmount).toDouble(),
                                          currency: currency),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF059669)))),
                                  DataCell(
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                          color: const Color(0xFFDCFCE7),
                                          borderRadius:
                                              BorderRadius.circular(4)),
                                      child: Text(
                                        r.status.toUpperCase(),
                                        style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF16A34A)),
                                      ),
                                    ),
                                  ),
                                  DataCell(Text(
                                      r.reason.isNotEmpty ? r.reason : '-',
                                      style: const TextStyle(fontSize: 12))),
                                ]);
                              }).toList(),
                            ),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpiCard(
      String title, String val, IconData icon, Color color, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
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
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B))),
                const SizedBox(height: 2),
                Text(val,
                    style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color:
                            isDark ? Colors.white : const Color(0xFF0F172A))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
