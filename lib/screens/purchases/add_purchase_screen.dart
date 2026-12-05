import 'dart:convert';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../utils/currency_formatter.dart';
import '../../core/money.dart';
import '../../utils/input_validators.dart';
import '../../utils/serial_helper.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import 'product_search_dialog.dart';
import 'quick_add_supplier_dialog.dart';
import 'quick_add_product_dialog.dart';
import 'purchase_detail_screen.dart';
import '../../services/localization_service.dart';

class AddPurchaseScreen extends StatefulWidget {
  final BusinessSettings settings;
  final VoidCallback onPurchaseSaved;
  final VoidCallback? onBackToList;
  final Purchase? purchaseToEdit;

  const AddPurchaseScreen({
    super.key,
    required this.settings,
    required this.onPurchaseSaved,
    this.onBackToList,
    this.purchaseToEdit,
  });

  @override
  State<AddPurchaseScreen> createState() => _AddPurchaseScreenState();
}

class _PurchaseLineItem {
  final Product product;
  double quantity;
  double bonusQty;
  double unitCostBeforeDiscount;
  double discountPercent;
  double profitMarginPercent;
  double sellingPrice;
  String batchNumber;
  String mfgDate;
  String expDate;
  int? variationId;
  String unitName = '';
  double unitMultiplier = 1.0;
  double? receivedQuantity;
  List<String> serials = [];
  String startSerial = '';
  String endSerial = '';
  int warrantyMonths = 0;
  String? qtyError;
  String? bonusError;

  final TextEditingController qtyCtrl;
  final TextEditingController bonusCtrl;
  final TextEditingController baseCostCtrl;
  final TextEditingController costBeforeDiscCtrl;
  final TextEditingController discPercentCtrl;
  final TextEditingController marginCtrl;
  final TextEditingController sellingCtrl;
  final TextEditingController batchCtrl;

  _PurchaseLineItem({
    required this.product,
    this.quantity = 1.0,
    this.bonusQty = 0.0,
    required this.unitCostBeforeDiscount,
    this.discountPercent = 0.0,
    required this.profitMarginPercent,
    required this.sellingPrice,
    this.batchNumber = '',
    this.expDate = '',
  })  : mfgDate = '',
        qtyCtrl = TextEditingController(
            text: quantity % 1 == 0
                ? quantity.toInt().toString()
                : quantity.toStringAsFixed(1)),
        bonusCtrl = TextEditingController(
            text: bonusQty > 0 ? bonusQty.toInt().toString() : '0'),
        baseCostCtrl = TextEditingController(
            text: unitCostBeforeDiscount.toStringAsFixed(2)),
        costBeforeDiscCtrl = TextEditingController(
            text: unitCostBeforeDiscount.toStringAsFixed(2)),
        discPercentCtrl =
            TextEditingController(text: discountPercent.toStringAsFixed(1)),
        marginCtrl =
            TextEditingController(text: profitMarginPercent.toStringAsFixed(1)),
        sellingCtrl =
            TextEditingController(text: sellingPrice.toStringAsFixed(2)),
        batchCtrl = TextEditingController(text: batchNumber);

  static double _round2(double v) =>
      v.isFinite ? double.parse(v.toStringAsFixed(2)) : 0.0;

  double get netUnitCost {
    final discount = (unitCostBeforeDiscount * (discountPercent / 100));
    final net = unitCostBeforeDiscount - discount;
    return net > 0 ? net : 0.0;
  }

  /// Effective cost per single Base Unit (e.g. per 1 Piece when purchasing in Containers).
  double get baseNetUnitCost =>
      unitMultiplier > 0 ? netUnitCost / unitMultiplier : netUnitCost;

  double get lineTotal => _round2(quantity * netUnitCost);

  void dispose() {
    qtyCtrl.dispose();
    bonusCtrl.dispose();
    baseCostCtrl.dispose();
    costBeforeDiscCtrl.dispose();
    discPercentCtrl.dispose();
    marginCtrl.dispose();
    sellingCtrl.dispose();
    batchCtrl.dispose();
  }
}

class _AddPurchaseScreenState extends State<AddPurchaseScreen> {
  final _formKey = GlobalKey<FormState>();
  final ScrollController _hTableScroll = ScrollController();
  bool _showBonusAndDiscount = false;

  Contact? _selectedSupplier;
  BusinessLocation? _selectedLocation;
  PaymentAccount? _selectedPaymentAccount;

  List<Contact> _suppliers = [];
  List<Product> _allProducts = [];
  List<BusinessLocation> _locations = [];
  List<PaymentAccount> _paymentAccounts = [];
  List<Unit> _dbUnits = [];
  final Map<int, List<Unit>> _productUnitsCache = {};
  String? _generalError;

  final List<_PurchaseLineItem> _lineItems = [];

  // General Details
  final TextEditingController _refNoCtrl = TextEditingController();
  DateTime _purchaseDateTime = DateTime.now();
  String _status = 'received'; // 'received', 'pending', 'ordered'
  final TextEditingController _payTermNumberCtrl = TextEditingController();
  String _payTermType = 'days'; // 'days', 'months'
  final TextEditingController _documentCtrl = TextEditingController();

  // Search & Barcode
  final TextEditingController _barcodeSearchCtrl = TextEditingController();
  final FocusNode _barcodeSearchFocusNode = FocusNode();
  final LayerLink _productDropdownLink = LayerLink();
  final GlobalKey _productBoxKey = GlobalKey();
  final Object _productDropdownTapGroup = Object();
  OverlayEntry? _productDropdownOverlay;

  // Modifiers & Taxes
  String _discountType = 'none'; // 'none', 'fixed', 'percentage'
  final TextEditingController _discountAmountCtrl =
      TextEditingController(text: '0');
  double _taxRate = 0.0; // 0, 5, 16, 18
  final TextEditingController _shippingDetailsCtrl = TextEditingController();
  final TextEditingController _shippingChargesCtrl =
      TextEditingController(text: '0');
  final TextEditingController _additionalExpensesCtrl =
      TextEditingController(text: '0');
  final TextEditingController _representativeCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  // Payment
  final TextEditingController _paidAmountCtrl = TextEditingController();
  String _paymentMethod = 'cash'; // 'cash', 'bank_transfer', 'cheque', 'card'
  final TextEditingController _paymentNoteCtrl = TextEditingController();

