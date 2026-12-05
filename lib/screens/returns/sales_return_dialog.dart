import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../core/money.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../utils/currency_formatter.dart';

class SalesReturnDialog extends StatefulWidget {
  final BusinessSettings settings;
  final Sale? initialSale;
  final int locationId;
  final VoidCallback onReturnSuccess;
  final bool isBlindReturn;
  final bool asPage;
  final VoidCallback? onClose;

  const SalesReturnDialog({
    super.key,
    required this.settings,
    this.initialSale,
    this.locationId = 1,
    required this.onReturnSuccess,
    this.isBlindReturn = false,
    this.asPage = false,
    this.onClose,
  });

  @override
  State<SalesReturnDialog> createState() => _SalesReturnDialogState();
}

class _ManualReturnEntry {
  final Product product;
  final int? variationId;
  final String variationName;
  double quantity;
  double unitPrice;
  bool isDamaged = false;

  _ManualReturnEntry({
    required this.product,
    this.variationId,
    this.variationName = '',
    this.quantity = 1.0,
    required this.unitPrice,
  });

  double get subtotal => quantity * unitPrice;
}

class _ReturnItemSelection {
  final SaleItem saleItem;
  final double maxReturnable;
  final double effectiveUnitPrice;
  bool selected;
  double returnQty;
  bool isDamaged = false;

  _ReturnItemSelection({
    required this.saleItem,
    required this.maxReturnable,
    required this.effectiveUnitPrice,
    this.selected = true,
    required this.returnQty,
  });

  double get subtotal => Money.round2(returnQty * effectiveUnitPrice);
}

class _SalesReturnDialogState extends State<SalesReturnDialog> {
  bool _loading = true;
  bool _isSubmitting = false;
  String _nextRef = '';
  List<Sale> _recentSales = [];
  List<Contact> _customers = [];
  List<Product> _allProducts = [];

  // Selected Sale & items
  Sale? _selectedSale;
  List<_ReturnItemSelection> _itemSelections = [];
  final TextEditingController _invoiceSearchCtrl = TextEditingController();

  // Mode: 0 = From Invoice, 1 = Direct / No-Invoice Return
  int _mode = 0;

  // Direct / No-Invoice Mode fields
  Contact? _manualCustomer; // null => Walk-in Customer
  Product? _manualProduct;
  final TextEditingController _manualInvoiceNoCtrl = TextEditingController();
  final TextEditingController _manualScanCtrl = TextEditingController();
  final List<_ManualReturnEntry> _manualReturnItems = [];