  bool _loading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadMetadata();
  }

  @override
  void didUpdateWidget(covariant AddPurchaseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refreshPaymentAccounts();
  }

  Future<void> _refreshPaymentAccounts() async {
    try {
      final db = await DatabaseService.initialize();
      final accounts = await db.getPaymentAccounts(activeOnly: true);
      if (!mounted) return;
      setState(() {
        _paymentAccounts = accounts;
        if (_selectedPaymentAccount?.id != null) {
          _selectedPaymentAccount = accounts
                  .where((a) => a.id == _selectedPaymentAccount!.id)
                  .firstOrNull ??
              _selectedPaymentAccount;
        }
      });
    } catch (_) {}
  }

  /// Auto-selects the configured default Payment Account for [_selectedLocation]
  /// and [method]. Returns `null` (None) when no default account is configured,
  /// matching Ultimate POS so purchases never silently deduct POS Cash Drawer.
  PaymentAccount? _resolveDefaultPaymentAccount(String method) {
    if (_paymentAccounts.isEmpty) return null;
    final m = method.trim().toLowerCase();
    if (m == 'advance') return null;
    final locDefaultId = _selectedLocation?.defaultAccountIdForMethod(m);
    if (locDefaultId != null) {
      final exact =
          _paymentAccounts.where((a) => a.id == locDefaultId).firstOrNull;
      if (exact != null) return exact;
    }
    return null;
  }

  @override
  void reassemble() {
    _closeProductDropdown();
    super.reassemble();
  }

  @override
  void dispose() {
    _closeProductDropdown();
    for (final item in _lineItems) {
      item.dispose();
    }
    _hTableScroll.dispose();
    _refNoCtrl.dispose();
    _payTermNumberCtrl.dispose();
    _documentCtrl.dispose();
    _barcodeSearchCtrl.dispose();
    _barcodeSearchFocusNode.dispose();
    _discountAmountCtrl.dispose();
    _shippingDetailsCtrl.dispose();
    _shippingChargesCtrl.dispose();
    _additionalExpensesCtrl.dispose();
    _representativeCtrl.dispose();
    _notesCtrl.dispose();
    _paidAmountCtrl.dispose();
    _paymentNoteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    final db = await DatabaseService.initialize();
    final sups = await db.getContacts(type: 'supplier');
    final prods = await db.getProducts();
    final locs = await db.getBusinessLocations();
    final activeAccounts = await db.getPaymentAccounts(activeOnly: true);
    var accounts = List<PaymentAccount>.from(activeAccounts);
    final editAccId = widget.purchaseToEdit?.paymentAccountId;
    if (editAccId != null && !accounts.any((a) => a.id == editAccId)) {
      final allAccounts = await db.getPaymentAccounts();
      final historicalAcc =
          allAccounts.where((a) => a.id == editAccId).firstOrNull;
      if (historicalAcc != null) {
        accounts.add(historicalAcc);
      }
    }
    final units = await db.getUnits();
    final autoRef = await db.generateNextPurchaseRef();

    if (mounted) {
      setState(() {
        _suppliers = sups;
        _allProducts = prods;
        _locations = locs;
        _paymentAccounts = accounts;
        _dbUnits = units;
        _refNoCtrl.text = autoRef;

        if (locs.isNotEmpty) _selectedLocation = locs.first;
        if (sups.isNotEmpty) _selectedSupplier = sups.first;
        _selectedPaymentAccount = _resolveDefaultPaymentAccount(_paymentMethod);

        final editP = widget.purchaseToEdit;
        if (editP != null) {
          _refNoCtrl.text = editP.refNo;
          _purchaseDateTime =
              DateTime.tryParse(editP.purchaseDate.replaceFirst(' ', 'T')) ??
                  DateTime.tryParse(editP.createdAt.replaceFirst(' ', 'T')) ??
                  DateTime.now();
          _status = editP.status.toLowerCase();
          if (editP.supplierId != null) {
            _selectedSupplier =
                sups.where((s) => s.id == editP.supplierId).firstOrNull ??
                    _selectedSupplier;
          }
          _selectedLocation =
              locs.where((l) => l.id == editP.locationId).firstOrNull ??
                  _selectedLocation;
          if (editP.paymentAccountId != null) {
            _selectedPaymentAccount = accounts
                    .where((a) => a.id == editP.paymentAccountId)
                    .firstOrNull ??
                _selectedPaymentAccount;
          }
          _payTermNumberCtrl.text = editP.payTermNumber?.toString() ?? '';
          _payTermType =
              editP.payTermType.isNotEmpty ? editP.payTermType : 'days';
          _documentCtrl.text = editP.documentPath;
          _discountType = editP.discountType;
          _taxRate = editP.taxRate;
          _shippingChargesCtrl.text = editP.shippingCharges > 0
              ? editP.shippingCharges.toStringAsFixed(2)
              : '0';
          _shippingDetailsCtrl.text = editP.shippingDetails;
          _additionalExpensesCtrl.text = editP.additionalExpenses > 0
              ? editP.additionalExpenses.toStringAsFixed(2)
              : '0';
          _notesCtrl.text = editP.note;
          _representativeCtrl.text = editP.representativeName;
          _paymentMethod = editP.paymentMethod;
          _paymentNoteCtrl.text = editP.paymentNote;

          _lineItems.clear();
          double goodsSum = 0.0;
          for (final raw in editP.getItems()) {
            final pid = raw['product_id'] as int?;
            final matchedProd = pid != null
                ? prods.where((p) => p.id == pid).firstOrNull
                : null;
            final netCost = (raw['purchase_price'] as num?)?.toDouble() ??
                (raw['unit_cost'] as num?)?.toDouble() ??
                0.0;
            final unitCostBeforeDisc =
                (raw['unit_cost_before_discount'] as num?)?.toDouble() ??
                    netCost;
            final discPct =
                (raw['discount_percent'] as num?)?.toDouble() ?? 0.0;
            final rawMult = (raw['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
            final safeEditMult = rawMult > 0 ? rawMult : 1.0;
            final baseNetCost = netCost / safeEditMult;
            final sellPrice = (raw['selling_price'] as num?)?.toDouble() ??
                matchedProd?.sellingPrice ??
                (baseNetCost * 1.25);
            final margin = (raw['profit_margin'] as num?)?.toDouble() ??
                (baseNetCost > 0
                    ? (((sellPrice - baseNetCost) / baseNetCost) * 100)
                    : 25.0);
            final qty = (raw['quantity'] as num?)?.toDouble() ?? 1.0;
            final bonusQty = (raw['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
            final prod = matchedProd ??
                Product(
                  id: pid,
                  name: raw['product_name']?.toString() ?? 'Product',
                  sku: raw['sku']?.toString() ?? '',
                  barcode: raw['sku']?.toString() ?? '',
                  categoryName: 'General',
                  purchasePrice: netCost,
                  sellingPrice: sellPrice,
                  stockQuantity: 0.0,
                );
            final line = _PurchaseLineItem(
              product: prod,
              quantity: qty,
              bonusQty: bonusQty,
              unitCostBeforeDiscount: unitCostBeforeDisc,
              discountPercent: discPct,
              profitMarginPercent: margin,
              sellingPrice: sellPrice,
              batchNumber:
                  (raw['batch_number'] ?? raw['lot_number'])?.toString() ?? '',
              expDate:
                  (raw['expiry_date'] ?? raw['exp_date'])?.toString() ?? '',
            );
            line.mfgDate = raw['manufacturing_date']?.toString() ?? '';
            line.variationId = (raw['variation_id'] as num?)?.toInt();
            line.unitMultiplier =
                (raw['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
            line.baseCostCtrl.text = line.baseNetUnitCost.toStringAsFixed(2);
            if (bonusQty > 0 || discPct > 0) {
              _showBonusAndDiscount = true;
            }
            line.unitName = raw['unit_name']?.toString() ?? '';
            line.receivedQuantity =
                (raw['received_quantity'] as num?)?.toDouble();
            line.serials =
                (raw['serials'] as List?)?.map((e) => e.toString()).toList() ??
                    [];
            line.startSerial = raw['start_serial']?.toString() ?? '';
            line.endSerial = raw['end_serial']?.toString() ?? '';
            line.warrantyMonths =
                (raw['warranty_months'] as num?)?.toInt() ?? 0;
            goodsSum += line.lineTotal;
            _lineItems.add(line);
          }

          if (_discountType == 'percentage' && goodsSum > 0) {
            final pct = (editP.discountAmount / goodsSum) * 100;
            _discountAmountCtrl.text = pct.toStringAsFixed(2);
          } else if (editP.discountAmount > 0) {
            _discountAmountCtrl.text = editP.discountAmount.toStringAsFixed(2);
          } else {
            _discountAmountCtrl.text = '0';
          }
          _paidAmountCtrl.text = editP.paidAmount.toStringAsFixed(2);
        }
        _loading = false;
      });
    }
  }

  // ================= Calculations =================
  static double _round2(double v) =>
      v.isFinite ? double.parse(v.toStringAsFixed(2)) : 0.0;

  double get _totalGoodsSubtotal =>
      _round2(_lineItems.fold(0.0, (sum, it) => sum + it.lineTotal));
  double get _totalUnitsCount =>
      _lineItems.fold(0.0, (sum, it) => sum + it.quantity);
  double get _totalBaseUnitsCount => _lineItems.fold(
      0.0,
      (sum, it) =>
          sum +
          (it.quantity * (it.unitMultiplier > 0 ? it.unitMultiplier : 1.0)));

  double get _orderDiscountCalculated {
    final val = InputValidators.parseAmount(_discountAmountCtrl.text);
    final maxDisc = _totalGoodsSubtotal > 0 ? _totalGoodsSubtotal : 0.0;
    if (_discountType == 'fixed') {
      return _round2(val.clamp(0.0, maxDisc));
    } else if (_discountType == 'percentage') {
      return _round2((maxDisc * (val / 100)).clamp(0.0, maxDisc));
    }
    return 0.0;
  }

  double get _orderTaxCalculated {
    final netAfterDiscount = _totalGoodsSubtotal - _orderDiscountCalculated;
    if (netAfterDiscount <= 0 || _taxRate <= 0) return 0.0;
    return _round2(netAfterDiscount * (_taxRate / 100));
  }

  double get _shippingCharges =>
      InputValidators.parseAmount(_shippingChargesCtrl.text);
  double get _additionalExpenses =>
      InputValidators.parseAmount(_additionalExpensesCtrl.text);

  double get _grandTotal {
    final total = _totalGoodsSubtotal -
        _orderDiscountCalculated +
        _orderTaxCalculated +
        _shippingCharges +
        _additionalExpenses;
    return total > 0 ? _round2(total) : 0.0;
  }

  double get _amountPaid {
    final text = _paidAmountCtrl.text.trim();
    if (text.isEmpty) return 0.0;
    return InputValidators.parseAmount(text);
  }

  double get _balanceDue =>
      _grandTotal > _amountPaid ? _round2(_grandTotal - _amountPaid) : 0.0;

  DateTime? get _calculatedDueDate {
    final termNum = int.tryParse(_payTermNumberCtrl.text.trim());
    if (termNum == null || termNum <= 0) return null;
    if (_payTermType == 'months') {
      return DateTime(_purchaseDateTime.year, _purchaseDateTime.month + termNum,
          _purchaseDateTime.day);
    } else {
      return _purchaseDateTime.add(Duration(days: termNum));
    }
  }

  void _recalcPaidAmount({bool forceFull = false, bool notify = true}) {
    final isEditingExisting = widget.purchaseToEdit != null;
    if ((!isEditingExisting && forceFull) ||
        _paidAmountCtrl.text.trim().isEmpty) {
      _paidAmountCtrl.text = _grandTotal.toStringAsFixed(2);
    }
    if (notify) {
      setState(() {});
    }
  }

  // ================= Item Operations =================
  void _addProductToBill(Product p) {
    final existingIndex = _lineItems.indexWhere((it) => it.product.id == p.id);
    if (existingIndex >= 0) {
      setState(() {
        final it = _lineItems[existingIndex];
        it.quantity += 1.0;
        it.qtyCtrl.text = it.quantity % 1 == 0
            ? it.quantity.toInt().toString()
            : it.quantity.toStringAsFixed(1);
        _recalcPaidAmount(forceFull: true, notify: false);
      });
      return;
    }

    final cost = p.purchasePrice > 0 ? p.purchasePrice : 100.0;
    final selling = p.sellingPrice > 0 ? p.sellingPrice : (cost * 1.25);
    final margin = cost > 0 ? (((selling - cost) / cost) * 100) : 25.0;

    final item = _PurchaseLineItem(
      product: p,
      quantity: 1.0,
      unitCostBeforeDiscount: cost,
      discountPercent: 0.0,
      profitMarginPercent: margin,
      sellingPrice: selling,
      batchNumber: p.batchNumber ?? '',
      expDate: p.isExpirable ? (p.expiryDate ?? '') : '',
    )..unitName = p.unit;

    setState(() {
      _lineItems.add(item);
      _recalcPaidAmount(forceFull: true, notify: false);
    });
  }

  String _baseUnitShort(Product p) {
    final trimmed = p.unit.trim();
    if (trimmed.contains('(') && trimmed.contains(')')) {
      return trimmed.split('(').last.replaceAll(')', '').trim();
    }
    return trimmed.isNotEmpty ? trimmed : 'Pc';
  }

  List<Unit> _buildSyncUnitsFallback(Product p) {
    final baseShort = _baseUnitShort(p);
    final units = <Unit>[
      Unit(
        id: 0,
        actualName: p.unit.trim().isNotEmpty ? p.unit.trim() : 'Piece (Pc)',
        shortName: baseShort,
        allowDecimal: _allowsDecimalForProduct(p),
        baseUnitMultiplier: 1.0,
      ),
    ];
    final secUnits = p.secondaryUnits;
    if (secUnits.isNotEmpty) {
      for (final sec in secUnits) {
        final mult = sec.resolveBaseMultiplier(secUnits);
        units.add(
          Unit(
            id: -(units.length),
            actualName: sec.formatUnitLabel(secUnits, baseShort),
            shortName: sec.shortName.isNotEmpty ? sec.shortName : sec.unitName,
            allowDecimal: sec.allowDecimal,
            baseUnitMultiplier: mult,
          ),
        );
      }
    } else if ((p.secondaryUnit != null &&
            p.secondaryUnit!.trim().isNotEmpty) &&
        p.packSize > 1.0) {
      final packFmt = p.packSize % 1 == 0
          ? p.packSize.toInt().toString()
          : p.packSize.toStringAsFixed(2);
      units.add(
        Unit(
          id: -1,
          actualName: '${p.secondaryUnit} ($packFmt $baseShort)',
          shortName: p.secondaryUnit!,
          allowDecimal: false,
          baseUnitMultiplier: p.packSize,
        ),
      );
    } else {
      for (final dbU in _dbUnits) {
        if (dbU.baseUnitId != null && dbU.baseUnitMultiplier > 1.0) {
          final matchesBase = _dbUnits.any((b) =>
              b.id == dbU.baseUnitId &&
              (b.actualName.toLowerCase() == p.unit.toLowerCase() ||
                  '${b.actualName} (${b.shortName})'.toLowerCase() ==
                      p.unit.toLowerCase()));
          if (matchesBase) {
            units.add(dbU);
          }
        }
      }
    }
    return units;
  }

  List<Unit> _getLineUnits(_PurchaseLineItem it) {
    final pid = it.product.id;
    if (pid != null && _productUnitsCache.containsKey(pid)) {
      final cached = _productUnitsCache[pid]!;
      if (cached.isNotEmpty) return cached;
    }
    final built = _buildSyncUnitsFallback(it.product);
    if (pid != null) {
      _productUnitsCache[pid] = built;
    }
    return built;
  }

  String _unitOptionKey(Unit u) =>
      '${u.actualName}|${u.baseUnitMultiplier.toStringAsFixed(4)}';

  Unit _resolveSelectedUnitForLine(_PurchaseLineItem it, List<Unit> units) {
    if (units.isEmpty) {
      return Unit(
        actualName: it.product.unit,
        shortName: _baseUnitShort(it.product),
        allowDecimal: _allowsDecimalForProduct(it.product),
        baseUnitMultiplier: 1.0,
      );
    }
    if (it.unitName.trim().isNotEmpty) {
      final byExactName = units.where(
        (u) => u.actualName.toLowerCase() == it.unitName.trim().toLowerCase(),
      );
      if (byExactName.isNotEmpty) return byExactName.first;
    }
    final byMult = units.where(
      (u) => (u.baseUnitMultiplier - it.unitMultiplier).abs() < 0.0001,
    );
    if (byMult.isNotEmpty) return byMult.first;
    return units.first;
  }

  void _changeLineUnit(_PurchaseLineItem it, Unit selected) {
    final oldMult = it.unitMultiplier > 0 ? it.unitMultiplier : 1.0;
    final newMult =
        selected.baseUnitMultiplier > 0 ? selected.baseUnitMultiplier : 1.0;
    setState(() {
      if ((newMult - oldMult).abs() > 0.0001 && it.unitCostBeforeDiscount > 0) {
        it.unitCostBeforeDiscount =
            _round2(it.unitCostBeforeDiscount * (newMult / oldMult));
        it.costBeforeDiscCtrl.text =
            it.unitCostBeforeDiscount.toStringAsFixed(2);
      }
      it.unitMultiplier = newMult;
      it.unitName = selected.actualName;
      it.baseCostCtrl.text = it.baseNetUnitCost.toStringAsFixed(2);

      final allowDec = _allowsDecimalForLine(it);
      final qStr = it.qtyCtrl.text.trim();
      final q = double.tryParse(qStr);
      if (q != null &&
          q > 0 &&
          (allowDec || (!qStr.contains('.') && q == q.roundToDouble()))) {
        it.qtyError = null;
      }
      _recalcPaidAmount(forceFull: true, notify: false);
    });
  }

  Future<void> _showEditBaseUnitCostDialog(_PurchaseLineItem it) async {
    final mult = it.unitMultiplier > 0 ? it.unitMultiplier : 1.0;
    final cur = widget.settings.currencySymbol;
    final ctrl = TextEditingController(
      text: it.baseNetUnitCost > 0 ? it.baseNetUnitCost.toStringAsFixed(2) : '',
    );
    final applied = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final parsed = double.tryParse(ctrl.text.trim()) ?? 0.0;
          final packNet = _round2(parsed * mult);
          final multLabel =
              mult == mult.roundToDouble() ? mult.toInt().toString() : '$mult';
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            title: Text(
              'Set Single ${it.product.unit} Cost',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${it.product.name} (${it.unitName.isNotEmpty ? it.unitName : 'Pack'} = $multLabel ${it.product.unit})',
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Cost per 1 ${it.product.unit} ($cur)',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setDlg(() {}),
                    onSubmitted: (_) {
                      final v = double.tryParse(ctrl.text.trim());
                      if (v != null && v >= 0) Navigator.pop(ctx, v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Pack Cost ($multLabel × ${cur.trim()} ${parsed.toStringAsFixed(2)}): ${CurrencyFormatter.exact((packNet).toDouble(), currency: cur)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF059669),
                      ),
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
                onPressed: () {
                  final v = double.tryParse(ctrl.text.trim());
                  if (v != null && v >= 0) Navigator.pop(ctx, v);
                },
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
    if (applied == null || !mounted) return;
    setState(() {
      final discFactor = (1.0 - (it.discountPercent / 100.0)).clamp(0.01, 1.0);
      final grossPack = _round2((applied * mult) / discFactor);
      it.unitCostBeforeDiscount = grossPack;
      it.costBeforeDiscCtrl.text = grossPack.toStringAsFixed(2);
      it.baseCostCtrl.text = applied.toStringAsFixed(2);
      if (applied > 0) {
        if (it.profitMarginPercent > 0) {
          final sell = _round2(applied * (1 + (it.profitMarginPercent / 100)));
          it.sellingPrice = sell;
          it.sellingCtrl.text = sell.toStringAsFixed(2);
        } else if (it.sellingPrice < applied) {
          it.sellingPrice = applied;
          it.sellingCtrl.text = applied.toStringAsFixed(2);
        }
      }
      _recalcPaidAmount(forceFull: true, notify: false);
    });
  }

  void _closeProductDropdown() {
    final entry = _productDropdownOverlay;
    _productDropdownOverlay = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  /// Optimal String Alignment distance so minor typos (e.g. "login" vs "longi")
  /// still surface matching catalog products in the search dropdown.
  int _osaDistance(String a, String b) {
    final m = a.length;
    final n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;
    final d = List.generate(m + 1, (_) => List<int>.filled(n + 1, 0));
    for (var i = 0; i <= m; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var val = d[i - 1][j] + 1;
        if (d[i][j - 1] + 1 < val) val = d[i][j - 1] + 1;
        if (d[i - 1][j - 1] + cost < val) val = d[i - 1][j - 1] + cost;
        if (i > 1 &&
            j > 1 &&
            a[i - 1] == b[j - 2] &&
            a[i - 2] == b[j - 1] &&
            d[i - 2][j - 2] + 1 < val) {
          val = d[i - 2][j - 2] + 1;
        }
        d[i][j] = val;
      }
    }
    return d[m][n];
  }

  List<Product> _findMatchingProducts(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return [];

    final tokens =
        clean.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final scored = <({Product p, int score})>[];

    for (final p in _allProducts) {
      final name = p.name.toLowerCase();
      final sku = p.sku.toLowerCase();
      final barcode = p.barcode.toLowerCase();
      final combined = '$name $sku $barcode';

      if (barcode == clean || sku == clean || name == clean) {
        scored.add((p: p, score: 0));
      } else if (name.startsWith(clean) ||
          sku.startsWith(clean) ||
          barcode.startsWith(clean)) {
        scored.add((p: p, score: 1));
      } else if (name.contains(clean) ||
          sku.contains(clean) ||
          barcode.contains(clean)) {
        scored.add((p: p, score: 2));
      } else if (tokens.every((t) => combined.contains(t))) {
        scored.add((p: p, score: 3));
      } else if (clean.length >= 4 && !clean.contains(' ')) {
        final words =
            combined.split(RegExp(r'[\s\-_/]+')).where((w) => w.length >= 3);
        var bestDist = 99;
        for (final w in words) {
          if ((w.length - clean.length).abs() <= 2) {
            final dist = _osaDistance(clean, w);
            if (dist < bestDist) bestDist = dist;
          }
        }
        if (bestDist <= 2) {
          scored.add((p: p, score: 4 + bestDist));
        }
      }
    }

    scored.sort((a, b) => a.score.compareTo(b.score));
    return scored.map((e) => e.p).toList();
  }

  void _showOrUpdateProductDropdown() {
    if (!mounted) return;
    final q = _barcodeSearchCtrl.text.trim();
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
    final width = box?.size.width ?? 480.0;
    final fieldHeight = box?.size.height ?? 44.0;
    final topLeft = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final spaceBelow = screenHeight - (topLeft.dy + fieldHeight);
    final spaceAbove = topLeft.dy;
    final openUpward = spaceBelow < 180 && spaceAbove > spaceBelow;
    final maxMenuHeight =
        ((openUpward ? spaceAbove : spaceBelow) - 16).clamp(140.0, 320.0);

    _productDropdownOverlay = OverlayEntry(
      builder: (overlayCtx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1E293B) : Colors.white;
        final borderCol =
            isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
        final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
        final textSecondary =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        final matches = _findMatchingProducts(_barcodeSearchCtrl.text);

        return Positioned(
          width: width,
          child: CompositedTransformFollower(
            link: _productDropdownLink,
            showWhenUnlinked: false,
            targetAnchor: openUpward ? Alignment.topLeft : Alignment.bottomLeft,
            followerAnchor:
                openUpward ? Alignment.bottomLeft : Alignment.topLeft,
            offset: Offset(0, openUpward ? -4 : 4),
            child: TapRegion(
              groupId: _productDropdownTapGroup,
              onTapOutside: (_) => _closeProductDropdown(),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _closeProductDropdown,
                },
                child: Material(
                  elevation: 10,
                  borderRadius: BorderRadius.circular(10),
                  color: bg,
                  child: Container(
                    constraints: BoxConstraints(maxHeight: maxMenuHeight),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderCol),
                    ),
                    child: matches.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              PosLocalization.tr(
                                'No matching products found',
                                settings: widget.settings,
                              ),
                              style:
                                  TextStyle(fontSize: 13, color: textSecondary),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shrinkWrap: true,
                            itemCount: matches.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              color: borderCol.withValues(alpha: 0.4),
                            ),
                            itemBuilder: (_, idx) {
                              final p = matches[idx];
                              final stockColor = p.stockQuantity <= 0
                                  ? const Color(0xFFEF4444)
                                  : (p.stockQuantity <= p.alertQuantity
                                      ? const Color(0xFFD97706)
                                      : const Color(0xFF10B981));
                              return InkWell(
                                onTap: () {
                                  _barcodeSearchCtrl.clear();
                                  _closeProductDropdown();
                                  _addProductToBill(p);
                                  if (mounted &&
                                      _barcodeSearchFocusNode.canRequestFocus) {
                                    _barcodeSearchFocusNode.requestFocus();
                                  }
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
                                        CurrencyFormatter.exact(
                                          p.purchasePrice,
                                          currency:
                                              '${widget.settings.currencySymbol} ',
                                        ),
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

  void _onQuickSearch(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return;

    final matches = _findMatchingProducts(query);
    if (matches.isNotEmpty) {
      _addProductToBill(matches.first);
      _barcodeSearchCtrl.clear();
      _closeProductDropdown();
      setState(() {});
      _barcodeSearchFocusNode.requestFocus();
    } else {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text('No product matched barcode/SKU: "$query"'),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _openProductCatalog() {
    showDialog(
      context: context,
      builder: (ctx) => ProductSearchDialog(
        products: _allProducts,
        selectedProduct: null,
        currencySymbol: widget.settings.currencySymbol,
        onProductSelected: (p) => _addProductToBill(p),
      ),
    );
  }

  Future<void> _openQuickAddProduct() async {
    final newProduct = await showDialog<Product>(
      context: context,
      builder: (_) => QuickAddProductDialog(settings: widget.settings),
    );
    if (newProduct != null) {
      setState(() {
        _allProducts.insert(0, newProduct);
      });
      _addProductToBill(newProduct);
    }
  }

  Future<void> _openQuickAddSupplier() async {
    final newSup = await showDialog<Contact>(
      context: context,
      builder: (_) => QuickAddSupplierDialog(settings: widget.settings),
    );
    if (newSup != null) {
      setState(() {
        _suppliers.insert(0, newSup);
        _selectedSupplier = newSup;
      });
    }
  }

  Future<void> _pickDate() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _purchaseDateTime,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (pickedDate != null) {
      if (!mounted) return;
      final pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(_purchaseDateTime),
      );
      setState(() {
        _purchaseDateTime = DateTime(
          pickedDate.year,
          pickedDate.month,
          pickedDate.day,
          pickedTime?.hour ?? _purchaseDateTime.hour,
          pickedTime?.minute ?? _purchaseDateTime.minute,
        );
      });
    }
  }

  Future<void> _pickLineDate(_PurchaseLineItem item, bool isExpiry) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: isExpiry ? now.add(const Duration(days: 365)) : now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      final formatted = DateFormat('yyyy-MM-dd').format(picked);
      setState(() {
        if (isExpiry) {
          item.expDate = formatted;
        } else {
          item.mfgDate = formatted;
        }
      });
    }
  }

  void _openLotSerialRangeDialog(_PurchaseLineItem it) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lotCtrl = TextEditingController(
      text: it.batchCtrl.text.isNotEmpty
          ? it.batchCtrl.text
          : 'PLT-${DateTime.now().year}-01',
    );
    final startCtrl = TextEditingController(
      text: it.startSerial.isNotEmpty ? it.startSerial : 'CS-550-00101',
    );
    final countCtrl = TextEditingController(
      text: it.quantity > 0 ? it.quantity.toInt().toString() : '36',
    );
    final endCtrl = TextEditingController(
      text: it.endSerial.isNotEmpty
          ? it.endSerial
          : SerialHelper.calculateEndSerial(
              startCtrl.text, int.tryParse(countCtrl.text) ?? 36),
    );
    int selectedWarranty = it.warrantyMonths > 0 ? it.warrantyMonths : 144;
    String? lotError;
    String? countError;
    String? startError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final count = int.tryParse(countCtrl.text.trim()) ?? 0;
          final previewSerials =
              SerialHelper.generateRange(startCtrl.text.trim(), count);

          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: 520,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF4F46E5).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.solar_power_rounded,
                            color: Color(0xFF4F46E5), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Solar Pallet & Serial Range Tracker',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 16),
                            ),
                            Text(
                              PosLocalization.trParams(
                                  '{name} — Pallet & Serial Range',
                                  {'name': it.product.name},
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: lotCtrl,
                          onChanged: (_) {
                            if (lotError != null) {
                              setDlgState(() => lotError = null);
                            }
                          },
                          decoration: InputDecoration(
                            labelText:
                                '${PosLocalization.tr('Pallet / Lot No.', settings: widget.settings)} *',
                            hintText: 'e.g. PLT-LONG-550-A1',
                            prefixIcon: const Icon(Icons.inventory_2_outlined,
                                size: 18),
                            isDense: true,
                            errorText: lotError,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 140,
                        child: TextField(
                          controller: countCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: InputValidators.integerFormatters,
                          decoration: InputDecoration(
                            labelText: 'Panels Qty *',
                            hintText: '36',
                            prefixIcon:
                                const Icon(Icons.numbers_rounded, size: 18),
                            isDense: true,
                            errorText: countError,
                          ),
                          onChanged: (val) {
                            countError = null;
                            final cnt = int.tryParse(val.trim()) ?? 0;
                            if (cnt > 0) {
                              endCtrl.text = SerialHelper.calculateEndSerial(
                                  startCtrl.text.trim(), cnt);
                            }
                            setDlgState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: startCtrl,
                          decoration: InputDecoration(
                            labelText:
                                '${PosLocalization.tr('Start Serial', settings: widget.settings)} *',
                            hintText: 'e.g. LR5-72HBD-550M-2401001',
                            prefixIcon:
                                const Icon(Icons.barcode_reader, size: 18),
                            isDense: true,
                            errorText: startError,
                          ),
                          onChanged: (val) {
                            startError = null;
                            final cnt =
                                int.tryParse(countCtrl.text.trim()) ?? 0;
                            if (cnt > 0) {
                              endCtrl.text = SerialHelper.calculateEndSerial(
                                  val.trim(), cnt);
                            }
                            setDlgState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: endCtrl,
                          decoration: InputDecoration(
                            labelText:
                                '${PosLocalization.tr('End Serial', settings: widget.settings)} *',
                            hintText: 'e.g. LR5-72HBD-550M-2401036',
                            prefixIcon: const Icon(Icons.check_circle_outline,
                                size: 18),
                            isDense: true,
                          ),
                          onChanged: (val) {
                            final cnt = SerialHelper.calculateCount(
                                startCtrl.text.trim(), val.trim());
                            if (cnt > 0) {
                              countCtrl.text = cnt.toString();
                            }
                            setDlgState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SmartMenuDropdown<int>(
                    value: selectedWarranty,
                    items: const [144, 300, 60, 120, 12],
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Warranty Period',
                          settings: widget.settings),
                      prefixIcon:
                          const Icon(Icons.verified_user_outlined, size: 18),
                      isDense: true,
                    ),
                    labelBuilder: (val) => switch (val) {
                      144 => '12 Years (144 Mos) - Product Warranty',
                      300 => '25 Years (300 Mos) - Performance Warranty',
                      60 => '5 Years (60 Mos) - Inverter Warranty',
                      120 => '10 Years (120 Mos) - Inverter / Battery',
                      _ => '1 Year (12 Mos) - Standard',
                    },
                    onChanged: (val) =>
                        setDlgState(() => selectedWarranty = val),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFCBD5E1)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Preview Generated Sequence (${previewSerials.length} Panels):',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          previewSerials.length <= 4
                              ? previewSerials.join(', ')
                              : '${previewSerials.take(2).join(', ')} ... ➔ ... ${previewSerials.reversed.take(2).toList().reversed.join(', ')}',
                          style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4F46E5)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                        ),
                        icon: const Icon(Icons.check, size: 16),
                        label: const Text('Apply Lot & Serials'),
                        onPressed: () {
                          final lot = lotCtrl.text.trim();
                          final start = startCtrl.text.trim();
                          final end = endCtrl.text.trim();
                          final cnt = int.tryParse(countCtrl.text.trim()) ?? 0;
                          if (lot.isEmpty || start.isEmpty || cnt <= 0) {
                            setDlgState(() {
                              lotError = lot.isEmpty
                                  ? 'Pallet/Lot No. required'
                                  : null;
                              startError = start.isEmpty
                                  ? 'Start serial required'
                                  : null;
                              countError = cnt <= 0 ? 'Qty > 0' : null;
                            });
                            return;
                          }

                          final generated =
                              SerialHelper.generateRange(start, cnt);
                          setState(() {
                            it.batchCtrl.text = lot;
                            it.batchNumber = lot;
                            it.startSerial = start;
                            it.endSerial = end.isNotEmpty
                                ? end
                                : (generated.isNotEmpty
                                    ? generated.last
                                    : start);
                            it.quantity = cnt.toDouble();
                            it.qtyCtrl.text = cnt.toString();
                            it.serials = generated;
                            it.warrantyMonths = selectedWarranty;
                            _recalcPaidAmount(forceFull: true);
                          });
                          Navigator.pop(ctx);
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

  bool _allowsDecimalForLine(_PurchaseLineItem it) {
    final units = _getLineUnits(it);
    final selected = _resolveSelectedUnitForLine(it, units);
    return selected.allowDecimal;
  }

  bool _allowsDecimalForProduct(Product product) {
    final target = product.unit.toLowerCase().trim();
    for (final u in _dbUnits) {
      final a = u.actualName.toLowerCase().trim();
      final s = u.shortName.toLowerCase().trim();
      if (target == a || target == s || target == '$a ($s)') {
        return u.allowDecimal;
      }
    }
    return target.contains('kg') ||
        target.contains('kilo') ||
        target.contains('gram') ||
        target.contains('gm') ||
        target.contains('liter') ||
        target.contains('litre') ||
        target.contains('ltr') ||
        target.contains('ml') ||
        target.contains('meter') ||
        target.contains('mtr');
  }

  // ================= Save Purchase =================
  Future<void> _savePurchase({bool andPrint = false}) async {
    setState(() => _generalError = null);

    if (_selectedSupplier == null) {
      setState(() => _generalError = 'Please select a supplier.');
      return;
    }

    if (_lineItems.isEmpty) {
      setState(() =>
          _generalError = 'Please add at least one product item to restock.');
      return;
    }

    bool hasLineFieldError = false;
    for (final it in _lineItems) {
      final allowDec = _allowsDecimalForLine(it);
      final rawQty = it.qtyCtrl.text.trim();
      final parsedQty = double.tryParse(rawQty);
      if (rawQty.isEmpty || parsedQty == null || parsedQty <= 0) {
        it.qtyError = 'Qty > 0';
        hasLineFieldError = true;
      } else if (!allowDec &&
          (rawQty.contains('.') || parsedQty != parsedQty.roundToDouble())) {
        it.qtyError = 'No decimals';
        hasLineFieldError = true;
      } else {
        it.qtyError = null;
      }

      final rawBonus = it.bonusCtrl.text.trim();
      final parsedBonus = rawBonus.isEmpty ? 0.0 : double.tryParse(rawBonus);
      if (rawBonus.isNotEmpty && (parsedBonus == null || parsedBonus < 0)) {
        it.bonusError = 'Invalid';
        hasLineFieldError = true;
      } else if (rawBonus.isNotEmpty &&
          !allowDec &&
          (rawBonus.contains('.') ||
              parsedBonus! != parsedBonus.roundToDouble())) {
        it.bonusError = 'No decimals';
        hasLineFieldError = true;
      } else {
        it.bonusError = null;
      }
    }
    if (hasLineFieldError) {
      setState(() {});
      return;
    }

    final invalidCostItem = _lineItems.cast<_PurchaseLineItem?>().firstWhere(
          (it) =>
              it!.unitCostBeforeDiscount < 0 ||
              it.discountPercent < 0 ||
              it.discountPercent > 100,
          orElse: () => null,
        );
    if (invalidCostItem != null) {
      setState(() => _generalError =
          'Invalid purchase cost or discount for "${invalidCostItem.product.name}". Cost must be >= 0 and discount must be 0–100%.');
      return;
    }

    if (_shippingCharges < 0 || _additionalExpenses < 0) {
      setState(() => _generalError =
          'Shipping charges and additional expenses cannot be negative.');
      return;
    }

    final belowCostItem = _lineItems.cast<_PurchaseLineItem?>().firstWhere(
          (it) => it!.sellingPrice > 0 && it.sellingPrice < it.baseNetUnitCost,
          orElse: () => null,
        );
    if (belowCostItem != null) {
      final sym = '${widget.settings.currencySymbol} ';
      setState(() => _generalError =
          'Loss Guard Warning: "${belowCostItem.product.name}" selling price (${CurrencyFormatter.exact(belowCostItem.sellingPrice, currency: sym, settings: widget.settings)}) is less than purchase cost (${CurrencyFormatter.exact(belowCostItem.baseNetUnitCost, currency: sym, settings: widget.settings)})! Please increase selling price to avoid losses.');
      return;
    }

    if (_amountPaid < 0) {
      setState(() => _generalError = 'Paid amount cannot be negative.');
      return;
    }

    if (_amountPaid > _grandTotal + 0.01) {
      final sym = '${widget.settings.currencySymbol} ';
      setState(() => _generalError =
          'Paid amount (${CurrencyFormatter.exact(_amountPaid, currency: sym, settings: widget.settings)}) exceeds grand total (${CurrencyFormatter.exact(_grandTotal, currency: sym, settings: widget.settings)}).');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final db = await DatabaseService.initialize();
      final total = _grandTotal;
      final paid = _amountPaid;
      final paymentStatus = Money.gte(paid, total)
          ? 'paid'
          : (Money.gt(paid, 0) ? 'partial' : 'due');
      final dateStr =
          DateFormat('yyyy-MM-dd HH:mm:ss').format(_purchaseDateTime);

      final itemsPayload = _lineItems.map((it) {
        return {
          'product_id': it.product.id,
          if (it.variationId != null) 'variation_id': it.variationId,
          'product_name': it.product.name,
          'sku': it.product.sku,
          'quantity': it.quantity,
          'bonus_quantity': it.bonusQty,
          'unit_name': it.unitName.isNotEmpty ? it.unitName : it.product.unit,
          'unit_multiplier': it.unitMultiplier,
          if (it.receivedQuantity != null)
            'received_quantity': it.receivedQuantity,
          'unit_cost_before_discount': it.unitCostBeforeDiscount,
          'discount_percent': it.discountPercent,
          'purchase_price': it.netUnitCost,
          'profit_margin': it.profitMarginPercent,
          'selling_price': it.sellingPrice,
          'subtotal': it.lineTotal,
          'batch_number': it.batchNumber.trim(),
          'manufacturing_date': it.mfgDate,
          'expiry_date': it.expDate,
          'serials': it.serials,
          'start_serial': it.startSerial,
          'end_serial': it.endSerial,
          'warranty_months': it.warrantyMonths,
        };
      }).toList();

      final ref = _refNoCtrl.text.trim().isNotEmpty
          ? _refNoCtrl.text.trim()
          : await db.generateNextPurchaseRef();

      final isEdit =
          widget.purchaseToEdit != null && widget.purchaseToEdit!.id != null;
      final purchase = Purchase(
        id: widget.purchaseToEdit?.id,
        refNo: ref,
        supplierId: _selectedSupplier!.id,
        supplierName: _selectedSupplier!.name,
        locationId: _selectedLocation?.id ?? 1,
        locationName: _selectedLocation?.name ?? 'Main Branch HQ',
        totalAmount: total,
        paidAmount: paid,
        status: _status,
        paymentStatus: paymentStatus,
        createdAt: isEdit ? widget.purchaseToEdit!.createdAt : dateStr,
        purchaseDate: dateStr,
        note: _notesCtrl.text.trim(),
        itemsJson: jsonEncode(itemsPayload),
        discountType: _discountType,
        discountAmount: _orderDiscountCalculated,
        taxRate: _taxRate,
        taxAmount: _orderTaxCalculated,
        shippingCharges: _shippingCharges,
        shippingDetails: _shippingDetailsCtrl.text.trim(),
        additionalExpenses: _additionalExpenses,
        paymentMethod: _paymentMethod,
        paymentAccountId: _selectedPaymentAccount?.id,
        paymentNote: _paymentNoteCtrl.text.trim(),
        payTermNumber: int.tryParse(_payTermNumberCtrl.text.trim()),
        payTermType: _payTermType,
        documentPath: _documentCtrl.text.trim(),
        representativeName: _representativeCtrl.text.trim(),
        isPurchaseOrder: widget.purchaseToEdit?.isPurchaseOrder ?? false,
        convertedFromPoId: widget.purchaseToEdit?.convertedFromPoId,
      );

      late final int purchaseId;
      if (isEdit) {
        await db.updatePurchase(purchase: purchase, items: itemsPayload);
        purchaseId = purchase.id!;
      } else {
        purchaseId =
            await db.createPurchase(purchase: purchase, items: itemsPayload);
      }

      widget.onPurchaseSaved();

      if (mounted) {
        if (andPrint) {
          final savedPurchase = Purchase(
            id: purchaseId,
            refNo: purchase.refNo,
            supplierId: purchase.supplierId,
            supplierName: purchase.supplierName,
            locationId: purchase.locationId,
            locationName: purchase.locationName,
            totalAmount: purchase.totalAmount,
            paidAmount: purchase.paidAmount,
            status: purchase.status,
            paymentStatus: purchase.paymentStatus,
            createdAt: purchase.createdAt,
            purchaseDate: purchase.purchaseDate,
            note: purchase.note,
            itemsJson: purchase.itemsJson,
            discountType: purchase.discountType,
            discountAmount: purchase.discountAmount,
            taxRate: purchase.taxRate,
            taxAmount: purchase.taxAmount,
            shippingCharges: purchase.shippingCharges,
            shippingDetails: purchase.shippingDetails,
            additionalExpenses: purchase.additionalExpenses,
            paymentMethod: purchase.paymentMethod,
            paymentAccountId: purchase.paymentAccountId,
            paymentNote: purchase.paymentNote,
            payTermNumber: purchase.payTermNumber,
            payTermType: purchase.payTermType,
            documentPath: purchase.documentPath,
          );

          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PurchaseDetailScreen(
                purchase: savedPurchase,
                settings: widget.settings,
              ),
            ),
          );
        }

        if (!mounted) return;

        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Purchase Invoice $ref saved successfully (${_lineItems.length} products restocked).'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );

        if (widget.onBackToList != null) {
          widget.onBackToList!();
        } else if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      await _refreshPaymentAccounts();
      if (mounted) {
        final cleanMsg = e.toString().replaceFirst(
            RegExp(r'^(Bad state|Invalid argument\(s\)):\s*'), '');
        AppToast.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to save purchase: $cleanMsg'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // ================= UI Builder =================
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;

    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final bgHeader = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final inputDeco = InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      filled: true,
      fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: borderColor)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: borderColor)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5)),
    );

    if (_loading) {
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
        body: const Center(
            child: CircularProgressIndicator(color: Color(0xFF4F46E5))),
      );
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (!_isSaving) _savePurchase(andPrint: false);
        },
      },
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ================= Header Navigation Bar =================
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          if (widget.onBackToList != null ||
                              Navigator.of(context).canPop())
                            IconButton(
                              icon: const Icon(Icons.arrow_back_rounded,
                                  size: 22),
                              onPressed: () {
                                if (widget.onBackToList != null) {
                                  widget.onBackToList!();
                                } else {
                                  Navigator.of(context).pop();
                                }
                              },
                              tooltip: PosLocalization.tr(
                                  'Back to Purchases List',
                                  settings: widget.settings),
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        PosLocalization.tr(
                                            widget.purchaseToEdit != null
                                                ? 'Edit Purchase'
                                                : 'Add Purchase'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w900,
                                          color: textPrimary,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF4F46E5)
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'Restock & Ledger',
                                        style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF4F46E5)),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  PosLocalization.tr(
                                      'Add incoming shipment, assign batch & expiry dates, update selling prices, and settle supplier khata.',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 13, color: textSecondary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: textSecondary,
                            side: BorderSide(color: borderColor),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.list_alt_rounded, size: 16),
                          label: Text(PosLocalization.tr('Purchases List',
                              settings: widget.settings)),
                          onPressed: () {
                            if (widget.onBackToList != null) {
                              widget.onBackToList!();
                            } else if (Navigator.of(context).canPop()) {
                              Navigator.of(context).pop();
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                if (_generalError != null) ...[
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color:
                              const Color(0xFFEF4444).withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded,
                            color: Color(0xFFEF4444), size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _generalError!,
                            style: const TextStyle(
                              color: Color(0xFFDC2626),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // ================= CARD 1: General Details =================
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.info_outline_rounded,
                              color: Color(0xFF4F46E5), size: 19),
                          const SizedBox(width: 8),
                          Text(
                            'Purchase & Supplier Details',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: textPrimary),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 900;
                          return Column(
                            children: [
                              // Row 1: Supplier, Ref No, Date, Status
                              if (isWide)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Supplier
                                    Expanded(
                                        flex: 3,
                                        child: _buildSupplierField(
                                            cardBg,
                                            borderColor,
                                            textPrimary,
                                            textSecondary,
                                            inputDeco,
                                            currency)),
                                    const SizedBox(width: 14),
                                    // Reference No
                                    Expanded(
                                        flex: 2,
                                        child: _buildRefNoField(
                                            textPrimary, inputDeco)),
                                    const SizedBox(width: 14),
                                    // Purchase Date
                                    Expanded(
                                        flex: 2,
                                        child: _buildDateField(textPrimary,
                                            textSecondary, borderColor)),
                                    const SizedBox(width: 14),
                                    // Purchase Status
                                    Expanded(
                                        flex: 2,
                                        child: _buildStatusField(
                                            cardBg, textPrimary, inputDeco)),
                                  ],
                                )
                              else ...[
                                _buildSupplierField(
                                    cardBg,
                                    borderColor,
                                    textPrimary,
                                    textSecondary,
                                    inputDeco,
                                    currency),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                        child: _buildRefNoField(
                                            textPrimary, inputDeco)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: _buildDateField(textPrimary,
                                            textSecondary, borderColor)),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _buildStatusField(
                                    cardBg, textPrimary, inputDeco),
                              ],
                              const SizedBox(height: 14),

                              // Row 2: Location, Pay Term, Document Attachment
                              if (isWide)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                        flex: 3,
                                        child: _buildLocationField(
                                            cardBg, textPrimary, inputDeco)),
                                    const SizedBox(width: 14),
                                    Expanded(
                                        flex: 3,
                                        child: _buildPayTermField(
                                            cardBg,
                                            textPrimary,
                                            textSecondary,
                                            inputDeco)),
                                    const SizedBox(width: 14),
                                    Expanded(
                                        flex: 3,
                                        child: _buildDocumentField(
                                            textPrimary, inputDeco)),
                                  ],
                                )
                              else ...[
                                Row(
                                  children: [
                                    Expanded(
                                        child: _buildLocationField(
                                            cardBg, textPrimary, inputDeco)),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: _buildDocumentField(
                                            textPrimary, inputDeco)),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _buildPayTermField(cardBg, textPrimary,
                                    textSecondary, inputDeco),
                              ],
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ================= CARD 2: Products Restock Table =================
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Search Bar Header
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: bgHeader,
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(12)),
                          border:
                              Border(bottom: BorderSide(color: borderColor)),
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final searchBox = TapRegion(
                              groupId: _productDropdownTapGroup,
                              child: CompositedTransformTarget(
                                link: _productDropdownLink,
                                child: TextField(
                                  key: _productBoxKey,
                                  controller: _barcodeSearchCtrl,
                                  focusNode: _barcodeSearchFocusNode,
                                  onSubmitted: _onQuickSearch,
                                  onChanged: (val) {
                                    setState(() {});
                                    if (val.trim().isEmpty) {
                                      _closeProductDropdown();
                                    } else {
                                      _showOrUpdateProductDropdown();
                                    }
                                  },
                                  style: TextStyle(
                                      fontSize: 13, color: textPrimary),
                                  decoration: InputDecoration(
                                    hintText: PosLocalization.tr(
                                        'Enter Product name / SKU / Scan barcode (Press Enter to add)...',
                                        settings: widget.settings),
                                    hintStyle: TextStyle(
                                        fontSize: 13, color: textSecondary),
                                    prefixIcon: const Icon(
                                        Icons.qr_code_scanner_rounded,
                                        size: 19),
                                    suffixIcon:
                                        _barcodeSearchCtrl.text.isNotEmpty
                                            ? IconButton(
                                                icon: const Icon(Icons.clear,
                                                    size: 16),
                                                tooltip: PosLocalization.tr(
                                                  'Clear',
                                                  settings: widget.settings,
                                                ),
                                                onPressed: () {
                                                  _barcodeSearchCtrl.clear();
                                                  _closeProductDropdown();
                                                  setState(() {});
                                                },
                                              )
                                            : null,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 11),
                                    filled: true,
                                    fillColor: cardBg,
                                    border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide:
                                            BorderSide(color: borderColor)),
                                    enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide:
                                            BorderSide(color: borderColor)),
                                  ),
                                ),
                              ),
                            );
                            final addProductBtn = ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 11),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.add_box_rounded, size: 17),
                              label: Text(
                                  PosLocalization.tr('Add New Product',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              onPressed: _openQuickAddProduct,
                            );
                            final browseBtn = OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF4F46E5),
                                side:
                                    const BorderSide(color: Color(0xFF4F46E5)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 11),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.inventory_2_outlined,
                                  size: 17),
                              label: Text(
                                  PosLocalization.tr('Browse Catalog',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                              onPressed: _openProductCatalog,
                            );
                            final bonusChip = FilterChip(
                              selected: _showBonusAndDiscount,
                              onSelected: (v) =>
                                  setState(() => _showBonusAndDiscount = v),
                              avatar: Icon(
                                _showBonusAndDiscount
                                    ? Icons.check_circle_rounded
                                    : Icons.tune_rounded,
                                size: 16,
                                color: _showBonusAndDiscount
                                    ? const Color(0xFF0F766E)
                                    : textSecondary,
                              ),
                              label: Text(
                                'Bonus & Disc %',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _showBonusAndDiscount
                                      ? const Color(0xFF0F766E)
                                      : textPrimary,
                                ),
                              ),
                              selectedColor: const Color(0xFF0F766E)
                                  .withValues(alpha: 0.12),
                              checkmarkColor: const Color(0xFF0F766E),
                              showCheckmark: false,
                            );
                            if (constraints.maxWidth >= 820) {
                              return Row(
                                children: [
                                  Expanded(child: searchBox),
                                  const SizedBox(width: 10),
                                  addProductBtn,
                                  const SizedBox(width: 10),
                                  browseBtn,
                                  const SizedBox(width: 10),
                                  bonusChip,
                                ],
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                searchBox,
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    addProductBtn,
                                    browseBtn,
                                    bonusChip,
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      ),

                      // Products Table
                      if (_lineItems.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              vertical: 48, horizontal: 20),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.shopping_bag_outlined,
                                    size: 54,
                                    color:
                                        textSecondary.withValues(alpha: 0.4)),
                                const SizedBox(height: 12),
                                Text(
                                  PosLocalization.tr(
                                      'No products added to purchase invoice yet',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: textPrimary),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  PosLocalization.tr(
                                      'Scan barcode, enter SKU, or click "+ Add New Product" or "Browse Catalog" above.',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 13, color: textSecondary),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        Scrollbar(
                          controller: _hTableScroll,
                          thumbVisibility: true,
                          trackVisibility: true,
                          thickness: 8,
                          child: SingleChildScrollView(
                            controller: _hTableScroll,
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.only(bottom: 14),
                            child: SizedBox(
                              width: _showBonusAndDiscount ? 1860 : 1680,
                              child: Table(
                                columnWidths: _showBonusAndDiscount
                                    ? const {
                                        0: FixedColumnWidth(40), // #
                                        1: FlexColumnWidth(2.6), // Product Name
                                        2: FixedColumnWidth(115), // Quantity
                                        3: FixedColumnWidth(210), // Unit
                                        4: FixedColumnWidth(
                                            145), // Base Unit Cost
                                        5: FixedColumnWidth(85), // Bonus Qty
                                        6: FixedColumnWidth(
                                            135), // Unit Cost (Gross)
                                        7: FixedColumnWidth(85), // Disc %
                                        8: FixedColumnWidth(
                                            135), // Net Unit Cost
                                        9: FixedColumnWidth(145), // Line Total
                                        10: FixedColumnWidth(
                                            95), // Profit Margin %
                                        11: FixedColumnWidth(
                                            120), // Selling Price
                                        12: FixedColumnWidth(
                                            130), // Lot / Batch No
                                        13: FixedColumnWidth(
                                            140), // MFG / EXP Date
                                        14: FixedColumnWidth(50), // Delete
                                      }
                                    : const {
                                        0: FixedColumnWidth(40), // #
                                        1: FlexColumnWidth(2.6), // Product Name
                                        2: FixedColumnWidth(120), // Quantity
                                        3: FixedColumnWidth(215), // Unit
                                        4: FixedColumnWidth(
                                            155), // Base Unit Cost
                                        5: FixedColumnWidth(
                                            145), // Pack/Unit Cost
                                        6: FixedColumnWidth(
                                            140), // Net Unit Cost
                                        7: FixedColumnWidth(150), // Line Total
                                        8: FixedColumnWidth(
                                            95), // Profit Margin %
                                        9: FixedColumnWidth(
                                            125), // Selling Price
                                        10: FixedColumnWidth(
                                            130), // Lot / Batch No
                                        11: FixedColumnWidth(
                                            140), // MFG / EXP Date
                                        12: FixedColumnWidth(50), // Delete
                                      },
                                defaultVerticalAlignment:
                                    TableCellVerticalAlignment.middle,
                                children: [
                                  // Green Table Header (Ultimate POS Style)
                                  TableRow(
                                    decoration: const BoxDecoration(
                                      color: Color(
                                          0xFF0F766E), // Dark Teal / Emerald
                                    ),
                                    children: [
                                      _th('#'),
                                      _th('Product Name & SKU'),
                                      _th('Purchase Qty'),
                                      _th('Unit'),
                                      _th('Base Unit Cost'),
                                      if (_showBonusAndDiscount)
                                        _th('Bonus (Free)'),
                                      _th('Unit Cost (Gross)'),
                                      if (_showBonusAndDiscount) _th('Disc %'),
                                      _th('Net Unit Cost'),
                                      _th('Line Total'),
                                      _th('Margin %'),
                                      _th('Selling Price'),
                                      _th('Batch / Lot No'),
                                      _th('MFG / EXP Date'),
                                      _th(''),
                                    ],
                                  ),
                                  ..._lineItems.asMap().entries.map((entry) {
                                    final idx = entry.key;
                                    final it = entry.value;
                                    final lineUnits = _getLineUnits(it);
                                    final selectedUnit =
                                        _resolveSelectedUnitForLine(
                                            it, lineUnits);
                                    final unitKeys =
                                        lineUnits.map(_unitOptionKey).toList();
                                    final currentUnitKey =
                                        _unitOptionKey(selectedUnit);
                                    final totalBaseInRow =
                                        (it.quantity + it.bonusQty) *
                                            (it.unitMultiplier > 0
                                                ? it.unitMultiplier
                                                : 1.0);
                                    final rowBg = idx.isOdd
                                        ? (isDark
                                            ? const Color(0xFF1E293B)
                                            : Colors.white)
                                        : (isDark
                                            ? const Color(0xFF172033)
                                            : const Color(0xFFF8FAFC));

                                    return TableRow(
                                      decoration: BoxDecoration(
                                        color: rowBg,
                                        border: Border(
                                            bottom: BorderSide(
                                                color: borderColor.withValues(
                                                    alpha: 0.7))),
                                      ),
                                      children: [
                                        // 0: #
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 8),
                                          child: Center(
                                            child: Text('${idx + 1}',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: textSecondary)),
                                          ),
                                        ),

                                        // 1: Product Name & SKU
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 8),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                it.product.name,
                                                style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 13,
                                                    color: textPrimary),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'SKU: ${it.product.sku} • Stock: ${it.product.stockQuantity % 1 == 0 ? CurrencyFormatter.count(it.product.stockQuantity.toInt()) : it.product.stockQuantity.toStringAsFixed(1)} ${it.product.unit}',
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: textSecondary),
                                              ),
                                            ],
                                          ),
                                        ),

                                        // 2: Quantity
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              TextFormField(
                                                controller: it.qtyCtrl,
                                                keyboardType:
                                                    _allowsDecimalForLine(it)
                                                        ? const TextInputType
                                                            .numberWithOptions(
                                                            decimal: true)
                                                        : TextInputType.number,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                    color: textPrimary),
                                                decoration: inputDeco.copyWith(
                                                  errorText: it.qtyError,
                                                  errorMaxLines: 2,
                                                  contentPadding:
                                                      const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 8),
                                                ),
                                                onChanged: (val) {
                                                  final allowDec =
                                                      _allowsDecimalForLine(it);
                                                  final trimmed = val.trim();
                                                  final qty =
                                                      double.tryParse(trimmed);
                                                  if (trimmed.isEmpty ||
                                                      qty == null ||
                                                      qty <= 0) {
                                                    it.qtyError = 'Qty > 0';
                                                  } else if (!allowDec &&
                                                      (trimmed.contains('.') ||
                                                          qty !=
                                                              qty.roundToDouble())) {
                                                    it.qtyError = 'No decimals';
                                                  } else {
                                                    it.qtyError = null;
                                                    it.quantity = qty;
                                                  }
                                                  _generalError = null;
                                                  _recalcPaidAmount(
                                                      forceFull: true);
                                                },
                                              ),
                                              if (it.unitMultiplier > 1.0)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 3),
                                                  child: Text(
                                                    '= ${totalBaseInRow % 1 == 0 ? CurrencyFormatter.count(totalBaseInRow.toInt()) : totalBaseInRow.toStringAsFixed(2)} ${_baseUnitShort(it.product)}',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Color(0xFF0F766E),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),

                                        // 3: Purchase Unit (Product-Wise Conversion)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: SmartMenuDropdown<String>(
                                            value: currentUnitKey,
                                            items: unitKeys,
                                            menuMinWidth: 230,
                                            labelBuilder: (k) {
                                              final match = lineUnits
                                                  .cast<Unit?>()
                                                  .firstWhere(
                                                    (u) =>
                                                        _unitOptionKey(u!) == k,
                                                    orElse: () => null,
                                                  );
                                              return match?.actualName ??
                                                  it.product.unit;
                                            },
                                            decoration: inputDeco.copyWith(
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 8),
                                            ),
                                            onChanged: (val) {
                                              final chosen = lineUnits
                                                  .cast<Unit?>()
                                                  .firstWhere(
                                                    (u) =>
                                                        _unitOptionKey(u!) ==
                                                        val,
                                                    orElse: () => null,
                                                  );
                                              if (chosen != null) {
                                                _changeLineUnit(it, chosen);
                                              }
                                            },
                                          ),
                                        ),

                                        // Base Unit Cost (Single Piece / Base Unit — full editable field!)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              TextFormField(
                                                controller: it.baseCostCtrl,
                                                keyboardType:
                                                    const TextInputType
                                                        .numberWithOptions(
                                                        decimal: true),
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF059669)),
                                                decoration: inputDeco.copyWith(
                                                  prefixText: '$currency ',
                                                  prefixStyle: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Color(0xFF059669)),
                                                  contentPadding:
                                                      const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 8),
                                                ),
                                                onChanged: (val) {
                                                  final baseCost =
                                                      double.tryParse(
                                                              val.trim()) ??
                                                          0.0;
                                                  final mult =
                                                      it.unitMultiplier > 0
                                                          ? it.unitMultiplier
                                                          : 1.0;
                                                  final discFactor = (1.0 -
                                                          (it.discountPercent /
                                                              100.0))
                                                      .clamp(0.01, 1.0);
                                                  final grossPack = _round2(
                                                      (baseCost * mult) /
                                                          discFactor);
                                                  it.unitCostBeforeDiscount =
                                                      grossPack;
                                                  it.costBeforeDiscCtrl.text =
                                                      grossPack
                                                          .toStringAsFixed(2);
                                                  if (baseCost > 0) {
                                                    if (it.profitMarginPercent >
                                                        0) {
                                                      final sell = _round2(
                                                          baseCost *
                                                              (1 +
                                                                  (it.profitMarginPercent /
                                                                      100)));
                                                      it.sellingPrice = sell;
                                                      it.sellingCtrl.text = sell
                                                          .toStringAsFixed(2);
                                                    } else if (it.sellingPrice <
                                                        baseCost) {
                                                      it.sellingPrice =
                                                          baseCost;
                                                      it.sellingCtrl.text =
                                                          baseCost
                                                              .toStringAsFixed(
                                                                  2);
                                                    }
                                                  }
                                                  _recalcPaidAmount(
                                                      forceFull: true);
                                                },
                                              ),
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 2),
                                                child: Text(
                                                  '/ ${_baseUnitShort(it.product)}',
                                                  style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: textSecondary),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                        // Optional Bonus / Free Qty
                                        if (_showBonusAndDiscount)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 6),
                                            child: TextFormField(
                                              controller: it.bonusCtrl,
                                              keyboardType:
                                                  _allowsDecimalForLine(it)
                                                      ? const TextInputType
                                                          .numberWithOptions(
                                                          decimal: true)
                                                      : TextInputType.number,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF059669)),
                                              decoration: inputDeco.copyWith(
                                                hintText: '0',
                                                errorText: it.bonusError,
                                                errorMaxLines: 2,
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 8),
                                              ),
                                              onChanged: (val) {
                                                final allowDec =
                                                    _allowsDecimalForLine(it);
                                                final trimmed = val.trim();
                                                final b = trimmed.isEmpty
                                                    ? 0.0
                                                    : double.tryParse(trimmed);
                                                if (trimmed.isNotEmpty &&
                                                    (b == null || b < 0)) {
                                                  it.bonusError = 'Invalid';
                                                } else if (trimmed.isNotEmpty &&
                                                    !allowDec &&
                                                    (trimmed.contains('.') ||
                                                        b! !=
                                                            b.roundToDouble())) {
                                                  it.bonusError = 'No decimals';
                                                } else {
                                                  it.bonusError = null;
                                                  it.bonusQty = b ?? 0.0;
                                                }
                                                setState(
                                                    () => _generalError = null);
                                              },
                                            ),
                                          ),

                                        // Unit Cost (Gross / Selected Unit)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: TextFormField(
                                            controller: it.costBeforeDiscCtrl,
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontSize: 13,
                                                color: textPrimary),
                                            decoration: inputDeco.copyWith(
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 8),
                                            ),
                                            onChanged: (val) {
                                              final cost =
                                                  double.tryParse(val.trim()) ??
                                                      0.0;
                                              it.unitCostBeforeDiscount = cost;
                                              it.baseCostCtrl.text = it
                                                  .baseNetUnitCost
                                                  .toStringAsFixed(2);
                                              if (cost > 0) {
                                                if (it.profitMarginPercent >
                                                    0) {
                                                  final sell = it
                                                          .baseNetUnitCost *
                                                      (1 +
                                                          (it.profitMarginPercent /
                                                              100));
                                                  it.sellingPrice = sell;
                                                  it.sellingCtrl.text =
                                                      sell.toStringAsFixed(2);
                                                } else if (it.sellingPrice <
                                                    it.baseNetUnitCost) {
                                                  it.sellingPrice =
                                                      it.baseNetUnitCost;
                                                  it.sellingCtrl.text = it
                                                      .baseNetUnitCost
                                                      .toStringAsFixed(2);
                                                  it.profitMarginPercent = 0.0;
                                                  it.marginCtrl.text = '0.0';
                                                }
                                              }
                                              _recalcPaidAmount(
                                                  forceFull: true);
                                            },
                                          ),
                                        ),

                                        // Optional Disc %
                                        if (_showBonusAndDiscount)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 6),
                                            child: TextFormField(
                                              controller: it.discPercentCtrl,
                                              keyboardType: const TextInputType
                                                  .numberWithOptions(
                                                  decimal: true),
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                  fontSize: 13,
                                                  color: textPrimary),
                                              decoration: inputDeco.copyWith(
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 8),
                                              ),
                                              onChanged: (val) {
                                                final disc = double.tryParse(
                                                        val.trim()) ??
                                                    0.0;
                                                it.discountPercent =
                                                    disc.clamp(0.0, 100.0);
                                                it.baseCostCtrl.text = it
                                                    .baseNetUnitCost
                                                    .toStringAsFixed(2);
                                                if (it.baseNetUnitCost > 0) {
                                                  if (it.profitMarginPercent >
                                                      0) {
                                                    final sell = it
                                                            .baseNetUnitCost *
                                                        (1 +
                                                            (it.profitMarginPercent /
                                                                100));
                                                    it.sellingPrice = sell;
                                                    it.sellingCtrl.text =
                                                        sell.toStringAsFixed(2);
                                                  } else if (it.sellingPrice <
                                                      it.baseNetUnitCost) {
                                                    it.sellingPrice =
                                                        it.baseNetUnitCost;
                                                    it.sellingCtrl.text = it
                                                        .baseNetUnitCost
                                                        .toStringAsFixed(2);
                                                  }
                                                }
                                                _recalcPaidAmount(
                                                    forceFull: true);
                                              },
                                            ),
                                          ),

                                        // 5: Net Unit Cost (+ per base unit breakdown)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 6),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  CurrencyFormatter.exact(
                                                    it.netUnitCost,
                                                    currency: '$currency ',
                                                    settings: widget.settings,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: textPrimary),
                                                ),
                                              ),
                                              if (it.unitMultiplier > 1)
                                                Tooltip(
                                                  message:
                                                      PosLocalization.trParams(
                                                    'Click to set single {unit} cost directly',
                                                    {'unit': it.product.unit},
                                                    settings: widget.settings,
                                                  ),
                                                  child: InkWell(
                                                    onTap: () =>
                                                        _showEditBaseUnitCostDialog(
                                                            it),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                    child: Container(
                                                      margin:
                                                          const EdgeInsets.only(
                                                              top: 3),
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                                0xFF059669)
                                                            .withValues(
                                                                alpha: 0.10),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                        border: Border.all(
                                                          color: const Color(
                                                                  0xFF059669)
                                                              .withValues(
                                                                  alpha: 0.35),
                                                        ),
                                                      ),
                                                      child: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        child: Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            Text(
                                                              '${CurrencyFormatter.exact(it.baseNetUnitCost, currency: '$currency ', settings: widget.settings)} / ${it.product.unit}',
                                                              maxLines: 1,
                                                              style: const TextStyle(
                                                                  fontSize: 10,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: Color(
                                                                      0xFF059669)),
                                                            ),
                                                            const SizedBox(
                                                                width: 3),
                                                            const Icon(
                                                              Icons
                                                                  .edit_rounded,
                                                              size: 10,
                                                              color: Color(
                                                                  0xFF059669),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),

                                        // 6: Line Total
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 8),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              CurrencyFormatter.exact(
                                                it.lineTotal,
                                                currency: '$currency ',
                                                settings: widget.settings,
                                              ),
                                              textAlign: TextAlign.center,
                                              maxLines: 1,
                                              style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF10B981)),
                                            ),
                                          ),
                                        ),

                                        // 7: Profit Margin %
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: TextFormField(
                                            controller: it.marginCtrl,
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontSize: 13,
                                                color: textPrimary),
                                            decoration: inputDeco.copyWith(
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 8),
                                            ),
                                            onChanged: (val) {
                                              final margin =
                                                  double.tryParse(val.trim()) ??
                                                      0.0;
                                              it.profitMarginPercent = margin;
                                              if (it.baseNetUnitCost > 0) {
                                                final sell =
                                                    it.baseNetUnitCost *
                                                        (1 + (margin / 100));
                                                it.sellingPrice = sell;
                                                it.sellingCtrl.text =
                                                    sell.toStringAsFixed(2);
                                              }
                                              setState(() {});
                                            },
                                          ),
                                        ),

                                        // 8: Selling Price
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: TextFormField(
                                            controller: it.sellingCtrl,
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary),
                                            decoration: inputDeco.copyWith(
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 8),
                                            ),
                                            onChanged: (val) {
                                              final sell =
                                                  double.tryParse(val.trim()) ??
                                                      0.0;
                                              it.sellingPrice = sell;
                                              if (it.baseNetUnitCost > 0 &&
                                                  sell > it.baseNetUnitCost) {
                                                final margin = ((sell -
                                                            it.baseNetUnitCost) /
                                                        it.baseNetUnitCost) *
                                                    100;
                                                it.profitMarginPercent = margin;
                                                it.marginCtrl.text =
                                                    margin.toStringAsFixed(1);
                                              }
                                              setState(() {});
                                            },
                                          ),
                                        ),

                                        // 9: Lot / Batch No
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: TextFormField(
                                                      controller: it.batchCtrl,
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          color: textPrimary),
                                                      decoration:
                                                          inputDeco.copyWith(
                                                        hintText: 'e.g. PLT-01',
                                                        hintStyle: TextStyle(
                                                            fontSize: 11,
                                                            color:
                                                                textSecondary),
                                                        contentPadding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 8,
                                                                vertical: 8),
                                                      ),
                                                      onChanged: (val) =>
                                                          it.batchNumber = val,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  IconButton(
                                                    padding: EdgeInsets.zero,
                                                    constraints:
                                                        const BoxConstraints(
                                                            minWidth: 26,
                                                            minHeight: 26),
                                                    tooltip: PosLocalization.tr(
                                                        'Solar Pallet & Serial Range',
                                                        settings:
                                                            widget.settings),
                                                    icon: const Icon(
                                                        Icons
                                                            .solar_power_rounded,
                                                        size: 18,
                                                        color:
                                                            Color(0xFF4F46E5)),
                                                    onPressed: () =>
                                                        _openLotSerialRangeDialog(
                                                            it),
                                                  ),
                                                ],
                                              ),
                                              if (it.serials.isNotEmpty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 3),
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 5,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                              0xFF10B981)
                                                          .withValues(
                                                              alpha: 0.15),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: Text(
                                                      '${it.startSerial}..${it.endSerial.split('-').last} (${it.serials.length})',
                                                      style: const TextStyle(
                                                        fontSize: 9.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            Color(0xFF047857),
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),

                                        // 10: MFG / EXP Date
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 6),
                                          child: (it.product.isExpirable ||
                                                  it.expDate.isNotEmpty)
                                              ? Column(
                                                  children: [
                                                    InkWell(
                                                      onTap: () =>
                                                          _pickLineDate(
                                                              it, true),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 6,
                                                                vertical: 3),
                                                        decoration:
                                                            BoxDecoration(
                                                          border: Border.all(
                                                              color:
                                                                  borderColor),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(4),
                                                        ),
                                                        child: Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            const Icon(
                                                                Icons
                                                                    .event_busy_rounded,
                                                                size: 12,
                                                                color: Color(
                                                                    0xFFEF4444)),
                                                            const SizedBox(
                                                                width: 4),
                                                            Flexible(
                                                              child: Text(
                                                                it.expDate
                                                                        .isNotEmpty
                                                                    ? it.expDate
                                                                    : 'Set Expiry',
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style:
                                                                    TextStyle(
                                                                  fontSize: 11,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  color: it
                                                                          .expDate
                                                                          .isNotEmpty
                                                                      ? textPrimary
                                                                      : textSecondary,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                )
                                              : Center(
                                                  child: Text(
                                                    '—',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: textSecondary,
                                                    ),
                                                  ),
                                                ),
                                        ),

                                        // 11: Delete Action
                                        Center(
                                          child: IconButton(
                                            icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                color: Color(0xFFEF4444),
                                                size: 18),
                                            onPressed: () {
                                              late final _PurchaseLineItem
                                                  removed;
                                              setState(() {
                                                removed =
                                                    _lineItems.removeAt(idx);
                                                _recalcPaidAmount(
                                                    forceFull: true);
                                              });
                                              WidgetsBinding.instance
                                                  .addPostFrameCallback((_) {
                                                removed.dispose();
                                              });
                                            },
                                          ),
                                        ),
                                      ],
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ),
                        ),

                      // Table Footer Summary Bar
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 14),
                        decoration: BoxDecoration(
                          color: bgHeader,
                          borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(12)),
                          border: Border(top: BorderSide(color: borderColor)),
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${PosLocalization.tr('Total Line Items', settings: widget.settings)}: ',
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: textSecondary),
                                  ),
                                  Text(
                                    (_totalBaseUnitsCount - _totalUnitsCount)
                                                .abs() >
                                            0.01
                                        ? PosLocalization.trParams(
                                            '{count} products ({units} units • {base} base stock)',
                                            {
                                              'count': CurrencyFormatter.count(
                                                  _lineItems.length),
                                              'units': _totalUnitsCount % 1 == 0
                                                  ? CurrencyFormatter.count(
                                                      _totalUnitsCount.toInt())
                                                  : _totalUnitsCount
                                                      .toStringAsFixed(2),
                                              'base':
                                                  _totalBaseUnitsCount % 1 == 0
                                                      ? CurrencyFormatter.count(
                                                          _totalBaseUnitsCount
                                                              .toInt())
                                                      : _totalBaseUnitsCount
                                                          .toStringAsFixed(2),
                                            },
                                            settings: widget.settings,
                                          )
                                        : PosLocalization.trParams(
                                            '{count} products ({units} units)',
                                            {
                                              'count': CurrencyFormatter.count(
                                                  _lineItems.length),
                                              'units': _totalUnitsCount % 1 == 0
                                                  ? CurrencyFormatter.count(
                                                      _totalUnitsCount.toInt())
                                                  : _totalUnitsCount
                                                      .toStringAsFixed(2),
                                            },
                                            settings: widget.settings,
                                          ),
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: textPrimary),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${PosLocalization.tr('Net Goods Total', settings: widget.settings)}: ',
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: textSecondary),
                                  ),
                                  Text(
                                    CurrencyFormatter.exact(
                                      _totalGoodsSubtotal,
                                      currency: '$currency ',
                                      settings: widget.settings,
                                    ),
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF4F46E5)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ================= CARD 3: Modifiers, Discounts, Taxes, Shipping =================
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.tune_rounded,
                              color: Color(0xFF4F46E5), size: 19),
                          const SizedBox(width: 8),
                          Text(
                              PosLocalization.tr(
                                  'Discounts, Taxes & Freight Charges',
                                  settings: widget.settings),
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: textPrimary)),
                        ],
                      ),
                      const Divider(height: 24),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 900;
                          return Column(
                            children: [
                              // Row: Discount Type, Discount Amount, Tax Rate
                              if (isWide)
                                Row(
                                  children: [
                                    // Discount Type
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                              PosLocalization.tr(
                                                  'Discount Type',
                                                  settings: widget.settings),
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: textPrimary)),
                                          const SizedBox(height: 5),
                                          SmartMenuDropdown<String>(
                                            value: _safeDiscountType,
                                            items: const [
                                              'none',
                                              'fixed',
                                              'percentage'
                                            ],
                                            decoration: inputDeco,
                                            textStyle: TextStyle(
                                                fontSize: 13,
                                                color: textPrimary),
                                            labelBuilder: (val) =>
                                                switch (val) {
                                              'fixed' => PosLocalization.tr(
                                                  'Fixed Amount',
                                                  settings: widget.settings),
                                              'percentage' =>
                                                PosLocalization.tr(
                                                    'Percentage (%)',
                                                    settings: widget.settings),
                                              _ => PosLocalization.tr(
                                                  'None (No Discount)',
                                                  settings: widget.settings),
                                            },
                                            onChanged: (val) {
                                              setState(() {
                                                _discountType = val;
                                                _recalcPaidAmount(
                                                    forceFull:
                                                        widget.purchaseToEdit ==
                                                            null);
                                              });
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    // Discount Amount
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _discountType == 'percentage'
                                                ? PosLocalization.tr(
                                                    'Discount Rate (%)',
                                                    settings: widget.settings)
                                                : PosLocalization.trParams(
                                                    'Discount Amount ({currency})',
                                                    {'currency': currency},
                                                    settings: widget.settings),
                                            style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary),
                                          ),
                                          const SizedBox(height: 5),
                                          TextFormField(
                                            controller: _discountAmountCtrl,
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            style: TextStyle(
                                                fontSize: 13,
                                                color: textPrimary),
                                            decoration: inputDeco,
                                            onChanged: (_) => _recalcPaidAmount(
                                                forceFull:
                                                    widget.purchaseToEdit ==
                                                        null),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (widget.settings.isTaxEnabled) ...[
                                      const SizedBox(width: 14),
                                      // Purchase Tax
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text('Purchase Tax Rate',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: textPrimary)),
                                            const SizedBox(height: 5),
                                            Builder(builder: (context) {
                                              final taxMap =
                                                  _purchaseTaxRateMap();
                                              final keys = taxMap.keys.toList()
                                                ..sort();
                                              return SmartMenuDropdown<double>(
                                                value: _taxRate,
                                                items: keys,
                                                decoration: inputDeco,
                                                textStyle: TextStyle(
                                                    fontSize: 13,
                                                    color: textPrimary),
                                                labelBuilder: (r) =>
                                                    taxMap[r] ?? '$r%',
                                                onChanged: (val) {
                                                  setState(() {
                                                    _taxRate = val;
                                                    _recalcPaidAmount(
                                                        forceFull: widget
                                                                .purchaseToEdit ==
                                                            null);
                                                  });
                                                },
                                              );
                                            }),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                )
                              else ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: SmartMenuDropdown<String>(
                                        value: _safeDiscountType,
                                        items: const [
                                          'none',
                                          'fixed',
                                          'percentage'
                                        ],
                                        decoration: inputDeco,
                                        textStyle: TextStyle(
                                            fontSize: 13, color: textPrimary),
                                        labelBuilder: (val) => switch (val) {
                                          'fixed' => 'Fixed',
                                          'percentage' => 'Percent (%)',
                                          _ => 'No Disc',
                                        },
                                        onChanged: (val) => setState(() {
                                          _discountType = val;
                                          _recalcPaidAmount(
                                              forceFull:
                                                  widget.purchaseToEdit ==
                                                      null);
                                        }),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: TextFormField(
                                        controller: _discountAmountCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        decoration: inputDeco.copyWith(
                                            hintText: 'Disc Val'),
                                        onChanged: (_) => _recalcPaidAmount(
                                            forceFull:
                                                widget.purchaseToEdit == null),
                                      ),
                                    ),
                                  ],
                                ),
                                if (widget.settings.isTaxEnabled) ...[
                                  const SizedBox(height: 12),
                                  Builder(builder: (context) {
                                    final taxMap = _purchaseTaxRateMap();
                                    final keys = taxMap.keys.toList()..sort();
                                    return SmartMenuDropdown<double>(
                                      value: _taxRate,
                                      items: keys,
                                      decoration: inputDeco,
                                      textStyle: TextStyle(
                                          fontSize: 13, color: textPrimary),
                                      labelBuilder: (r) => taxMap[r] ?? '$r%',
                                      onChanged: (val) => setState(() {
                                        _taxRate = val;
                                        _recalcPaidAmount(
                                            forceFull:
                                                widget.purchaseToEdit == null);
                                      }),
                                    );
                                  }),
                                ],
                              ],
                              const SizedBox(height: 14),

                              // Row: Shipping Details & Charges
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            PosLocalization.tr(
                                                'Shipping / Freight Details',
                                                settings: widget.settings),
                                            style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary)),
                                        const SizedBox(height: 5),
                                        TextFormField(
                                          controller: _shippingDetailsCtrl,
                                          style: TextStyle(
                                              fontSize: 13, color: textPrimary),
                                          decoration: inputDeco.copyWith(
                                              hintText: PosLocalization.tr(
                                                  'e.g. Bilty / Cargo / Courier reference',
                                                  settings: widget.settings)),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            PosLocalization.trParams(
                                                'Shipping Charges ({currency})',
                                                {'currency': currency},
                                                settings: widget.settings),
                                            style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary)),
                                        const SizedBox(height: 5),
                                        TextFormField(
                                          controller: _shippingChargesCtrl,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          style: TextStyle(
                                              fontSize: 13, color: textPrimary),
                                          decoration: inputDeco,
                                          onChanged: (_) => _recalcPaidAmount(
                                              forceFull: true),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),

                              // Representative & Notes
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      PosLocalization.tr(
                                          'Supplier Salesman / Delivered By (Audit)',
                                          settings: widget.settings),
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary)),
                                  const SizedBox(height: 5),
                                  TextFormField(
                                    controller: _representativeCtrl,
                                    style: TextStyle(
                                        fontSize: 13, color: textPrimary),
                                    decoration: inputDeco.copyWith(
                                        prefixIcon: const Icon(
                                            Icons.assignment_ind_outlined,
                                            size: 18),
                                        hintText: PosLocalization.tr(
                                            'Optional: Party salesman / driver who delivered goods or received bill...',
                                            settings: widget.settings)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Notes
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      PosLocalization.tr(
                                          'Additional Purchase Notes',
                                          settings: widget.settings),
                                      style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: textPrimary)),
                                  const SizedBox(height: 5),
                                  TextFormField(
                                    controller: _notesCtrl,
                                    maxLines: 2,
                                    style: TextStyle(
                                        fontSize: 13, color: textPrimary),
                                    decoration: inputDeco.copyWith(
                                        hintText: PosLocalization.tr(
                                            'Any special remarks, vendor warranty terms, or delivery conditions...',
                                            settings: widget.settings)),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),

                      // Calculations Banner
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 16,
                                runSpacing: 8,
                                children: [
                                  _calcChip(
                                      'Goods Subtotal',
                                      CurrencyFormatter.exact(
                                        _totalGoodsSubtotal,
                                        currency: '$currency ',
                                        settings: widget.settings,
                                      ),
                                      textSecondary,
                                      textPrimary),
                                  if (_orderDiscountCalculated > 0)
                                    _calcChip(
                                        'Discount (-)',
                                        CurrencyFormatter.exact(
                                          _orderDiscountCalculated,
                                          currency: '$currency ',
                                          settings: widget.settings,
                                        ),
                                        textSecondary,
                                        const Color(0xFFEF4444)),
                                  if (_orderTaxCalculated > 0)
                                    _calcChip(
                                        'Tax (+)',
                                        CurrencyFormatter.exact(
                                          _orderTaxCalculated,
                                          currency: '$currency ',
                                          settings: widget.settings,
                                        ),
                                        textSecondary,
                                        const Color(0xFFF59E0B)),
                                  if (_shippingCharges > 0)
                                    _calcChip(
                                        'Shipping (+)',
                                        CurrencyFormatter.exact(
                                          _shippingCharges,
                                          currency: '$currency ',
                                          settings: widget.settings,
                                        ),
                                        textSecondary,
                                        const Color(0xFF3B82F6)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('GRAND TOTAL PAYABLE',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 0.5,
                                        color: textSecondary)),
                                const SizedBox(height: 2),
                                Text(
                                  CurrencyFormatter.exact(
                                    _grandTotal,
                                    currency: '$currency ',
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF4F46E5)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ================= CARD 4: Payment & Account Settlement =================
                Builder(builder: (context) {
                  final isCredit = _grandTotal > 0 && _amountPaid <= 0.005;
                  final isFullPaid = !isCredit && _balanceDue <= 0.005;
                  final isPartial = !isCredit && !isFullPaid;

                  final statusColor = isFullPaid
                      ? const Color(0xFF10B981)
                      : isPartial
                          ? const Color(0xFFD97706)
                          : const Color(0xFFEF4444);
                  final statusLabel = isFullPaid
                      ? 'PAID IN FULL'
                      : isPartial
                          ? 'PARTIAL PAYMENT'
                          : 'CREDIT / UNPAID';

                  Widget modeCard({
                    required String title,
                    required String subtitle,
                    required IconData icon,
                    required bool selected,
                    required Color accent,
                    required VoidCallback onTap,
                  }) {
                    return InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(10),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent.withValues(alpha: isDark ? 0.18 : 0.08)
                              : (isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected ? accent : borderColor,
                            width: selected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: accent.withValues(
                                    alpha: selected ? 0.16 : 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(icon, size: 17, color: accent),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: selected ? accent : textPrimary,
                                    ),
                                  ),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (selected)
                              Icon(Icons.check_circle_rounded,
                                  size: 18, color: accent),
                          ],
                        ),
                      ),
                    );
                  }

                  final amountPaidField = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                                PosLocalization.trParams(
                                    'Amount Paid Now ({currency}) *',
                                    {'currency': currency},
                                    settings: widget.settings),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              CurrencyFormatter.exact(
                                _amountPaid,
                                currency: '$currency ',
                                settings: widget.settings,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _paidAmountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: InputValidators.decimalFormatters,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: textPrimary),
                        decoration: inputDeco.copyWith(
                          prefixText: '$currency ',
                          prefixStyle: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: textSecondary,
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _quickPayChip('25%', () {
                            _paidAmountCtrl.text =
                                (_grandTotal * 0.25).toStringAsFixed(2);
                            setState(() {});
                          }),
                          _quickPayChip('50% Half', () {
                            _paidAmountCtrl.text =
                                (_grandTotal * 0.5).toStringAsFixed(2);
                            setState(() {});
                          }),
                          _quickPayChip('75%', () {
                            _paidAmountCtrl.text =
                                (_grandTotal * 0.75).toStringAsFixed(2);
                            setState(() {});
                          }),
                          _quickPayChip(
                              'Full (${CurrencyFormatter.exact(_grandTotal, currency: '$currency ', settings: widget.settings)})',
                              () {
                            _paidAmountCtrl.text =
                                _grandTotal.toStringAsFixed(2);
                            setState(() {});
                          }),
                        ],
                      ),
                    ],
                  );

                  final paymentMethodField = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          PosLocalization.tr('Payment Method',
                              settings: widget.settings),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: textPrimary)),
                      const SizedBox(height: 6),
                      Builder(builder: (context) {
                        final methods = _purchasePaymentMethodMap();
                        final current = _paymentMethod.trim().isEmpty
                            ? 'cash'
                            : _paymentMethod;
                        return SmartMenuDropdown<String>(
                          value: current,
                          items: methods.keys.toList(),
                          enabled: !isCredit,
                          decoration: inputDeco,
                          textStyle: TextStyle(
                            fontSize: 13,
                            color: isCredit ? textSecondary : textPrimary,
                          ),
                          labelBuilder: (k) => methods[k] ?? k.toUpperCase(),
                          onChanged: (val) {
                            setState(() {
                              _paymentMethod = val;
                              _selectedPaymentAccount =
                                  _resolveDefaultPaymentAccount(val);
                            });
                          },
                        );
                      }),
                      if (isCredit)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            PosLocalization.tr(
                                'No payment account debit (Full Credit)',
                                settings: widget.settings),
                            style:
                                TextStyle(fontSize: 11, color: textSecondary),
                          ),
                        )
                      else if (_paymentMethod.toLowerCase() == 'advance')
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            'Deducts from Supplier Advance (${CurrencyFormatter.exact((_selectedSupplier != null && _selectedSupplier!.balance < 0) ? -_selectedSupplier!.balance : 0.0, currency: '$currency ', settings: widget.settings)})',
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF4F46E5)),
                          ),
                        ),
                    ],
                  );

                  final isAdvance = _paymentMethod.toLowerCase() == 'advance';
                  final disableAccountPicker = isCredit || isAdvance;
                  final paymentAccountField = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Payment Account',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: textPrimary)),
                      const SizedBox(height: 6),
                      Opacity(
                        opacity: disableAccountPicker ? 0.55 : 1.0,
                        child: IgnorePointer(
                          ignoring: disableAccountPicker,
                          child: SearchableDropdownField<PaymentAccount>(
                            selectedItem:
                                isAdvance ? null : _selectedPaymentAccount,
                            items: _paymentAccounts,
                            labelBuilder: (a) =>
                                '${a.name} (${CurrencyFormatter.exact(a.currentBalance, currency: '$currency ', settings: widget.settings)})',
                            subtitleBuilder: (a) => a.accountType.isNotEmpty
                                ? a.accountType.toUpperCase()
                                : null,
                            placeholder: isAdvance
                                ? 'Supplier Advance Balance'
                                : 'None (No Payment Account)',
                            searchHint: 'Search payment account...',
                            prefixIcon: Icons.account_balance_wallet_outlined,
                            height: 40,
                            allowClear: true,
                            clearLabel: 'None (No Payment Account)',
                            onChanged: (val) =>
                                setState(() => _selectedPaymentAccount = val),
                          ),
                        ),
                      ),
                    ],
                  );

                  final dueSummaryCard = Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                _balanceDue > 0
                                    ? 'SUPPLIER PAYABLE DUE'
                                    : 'ACCOUNT CLEARED',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                  color: statusColor,
                                ),
                              ),
                            ),
                            if (_calculatedDueDate != null && _balanceDue > 0)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Text(
                                  'Due ${DateFormat('dd MMM').format(_calculatedDueDate!)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          CurrencyFormatter.exact(
                            _balanceDue,
                            currency: '$currency ',
                            settings: widget.settings,
                          ),
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: statusColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _balanceDue > 0
                              ? 'Will be added to vendor ledger khata'
                              : 'Zero balance carried forward',
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ),
                  );

                  return Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.payments_outlined,
                                color: Color(0xFF10B981), size: 19),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                  PosLocalization.tr(
                                      'Payment & Supplier Settlement',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: textPrimary)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: statusColor.withValues(alpha: 0.35)),
                              ),
                              child: Text(
                                statusLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 22),

                        // Payment Type Mode Selector (Full Paid / Partial / Credit)
                        LayoutBuilder(
                          builder: (context, modeConstraints) {
                            final wideModes = modeConstraints.maxWidth >= 680;
                            final cards = [
                              modeCard(
                                title: PosLocalization.tr(
                                    'Full Paid (Cash / Bank)',
                                    settings: widget.settings),
                                subtitle: PosLocalization.tr(
                                    '100% paid now, zero due',
                                    settings: widget.settings),
                                icon: Icons.check_circle_outline_rounded,
                                selected: isFullPaid,
                                accent: const Color(0xFF10B981),
                                onTap: () {
                                  _paidAmountCtrl.text =
                                      _grandTotal.toStringAsFixed(2);
                                  setState(() {});
                                },
                              ),
                              modeCard(
                                title: 'Partial Payment',
                                subtitle: 'Pay part now, rest on credit',
                                icon: Icons.pie_chart_outline_rounded,
                                selected: isPartial,
                                accent: const Color(0xFFD97706),
                                onTap: () {
                                  if (isFullPaid || isCredit) {
                                    _paidAmountCtrl.text =
                                        (_grandTotal / 2).toStringAsFixed(2);
                                  }
                                  setState(() {});
                                },
                              ),
                              modeCard(
                                title: 'Credit (Full Due)',
                                subtitle: 'Add full bill to supplier khata',
                                icon: Icons.receipt_long_outlined,
                                selected: isCredit,
                                accent: const Color(0xFFEF4444),
                                onTap: () {
                                  _paidAmountCtrl.text = '0.00';
                                  setState(() {});
                                },
                              ),
                            ];
                            if (wideModes) {
                              return Row(
                                children: [
                                  Expanded(child: cards[0]),
                                  const SizedBox(width: 12),
                                  Expanded(child: cards[1]),
                                  const SizedBox(width: 12),
                                  Expanded(child: cards[2]),
                                ],
                              );
                            }
                            return Column(
                              children: [
                                cards[0],
                                const SizedBox(height: 8),
                                cards[1],
                                const SizedBox(height: 8),
                                cards[2],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),

                        LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth >= 900;
                            return Column(
                              children: [
                                if (isWide)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(flex: 3, child: amountPaidField),
                                      const SizedBox(width: 14),
                                      Expanded(
                                          flex: 2, child: paymentMethodField),
                                      const SizedBox(width: 14),
                                      Expanded(
                                          flex: 2, child: paymentAccountField),
                                      const SizedBox(width: 14),
                                      Expanded(flex: 2, child: dueSummaryCard),
                                    ],
                                  )
                                else ...[
                                  amountPaidField,
                                  const SizedBox(height: 12),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: paymentMethodField),
                                      const SizedBox(width: 10),
                                      Expanded(child: paymentAccountField),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  dueSummaryCard,
                                ],
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _paymentNoteCtrl,
                                  style: TextStyle(
                                      fontSize: 13, color: textPrimary),
                                  decoration: inputDeco.copyWith(
                                    prefixIcon: const Icon(Icons.notes_rounded,
                                        size: 18),
                                    hintText:
                                        'Payment note, Cheque number, or Bank transfer reference ID...',
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 24),

                // ================= Action Footer Bar =================
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: textSecondary,
                          side: BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () {
                          if (widget.onBackToList != null) {
                            widget.onBackToList!();
                          } else if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          }
                        },
                        child: Text(
                            PosLocalization.tr('Cancel / Discard',
                                settings: widget.settings),
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: Text(
                            PosLocalization.tr('Save & Print GRN (F2)',
                                settings: widget.settings),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: _isSaving
                            ? null
                            : () => _savePurchase(andPrint: true),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.check_circle_rounded, size: 18),
                        label: Text(
                            PosLocalization.tr(widget.purchaseToEdit != null
                                ? 'Update Purchase Invoice'
                                : 'Save Purchase Invoice'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        onPressed: _isSaving
                            ? null
                            : () => _savePurchase(andPrint: false),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ================= Sub-Field Widgets =================
  Widget _buildSupplierField(Color cardBg, Color borderColor, Color textPrimary,
      Color textSecondary, InputDecoration inputDeco, String currency) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(PosLocalization.tr('Supplier *', settings: widget.settings),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textPrimary)),
            InkWell(
              onTap: _openQuickAddSupplier,
              child: Row(
                children: [
                  const Icon(Icons.add_circle_outline_rounded,
                      size: 14, color: Color(0xFF4F46E5)),
                  const SizedBox(width: 4),
                  Text(
                      PosLocalization.tr('Add Supplier',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF4F46E5))),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        SearchableDropdownField<Contact>(
          selectedItem: _selectedSupplier,
          items: _suppliers,
          labelBuilder: (s) =>
              '${s.name}${s.balance > 0 ? " (Due: ${CurrencyFormatter.exact(s.balance, currency: '$currency ', settings: widget.settings)})" : ""}',
          subtitleBuilder: (s) => [
            if (s.phone.isNotEmpty) 'Ph: ${s.phone}',
            if (s.address.isNotEmpty) s.address,
          ].join(' • '),
          filter: (s, q) =>
              s.name.toLowerCase().contains(q) ||
              s.phone.toLowerCase().contains(q) ||
              s.address.toLowerCase().contains(q),
          placeholder: PosLocalization.tr('Select Supplier...',
              settings: widget.settings),
          searchHint: PosLocalization.tr('Search supplier by name or phone...',
              settings: widget.settings),
          prefixIcon: Icons.storefront_outlined,
          height: 40,
          onChanged: (val) => setState(() => _selectedSupplier = val),
        ),
        if (_selectedSupplier != null &&
            (_selectedSupplier!.phone.isNotEmpty ||
                _selectedSupplier!.address.isNotEmpty)) ...[
          const SizedBox(height: 4),
          Text(
            '${_selectedSupplier!.phone.isNotEmpty ? "Ph: ${_selectedSupplier!.phone} • " : ""}${_selectedSupplier!.address}',
            style: TextStyle(fontSize: 11, color: textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  Widget _buildRefNoField(Color textPrimary, InputDecoration inputDeco) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(PosLocalization.tr('Reference No', settings: widget.settings),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary)),
        const SizedBox(height: 5),
        TextFormField(
          controller: _refNoCtrl,
          style: TextStyle(fontSize: 13, color: textPrimary),
          decoration: inputDeco.copyWith(
              hintText: PosLocalization.tr('PO-2026-0001 / Vendor Inv No',
                  settings: widget.settings)),
        ),
      ],
    );
  }

  Widget _buildDateField(
      Color textPrimary, Color textSecondary, Color borderColor) {
    final formatted =
        DateFormat('dd MMM yyyy, hh:mm a').format(_purchaseDateTime);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(PosLocalization.tr('Purchase Date *', settings: widget.settings),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary)),
        const SizedBox(height: 5),
        InkWell(
          onTap: _pickDate,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: borderColor),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_rounded,
                    size: 16, color: Color(0xFF4F46E5)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    formatted,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Map<double, String> _purchaseTaxRateMap() {
    final presetRates = <double, String>{
      0.0: 'None (0%)',
      5.0: '5% Standard Tax',
      16.0: '16% Provincial Tax',
      18.0: '18% Federal GST',
    };
    if (!presetRates.containsKey(_taxRate)) {
      presetRates[_taxRate] = '${_taxRate.toStringAsFixed(2)}% Custom Tax';
    }
    return presetRates;
  }

  Map<String, String> _purchasePaymentMethodMap() {
    final presetMethods = <String, String>{
      'cash': 'Cash',
      'card': 'Card / Online',
      'cheque': 'Cheque',
      'bank_transfer': 'Bank Transfer',
      'other': 'Other',
      if (_selectedSupplier != null && _selectedSupplier!.balance < -0.005)
        'advance': 'Advance (Supplier Balance)',
    };
    final current = _paymentMethod.trim().isEmpty ? 'cash' : _paymentMethod;
    if (!presetMethods.containsKey(current)) {
      presetMethods[current] = current == 'advance'
          ? 'Advance (Supplier Balance)'
          : current.toUpperCase();
    }
    return presetMethods;
  }

  String get _safeDiscountType =>
      const {'none', 'fixed', 'percentage'}.contains(_discountType)
          ? _discountType
          : 'none';

  String get _safePayTermType =>
      const {'days', 'months'}.contains(_payTermType) ? _payTermType : 'days';

  Widget _buildStatusField(
      Color cardBg, Color textPrimary, InputDecoration inputDeco) {
    final statusOptions = <String, String>{
      'received': 'Received (Stock Added)',
      'partial': 'Partial (Partially Received)',
      'pending': 'Pending Approval',
      'ordered': 'Ordered',
    };
    final currentStatus = _status.trim().isEmpty ? 'received' : _status;
    if (!statusOptions.containsKey(currentStatus)) {
      statusOptions[currentStatus] = currentStatus.toUpperCase();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(PosLocalization.tr('Purchase Status *', settings: widget.settings),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary)),
        const SizedBox(height: 5),
        SmartMenuDropdown<String>(
          value: currentStatus,
          items: statusOptions.keys.toList(),
          decoration: inputDeco,
          textStyle: TextStyle(fontSize: 13, color: textPrimary),
          labelBuilder: (k) => statusOptions[k] ?? k.toUpperCase(),
          onChanged: (val) => setState(() => _status = val),
        ),
      ],
    );
  }

  Widget _buildLocationField(
      Color cardBg, Color textPrimary, InputDecoration inputDeco) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
            PosLocalization.tr('Receiving Business Location *',
                settings: widget.settings),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary)),
        const SizedBox(height: 5),
        SearchableDropdownField<BusinessLocation>(
          selectedItem: _selectedLocation,
          items: _locations,
          labelBuilder: (loc) => loc.name,
          subtitleBuilder: (loc) {
            final parts = [
              if (loc.city.isNotEmpty) loc.city,
              if (loc.landmark.isNotEmpty) loc.landmark,
            ];
            return parts.isEmpty ? null : parts.join(' • ');
          },
          filter: (loc, q) =>
              loc.name.toLowerCase().contains(q) ||
              loc.city.toLowerCase().contains(q) ||
              loc.landmark.toLowerCase().contains(q),
          placeholder: PosLocalization.tr('Select Business Location...',
              settings: widget.settings),
          searchHint: PosLocalization.tr('Search location...',
              settings: widget.settings),
          prefixIcon: Icons.location_on_outlined,
          height: 40,
          onChanged: (val) => setState(() {
            _selectedLocation = val;
            if (widget.purchaseToEdit == null) {
              _selectedPaymentAccount =
                  _resolveDefaultPaymentAccount(_paymentMethod);
            }
          }),
        ),
      ],
    );
  }

  Widget _buildPayTermField(Color cardBg, Color textPrimary,
      Color textSecondary, InputDecoration inputDeco) {
    final dueDate = _calculatedDueDate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
                PosLocalization.tr('Pay Term / Credit Period',
                    settings: widget.settings),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textPrimary)),
            if (dueDate != null)
              Text(
                'Due: ${DateFormat('dd MMM yyyy').format(dueDate)}',
                style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFEF4444)),
              ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextFormField(
                controller: _payTermNumberCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: InputValidators.integerFormatters,
                style: TextStyle(fontSize: 13, color: textPrimary),
                decoration: inputDeco.copyWith(hintText: 'e.g. 30'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: SmartMenuDropdown<String>(
                value: _safePayTermType,
                items: const ['days', 'months'],
                decoration: inputDeco,
                textStyle: TextStyle(fontSize: 13, color: textPrimary),
                labelBuilder: (val) => val == 'months' ? 'Months' : 'Days',
                onChanged: (val) => setState(() => _payTermType = val),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDocumentField(Color textPrimary, InputDecoration inputDeco) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Vendor Bill / Document Reference',
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary)),
        const SizedBox(height: 5),
        TextFormField(
          controller: _documentCtrl,
          style: TextStyle(fontSize: 13, color: textPrimary),
          decoration: inputDeco.copyWith(
              hintText: 'e.g. Physical Invoice / Bilty / Receipt No'),
        ),
      ],
    );
  }

  Widget _th(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: 0.2),
      ),
    );
  }

  Widget _calcChip(
      String label, String value, Color textSecondary, Color valueColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: textSecondary)),
        const SizedBox(height: 1),
        Text(value,
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.bold, color: valueColor)),
      ],
    );
  }

  Widget _quickPayChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF4F46E5).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF4F46E5)),
        ),
      ),
    );
  }
}