  // Common fields
  String _refundMethod = 'cash'; // 'cash', 'credit_note', 'bank'
  final TextEditingController _reasonCtrl =
      TextEditingController(text: 'Customer Return');
  final TextEditingController _representativeCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.isBlindReturn) {
      _mode = 1;
    }
    _loadInitialData();
  }

  @override
  void dispose() {
    _invoiceSearchCtrl.dispose();
    _manualInvoiceNoCtrl.dispose();
    _manualScanCtrl.dispose();
    _reasonCtrl.dispose();
    _representativeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final db = await DatabaseService.initialize();
    final ref = await db.generateNextSaleReturnRef();
    final sales = await db.getSales(status: 'final');
    final custs = await db.getContacts(type: 'customer');
    final prods = await db.getProducts();

    if (!mounted) return;

    final walkInCust = custs
        .where((c) =>
            c.isDefaultWalkIn || c.name.toLowerCase().contains('walk-in'))
        .cast<Contact?>()
        .firstOrNull;

    Sale? initialTarget;
    if (widget.initialSale != null &&
        widget.initialSale!.saleStatus == 'final') {
      final matched =
          sales.where((s) => s.id == widget.initialSale!.id).firstOrNull;
      if (matched != null) {
        initialTarget = matched;
      } else {
        sales.insert(0, widget.initialSale!);
        initialTarget = widget.initialSale!;
      }
    } else if (widget.initialSale == null && sales.isNotEmpty) {
      initialTarget = sales.first;
    }

    setState(() {
      _nextRef = ref;
      _recentSales = sales;
      _customers = custs;
      _allProducts = prods;
      _manualCustomer = walkInCust;
      _manualProduct = prods.isNotEmpty ? prods.first : null;
      _loading = false;
    });

    if (initialTarget != null) {
      await _selectSale(initialTarget);
    }
  }

  Future<void> _selectSale(Sale sale) async {
    if (sale.saleStatus != 'final') {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Only finalized invoices can be returned (status: ${sale.saleStatus}).'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }
    final db = await DatabaseService.initialize();
    final items = await db.getSaleItems(sale.id!);
    final alreadyReturnedByItem =
        await db.getReturnedQuantitiesBySaleItem(sale.id!);

    if (!mounted) return;

    Sale canonicalSale = sale;
    final existingIdx = _recentSales.indexWhere((s) => s.id == sale.id);
    if (existingIdx >= 0) {
      canonicalSale = _recentSales[existingIdx];
    } else {
      _recentSales = [sale, ..._recentSales];
    }

    final isCreditSale = canonicalSale.dueAmount > 0.005 &&
        canonicalSale.customerId != null &&
        canonicalSale.customerId != 1;
    final origMethod = canonicalSale.paymentMethod.toLowerCase();
    final autoRefundMethod = isCreditSale
        ? 'credit_note'
        : ((origMethod == 'bank' ||
                origMethod == 'bank_transfer' ||
                origMethod == 'card')
            ? 'bank'
            : 'cash');

    setState(() {
      _selectedSale = canonicalSale;
      _refundMethod = autoRefundMethod;
      _invoiceSearchCtrl.text = canonicalSale.invoiceNo;
      _itemSelections = items.where((i) => i.quantity > 0).map((i) {
        final prevRetBase =
            (i.id != null) ? (alreadyReturnedByItem[i.id!] ?? 0.0) : 0.0;
        final unitMult = i.unitMultiplier > 0 ? i.unitMultiplier : 1.0;
        final prevRet = prevRetBase / unitMult;
        final remaining =
            (i.quantity - prevRet).clamp(0.0, i.quantity).toDouble();
        final netUnit = SaleReturn.calculateLineRefundableUnitPrice(
          canonicalSale,
          i,
          items,
        );
        return _ReturnItemSelection(
          saleItem: i,
          maxReturnable: remaining,
          effectiveUnitPrice: netUnit,
          selected: remaining > 0,
          returnQty: remaining,
        );
      }).toList();
    });
  }

  Future<void> _searchAndSelectInvoice(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;

    final db = await DatabaseService.initialize();
    final found = await db.getSaleByInvoiceNo(clean);

    if (found != null) {
      if (found.saleStatus != 'final') {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Invoice "${found.invoiceNo}" is a ${found.saleStatus} and cannot be returned.'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      await _selectSale(found);
    } else {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('No invoice found matching "$clean"'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _selectAllItems(bool selectAll) {
    setState(() {
      for (final sel in _itemSelections) {
        sel.selected = selectAll && sel.maxReturnable > 0;
        if (sel.selected) {
          sel.returnQty = sel.maxReturnable;
        }
      }
    });
  }

  void _addProductToManualBasket(
    Product product, {
    ProductVariation? variation,
    double qty = 1.0,
  }) {
    final varId = variation?.id;
    final varName = variation?.name ?? '';
    final price = variation?.sellingPrice ?? product.sellingPrice;
    setState(() {
      final existingIdx = _manualReturnItems.indexWhere(
        (e) => e.product.id == product.id && e.variationId == varId,
      );
      if (existingIdx >= 0) {
        _manualReturnItems[existingIdx].quantity += qty;
      } else {
        _manualReturnItems.add(
          _ManualReturnEntry(
            product: product,
            variationId: varId,
            variationName: varName,
            quantity: qty,
            unitPrice: price,
          ),
        );
      }
    });
  }

  Future<void> _scanOrSearchDirectReturnProduct(String rawQuery) async {
    final q = rawQuery.trim();
    if (q.isEmpty) return;
    final db = await DatabaseService.initialize();
    final exactMatch = await db.getProductWithMatchedVariationByCode(q);
    if (exactMatch != null) {
      _addProductToManualBasket(exactMatch.$1, variation: exactMatch.$2);
      _manualScanCtrl.clear();
      return;
    }
    final lower = q.toLowerCase();
    final fallback = _allProducts
        .where(
          (p) =>
              p.name.toLowerCase().contains(lower) ||
              p.sku.toLowerCase().contains(lower) ||
              p.barcode.toLowerCase().contains(lower),
        )
        .cast<Product?>()
        .firstOrNull;
    if (fallback != null) {
      _addProductToManualBasket(fallback);
      _manualScanCtrl.clear();
    } else if (mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text('No product found matching "$q".'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }

  double get _totalRefundAmount {
    if (_mode == 0) {
      return _itemSelections
          .where((s) => s.selected)
          .fold(0.0, (sum, s) => sum + s.subtotal);
    } else {
      return _manualReturnItems.fold(0.0, (sum, entry) => sum + entry.subtotal);
    }
  }

  int get _selectedItemsCount {
    if (_mode == 0) {
      return _itemSelections.where((s) => s.selected).length;
    } else {
      return _manualReturnItems.length;
    }
  }

  Future<void> _submitReturn() async {
    if (_isSubmitting) return;
    final total = Money.round2(_totalRefundAmount);
    if (Money.lte(total, 0.0)) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Please select at least one product with quantity > 0 to return.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    final messenger = AppToast.of(context);
    try {
      final db = await DatabaseService.initialize();
      final nowStr = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());

      List<SaleReturnItem> returnItems = [];

      if (_mode == 0) {
        if (_selectedSale == null) return;
        if (_selectedSale!.saleStatus != 'final') {
          messenger.showSnackBar(
            const SnackBar(
              content:
                  Text('Returns can only be processed for finalized sales.'),
              backgroundColor: Colors.red,
            ),
          );
          return;
        }
        final matchedCust = _selectedSale!.customerId != null
            ? _customers
                .where((c) => c.id == _selectedSale!.customerId)
                .firstOrNull
            : null;
        final isInvoiceWalkIn = _selectedSale!.customerId == null ||
            (matchedCust?.isDefaultWalkIn ?? false) ||
            _selectedSale!.customerName.toLowerCase().contains('walk-in');
        if (_refundMethod == 'credit_note' && isInvoiceWalkIn) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Credit Note requires a registered customer account. Select Cash or Bank refund for Walk-in invoices.',
              ),
              backgroundColor: Color(0xFFDC2626),
            ),
          );
          return;
        }

        for (final sel in _itemSelections) {
          if (sel.selected && sel.returnQty > 0) {
            final clampedQty =
                sel.returnQty.clamp(0.0, sel.maxReturnable).toDouble();
            if (clampedQty <= 0) continue;
            final lineSub = Money.round2(clampedQty * sel.effectiveUnitPrice);
            returnItems.add(
              SaleReturnItem(
                returnId: 0,
                saleItemId: sel.saleItem.id,
                productId: sel.saleItem.productId ?? 0,
                variationId: sel.saleItem.variationId,
                variationName: sel.saleItem.variationName,
                productName: sel.saleItem.productName,
                sku: sel.saleItem.sku,
                batchNumber: sel.saleItem.batchNumber ?? '',
                quantity: clampedQty,
                unitMultiplier: sel.saleItem.unitMultiplier,
                unitPrice: sel.effectiveUnitPrice,
                subtotal: lineSub,
                isDamaged: sel.isDamaged,
                destination: sel.isDamaged ? 'damaged' : 'active',
              ),
            );
          }
        }
        if (returnItems.isEmpty) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                  'No returnable quantity remains for the selected items.'),
              backgroundColor: Colors.orange,
            ),
          );
          return;
        }

        final exactTotal = double.parse(returnItems
            .fold<double>(0.0, (s, it) => s + it.subtotal)
            .toStringAsFixed(2));

        final sr = SaleReturn(
          returnNo: _nextRef,
          saleId: _selectedSale!.id,
          invoiceNo: _selectedSale!.invoiceNo,
          customerId: _selectedSale!.customerId,
          customerName: _selectedSale!.customerName,
          date: nowStr,
          totalAmount: exactTotal,
          refundAmount: exactTotal,
          paymentMethod: _refundMethod,
          reason: _reasonCtrl.text.trim(),
          representativeName: _representativeCtrl.text.trim(),
          items: returnItems,
        );

        await db.addSaleReturn(sr, locationId: widget.locationId);
      } else {
        if (_manualReturnItems.isEmpty) {
          messenger.showSnackBar(
            const SnackBar(
              content:
                  Text('Please scan or add at least one product to return.'),
              backgroundColor: Colors.orange,
            ),
          );
          return;
        }
        final isWalkIn = _manualCustomer == null ||
            _manualCustomer!.id == null ||
            _manualCustomer!.isDefaultWalkIn ||
            _manualCustomer!.name.toLowerCase().contains('walk-in');
        if (_refundMethod == 'credit_note' && isWalkIn) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Credit Note requires a registered customer account. Select Cash/Bank refund or choose a registered customer.',
              ),
              backgroundColor: Color(0xFFDC2626),
            ),
          );
          return;
        }

        for (final entry in _manualReturnItems) {
          if (entry.quantity <= 0) continue;
          returnItems.add(
            SaleReturnItem(
              returnId: 0,
              productId: entry.product.id ?? 0,
              variationId: entry.variationId,
              variationName: entry.variationName,
              productName: entry.product.name,
              sku: entry.product.sku,
              batchNumber: entry.product.batchNumber ?? '',
              quantity: entry.quantity,
              unitPrice: entry.unitPrice,
              subtotal: double.parse(entry.subtotal.toStringAsFixed(2)),
              isDamaged: entry.isDamaged,
              destination: entry.isDamaged ? 'damaged' : 'active',
            ),
          );
        }
        if (returnItems.isEmpty) return;

        final invRef = _manualInvoiceNoCtrl.text.trim().isEmpty
            ? 'NO-INV'
            : _manualInvoiceNoCtrl.text.trim();
        final sr = SaleReturn(
          returnNo: _nextRef,
          invoiceNo: invRef,
          customerId: _manualCustomer?.id,
          customerName: _manualCustomer?.name ?? 'Walk-in Customer',
          date: nowStr,
          totalAmount: total,
          refundAmount: total,
          paymentMethod: _refundMethod,
          reason: _reasonCtrl.text.trim(),
          representativeName: _representativeCtrl.text.trim(),
          items: returnItems,
        );

        await db.addSaleReturn(sr, locationId: widget.locationId);
      }

      if (mounted) {
        final onSuccess = widget.onReturnSuccess;
        if (widget.onClose != null) {
          widget.onClose!();
        } else {
          Navigator.pop(context);
        }
        onSuccess();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
                'Sales return $_nextRef processed successfully! Items restocked into inventory.'),
            backgroundColor: const Color(0xFF10B981),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Return blocked: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _closeView() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;
    final totalRefund = _totalRefundAmount;

    final bodyContent = _loading
        ? const Padding(
            padding: EdgeInsets.all(50),
            child: Center(child: CircularProgressIndicator()),
          )
        : Column(
            mainAxisSize: widget.asPage ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(22, 18, 18, 16),
                decoration: BoxDecoration(
                  border: Border(
                      bottom: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.assignment_return_rounded,
                              color: Color(0xFFDC2626), size: 22),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Record Sales Return & Refund',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Ref: $_nextRef • Return entire bill or selected products',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (widget.asPage)
                      OutlinedButton.icon(
                        onPressed: _closeView,
                        icon: const Icon(Icons.arrow_back_rounded, size: 17),
                        label: const Text('Back to Sales',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                      )
                    else
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: _closeView,
                      ),
                  ],
                ),
              ),

              // Mode Selector Segmented Tabs
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _mode = 0),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _mode == 0
                                  ? (isDark
                                      ? const Color(0xFF1E293B)
                                      : Colors.white)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: _mode == 0
                                  ? [
                                      BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.08),
                                          blurRadius: 4)
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.receipt_long_rounded,
                                  size: 16,
                                  color: _mode == 0
                                      ? const Color(0xFF004EEB)
                                      : Colors.grey,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'From Sale Bill / Invoice (Recommended)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: _mode == 0
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: _mode == 0
                                        ? (isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A))
                                        : Colors.grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _mode = 1),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _mode == 1
                                  ? (isDark
                                      ? const Color(0xFF1E293B)
                                      : Colors.white)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                              boxShadow: _mode == 1
                                  ? [
                                      BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.08),
                                          blurRadius: 4)
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.edit_note_rounded,
                                  size: 16,
                                  color: _mode == 1
                                      ? const Color(0xFF004EEB)
                                      : Colors.grey,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Manual Return (No Invoice)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: _mode == 1
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: _mode == 1
                                        ? (isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A))
                                        : Colors.grey,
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
              ),

              // Scrollable Body Content
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: _mode == 0
                      ? _buildInvoiceReturnContent(isDark, currency)
                      : _buildManualReturnContent(isDark, currency),
                ),
              ),

              // Bottom Action & Refund Summary Banner
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFC),
                  border: Border(
                      top: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Refund Totals
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TOTAL REFUND VALUE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          CurrencyFormatter.exact((totalRefund).toDouble(),
                              currency: currency),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                        Text(
                          '$_selectedItemsCount items selected for return & restock',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),

                    // Action Buttons
                    Row(
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFCBD5E1)),
                          ),
                          onPressed: _closeView,
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                            elevation: 2,
                          ),
                          icon:
                              const Icon(Icons.check_circle_outline, size: 18),
                          label: const Text('Confirm Return & Restock',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: (totalRefund > 0 && !_isSubmitting)
                              ? _submitReturn
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );

    if (widget.asPage) {
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: bodyContent,
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        width: 780,
        constraints: const BoxConstraints(maxHeight: 700),
        child: bodyContent,
      ),
    );
  }

  Widget _buildInvoiceReturnContent(bool isDark, String currency) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Invoice Selector Row
        Row(
          children: [
            Expanded(
              flex: 3,
              child: SearchableDropdownField<Sale>(
                label: PosLocalization.tr('Select Sale Bill / Invoice *'),
                selectedItem: _selectedSale,
                items: _recentSales,
                labelBuilder: (s) =>
                    '${s.invoiceNo} — ${s.customerName} (${CurrencyFormatter.exact((s.totalAmount).toDouble(), currency: currency)})',
                filter: (s, q) =>
                    s.invoiceNo.toLowerCase().contains(q) ||
                    s.customerName.toLowerCase().contains(q),
                placeholder: PosLocalization.tr('Search & select invoice...'),
                searchHint:
                    PosLocalization.tr('Search by invoice no or customer...'),
                prefixIcon: Icons.receipt_outlined,
                height: 40,
                onChanged: (sale) {
                  if (sale != null) _selectSale(sale);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _invoiceSearchCtrl,
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr('Search Invoice No...'),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 10),
                      ),
                      onSubmitted: _searchAndSelectInvoice,
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      backgroundColor: const Color(0xFF004EEB),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () =>
                        _searchAndSelectInvoice(_invoiceSearchCtrl.text),
                    child: Text(PosLocalization.tr('Find'),
                        style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Selected Invoice Summary Card
        if (_selectedSale != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.person_outline,
                        size: 16, color: Color(0xFF004EEB)),
                    const SizedBox(width: 6),
                    Text(
                      _selectedSale!.customerName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Text(
                      '• Date: ${_selectedSale!.createdAt}',
                      style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                    ),
                  ],
                ),
                Text(
                  'Bill Total: ${CurrencyFormatter.exact((_selectedSale!.totalAmount).toDouble(), currency: currency)}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: Color(0xFF004EEB)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Pura Bill vs Selected Product Action Buttons
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Products on this Bill (Select products to return):',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFDC2626)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.select_all_rounded, size: 14),
                    label: Text(
                        PosLocalization.tr('Return Full Bill (Pura Bill)'),
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.bold)),
                    onPressed: () => _selectAllItems(true),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _selectAllItems(false),
                    child: Text(PosLocalization.tr('Clear All'),
                        style: const TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Invoice Items Table
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                // Table Header
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(8)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                          width: 40,
                          child: Text(PosLocalization.tr('Return'),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold))),
                      Expanded(
                          flex: 4,
                          child: Text(PosLocalization.tr('Product / Item'),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold))),
                      Expanded(
                          flex: 2,
                          child: Text(PosLocalization.tr('Sold Qty & Price'),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold))),
                      Expanded(
                          flex: 3,
                          child: Center(
                              child: Text(PosLocalization.tr('Return Quantity'),
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)))),
                      Expanded(
                          flex: 2,
                          child: Align(
                              alignment: Alignment.centerRight,
                              child: Text(PosLocalization.tr('Refund Subtotal'),
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)))),
                    ],
                  ),
                ),
                const Divider(height: 1),

                // Table Rows
                ..._itemSelections.map((sel) {
                  return Container(
                    key: ValueKey(
                        'ret_item_${sel.saleItem.id ?? sel.saleItem.productId}_${sel.saleItem.variationId}'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: sel.selected
                          ? (isDark ? const Color(0xFF1E293B) : Colors.white)
                          : (isDark ? Colors.black26 : const Color(0xFFF8FAFC)),
                      border: Border(
                          bottom: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9))),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 40,
                          child: Checkbox(
                            value: sel.selected,
                            activeColor: const Color(0xFFDC2626),
                            onChanged: sel.maxReturnable <= 0
                                ? null
                                : (val) {
                                    setState(() {
                                      sel.selected = val ?? false;
                                      if (sel.selected && sel.returnQty == 0) {
                                        sel.returnQty = sel.maxReturnable;
                                      }
                                    });
                                  },
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sel.saleItem.productName,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: sel.selected
                                      ? (isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A))
                                      : Colors.grey,
                                ),
                              ),
                              if (sel.saleItem.batchNumber != null &&
                                  sel.saleItem.batchNumber!.isNotEmpty)
                                Text(
                                  'Batch: ${sel.saleItem.batchNumber}',
                                  style: const TextStyle(
                                      fontSize: 10, color: Colors.grey),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${sel.saleItem.quantity} pcs @ ${CurrencyFormatter.exact((sel.effectiveUnitPrice).toDouble(), currency: currency)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline,
                                    size: 18),
                                color: sel.selected && sel.returnQty > 0.01
                                    ? const Color(0xFFDC2626)
                                    : Colors.grey,
                                onPressed: sel.selected && sel.returnQty > 0.01
                                    ? () => setState(() {
                                          final isFractional =
                                              sel.returnQty % 1 != 0 ||
                                                  sel.maxReturnable % 1 != 0;
                                          final step = isFractional
                                              ? (sel.returnQty <= 0.5
                                                  ? 0.25
                                                  : 0.5)
                                              : 1.0;
                                          final next = double.parse(
                                              (sel.returnQty - step)
                                                  .toStringAsFixed(2));
                                          sel.returnQty = next
                                              .clamp(isFractional ? 0.01 : 1.0,
                                                  sel.maxReturnable)
                                              .toDouble();
                                        })
                                    : null,
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFCBD5E1)),
                                  borderRadius: BorderRadius.circular(4),
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : Colors.white,
                                ),
                                child: Text(
                                  '${sel.returnQty % 1 == 0 ? sel.returnQty.toStringAsFixed(0) : sel.returnQty.toStringAsFixed(2)} / ${sel.maxReturnable % 1 == 0 ? sel.maxReturnable.toStringAsFixed(0) : sel.maxReturnable.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: sel.selected
                                        ? (isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A))
                                        : Colors.grey,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline,
                                    size: 18),
                                color: sel.selected &&
                                        sel.returnQty < sel.maxReturnable
                                    ? const Color(0xFF10B981)
                                    : Colors.grey,
                                onPressed: sel.selected &&
                                        sel.returnQty < sel.maxReturnable
                                    ? () => setState(() {
                                          final isFractional =
                                              sel.returnQty % 1 != 0 ||
                                                  sel.maxReturnable % 1 != 0;
                                          final step = isFractional
                                              ? (sel.returnQty < 0.5
                                                  ? 0.25
                                                  : 0.5)
                                              : 1.0;
                                          final next = double.parse(
                                              (sel.returnQty + step)
                                                  .toStringAsFixed(2));
                                          sel.returnQty = next
                                              .clamp(0.01, sel.maxReturnable)
                                              .toDouble();
                                        })
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              InkWell(
                                onTap: sel.selected
                                    ? () => setState(
                                        () => sel.isDamaged = !sel.isDamaged)
                                    : null,
                                borderRadius: BorderRadius.circular(4),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: sel.isDamaged
                                        ? const Color(0xFFEF4444)
                                            .withValues(alpha: 0.12)
                                        : const Color(0xFF10B981)
                                            .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: sel.isDamaged
                                          ? const Color(0xFFEF4444)
                                          : const Color(0xFF10B981),
                                    ),
                                  ),
                                  child: Text(
                                    sel.isDamaged
                                        ? PosLocalization.tr('Damaged')
                                        : 'Good Stock',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: sel.isDamaged
                                          ? const Color(0xFFEF4444)
                                          : const Color(0xFF10B981),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                sel.selected
                                    ? CurrencyFormatter.exact(
                                        (sel.subtotal).toDouble(),
                                        currency: currency)
                                    : '$currency 0.00',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: sel.selected
                                      ? const Color(0xFFDC2626)
                                      : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ] else ...[
          const Padding(
            padding: EdgeInsets.all(30),
            child: Center(
                child: Text(
                    'No invoice selected. Please pick or search an invoice above.')),
          ),
        ],

        const SizedBox(height: 16),
        _buildRefundDetailsSection(isDark),
      ],
    );
  }

  Widget _buildManualReturnContent(bool isDark, String currency) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SearchableDropdownField<Contact>(
                label: PosLocalization.tr('Customer (Walk-in or Registered)'),
                selectedItem: _customers.contains(_manualCustomer)
                    ? _manualCustomer
                    : null,
                items: _customers,
                labelBuilder: (c) => c.name,
                subtitleBuilder: (c) => c.phone.isNotEmpty ? c.phone : null,
                filter: (c, q) =>
                    c.name.toLowerCase().contains(q) ||
                    c.phone.toLowerCase().contains(q),
                placeholder: PosLocalization.tr('Walk-in Customer (No Khata)'),
                searchHint: PosLocalization.tr('Search customer...'),
                prefixIcon: Icons.person_outline_rounded,
                height: 40,
                allowClear: true,
                clearLabel: PosLocalization.tr('Walk-in Customer (No Khata)'),
                onChanged: (v) => setState(() => _manualCustomer = v),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextFormField(
                controller: _manualInvoiceNoCtrl,
                decoration: InputDecoration(
                  labelText:
                      PosLocalization.tr('Invoice / Slip Ref (Optional)'),
                  hintText:
                      PosLocalization.tr('Leave blank if no invoice (NO-INV)'),
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Fast Barcode / SKU Scanner OR Product Picker Row
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _manualScanCtrl,
                decoration: InputDecoration(
                  labelText: PosLocalization.tr(
                      'Scan Barcode / Type SKU & Press Enter'),
                  isDense: true,
                  prefixIcon:
                      const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.add_circle_outline, size: 18),
                    tooltip: PosLocalization.tr('Find & Add to Return List'),
                    onPressed: () =>
                        _scanOrSearchDirectReturnProduct(_manualScanCtrl.text),
                  ),
                ),
                onSubmitted: _scanOrSearchDirectReturnProduct,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  Expanded(
                    child: SearchableDropdownField<Product>(
                      label: PosLocalization.tr('Or Pick Product *'),
                      selectedItem: _manualProduct,
                      items: _allProducts,
                      labelBuilder: (p) =>
                          '${p.name} ($currency ${CurrencyFormatter.count((p.sellingPrice).round())})',
                      subtitleBuilder: (p) => p.sku.isNotEmpty
                          ? 'SKU: ${p.sku}${p.barcode.isNotEmpty ? ' • ${p.barcode}' : ''}'
                          : null,
                      filter: (p, q) =>
                          p.name.toLowerCase().contains(q) ||
                          p.sku.toLowerCase().contains(q) ||
                          p.barcode.toLowerCase().contains(q),
                      placeholder:
                          PosLocalization.tr('Search & select product...'),
                      searchHint: PosLocalization.tr('Search product...'),
                      prefixIcon: Icons.inventory_2_outlined,
                      height: 40,
                      onChanged: (p) => setState(() => _manualProduct = p),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF004EEB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(PosLocalization.tr('Add'),
                        style: const TextStyle(fontSize: 12)),
                    onPressed: _manualProduct == null
                        ? null
                        : () => _addProductToManualBasket(_manualProduct!),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Multi-Item Direct Return Basket Table
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: _manualReturnItems.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      PosLocalization.tr(
                          'Scan product barcode or select items above to return without an invoice.'),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
                )
              : Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(8)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                              flex: 4,
                              child: Text(PosLocalization.tr('Product'),
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold))),
                          Expanded(
                              flex: 3,
                              child: Center(
                                  child: Text(PosLocalization.tr('Return Qty'),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)))),
                          Expanded(
                              flex: 2,
                              child: Text(PosLocalization.tr('Unit Price'),
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold))),
                          Expanded(
                              flex: 2,
                              child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(PosLocalization.tr('Refund'),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)))),
                          const SizedBox(width: 36),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ..._manualReturnItems.asMap().entries.map((mapEntry) {
                      final idx = mapEntry.key;
                      final entry = mapEntry.value;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border(
                              bottom: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFF1F5F9))),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.variationName.isNotEmpty
                                        ? '${entry.product.name} (${entry.variationName})'
                                        : entry.product.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12),
                                  ),
                                  Text(
                                    'SKU: ${entry.product.sku}',
                                    style: const TextStyle(
                                        fontSize: 10, color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 16),
                                    onPressed: () {
                                      setState(() {
                                        if (entry.quantity > 1) {
                                          entry.quantity -= 1.0;
                                        } else {
                                          _manualReturnItems.removeAt(idx);
                                        }
                                      });
                                    },
                                  ),
                                  Text(
                                    entry.quantity % 1 == 0
                                        ? entry.quantity.toInt().toString()
                                        : entry.quantity.toStringAsFixed(2),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline,
                                        size: 16),
                                    onPressed: () =>
                                        setState(() => entry.quantity += 1.0),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                initialValue:
                                    entry.unitPrice.toStringAsFixed(2),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style: const TextStyle(fontSize: 12),
                                decoration: InputDecoration(
                                  prefixText: '$currency ',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 6),
                                ),
                                onChanged: (v) {
                                  final parsed = double.tryParse(v.trim());
                                  if (parsed != null && parsed >= 0) {
                                    setState(() => entry.unitPrice = parsed);
                                  }
                                },
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  InkWell(
                                    onTap: () => setState(() =>
                                        entry.isDamaged = !entry.isDamaged),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: entry.isDamaged
                                            ? const Color(0xFFEF4444)
                                                .withValues(alpha: 0.12)
                                            : const Color(0xFF10B981)
                                                .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: entry.isDamaged
                                              ? const Color(0xFFEF4444)
                                              : const Color(0xFF10B981),
                                        ),
                                      ),
                                      child: Text(
                                        entry.isDamaged
                                            ? PosLocalization.tr('Damaged')
                                            : 'Good Stock',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: entry.isDamaged
                                              ? const Color(0xFFEF4444)
                                              : const Color(0xFF10B981),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    CurrencyFormatter.exact(
                                        (entry.subtotal).toDouble(),
                                        currency: currency),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                        color: Color(0xFFDC2626)),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  size: 16, color: Color(0xFFEF4444)),
                              onPressed: () => setState(
                                  () => _manualReturnItems.removeAt(idx)),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        _buildRefundDetailsSection(isDark),
      ],
    );
  }

  Widget _buildRefundDetailsSection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SmartMenuDropdown<String>(
                  value: _refundMethod,
                  items: const ['cash', 'credit_note', 'bank'],
                  decoration: InputDecoration(
                      labelText: PosLocalization.tr('Refund Payment Mode'),
                      isDense: true),
                  labelBuilder: (val) => switch (val) {
                    'credit_note' =>
                      PosLocalization.tr('Credit Note (Customer Balance)'),
                    'bank' => PosLocalization.tr('Bank / Digital Transfer'),
                    _ => PosLocalization.tr('Cash Refund (Paid Out)'),
                  },
                  onChanged: (v) => setState(() => _refundMethod = v),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextFormField(
                  controller: _reasonCtrl,
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Reason for Return'),
                    hintText: PosLocalization.tr(
                        'e.g. Expired, customer return, defective'),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextFormField(
                  controller: _representativeCtrl,
                  decoration: InputDecoration(
                    labelText:
                        PosLocalization.tr('Returned By / Handover (Salesman)'),
                    hintText: PosLocalization.tr('e.g. Bilal (Party Salesman)'),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Quick Reason Chips
          Wrap(
            spacing: 6,
            children: [
              _reasonChip('Customer Return'),
              _reasonChip('Defective / Damaged'),
              _reasonChip('Wrong Item Delivered'),
              _reasonChip('Near Expiry'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _reasonChip(String label) {
    final isSelected = _reasonCtrl.text == label;
    return InkWell(
      onTap: () => setState(() => _reasonCtrl.text = label),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF004EEB)
              : Colors.grey.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? Colors.white : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }
}
