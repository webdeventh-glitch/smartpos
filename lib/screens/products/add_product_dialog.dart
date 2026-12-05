import 'dart:math';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/app_logger.dart';
import '../../services/database_service.dart';
import '../../services/regional_data_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/barcode_type_badge.dart';
import '../../widgets/product_thumbnail.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../services/localization_service.dart';
import 'components/product_secondary_units_section.dart';

class AddProductDialog extends StatefulWidget {
  final Product? productToEdit;
  final VoidCallback onProductSaved;

  const AddProductDialog(
      {super.key, this.productToEdit, required this.onProductSaved});

  @override
  State<AddProductDialog> createState() => _AddProductDialogState();
}

class _AddProductDialogState extends State<AddProductDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _skuController;
  late TextEditingController _barcodeController;
  late TextEditingController _purchasePriceController;
  late TextEditingController _marginController;
  late TextEditingController _sellingPriceController;
  late TextEditingController _stockController;
  late TextEditingController _alertController;
  late TextEditingController _batchController;
  late TextEditingController _expiryController;
  late TextEditingController _bonusMinController;
  late TextEditingController _bonusController;
  late TextEditingController _packSizeController;

  String _selectedUnit = 'Piece (Pc)';
  List<String> _unitOptions =
      UnitCatalogPresets.baseUnits.map((u) => u.displayLabel).toList();
  List<Unit> _dbUnits = [];
  List<ProductSecondaryUnit> _secondaryUnits = [];
  Category? _selectedCategory;
  Brand? _selectedBrand;
  List<Category> _categories = [];
  List<Brand> _brands = [];
  BusinessSettings? _settings;
  bool _loading = true;
  bool _isSaving = false;
  bool _isPickingImage = false;
  bool _isFeatured = false;
  bool _isExpirable = false;
  String? _pickedImagePath;

  @override
  void initState() {
    super.initState();
    final p = widget.productToEdit;
    _pickedImagePath = p?.resolvedImagePath;
    _isFeatured = p?.isFeatured ?? false;
    _isExpirable = p != null &&
        (p.isExpirable ||
            (p.expiryDate != null && p.expiryDate!.trim().isNotEmpty));
    _nameController = TextEditingController(text: p?.name ?? '');
    _skuController = TextEditingController(text: p?.sku ?? '');
    _barcodeController = TextEditingController(text: p?.barcode ?? '');
    _purchasePriceController = TextEditingController(
        text: p != null ? p.purchasePrice.toStringAsFixed(2) : '0.00');
    _sellingPriceController = TextEditingController(
        text: p != null ? p.sellingPrice.toStringAsFixed(2) : '');

    final cost = p != null && p.purchasePrice > 0 ? p.purchasePrice : 100.0;
    final sell = p != null && p.sellingPrice > 0 ? p.sellingPrice : 125.0;
    final margin = cost > 0 ? ((sell - cost) / cost) * 100 : 25.0;
    _marginController = TextEditingController(
        text: p != null ? margin.toStringAsFixed(1) : '25.0');

    _stockController = TextEditingController(
        text: p != null ? p.stockQuantity.toInt().toString() : '20');
    _alertController = TextEditingController(
        text: p != null ? p.alertQuantity.toInt().toString() : '5');
    _batchController = TextEditingController(text: p?.batchNumber ?? '');
    _expiryController = TextEditingController(text: p?.expiryDate ?? '');
    _bonusMinController = TextEditingController(
        text: p != null
            ? (p.bonusMinQty.truncateToDouble() == p.bonusMinQty
                ? p.bonusMinQty.toInt().toString()
                : p.bonusMinQty.toString())
            : '1');
    _bonusController = TextEditingController(
        text: p != null
            ? (p.bonusQty.truncateToDouble() == p.bonusQty
                ? p.bonusQty.toInt().toString()
                : p.bonusQty.toString())
            : '0');
    _packSizeController = TextEditingController(
        text: p?.packSize != null ? p!.packSize.toString() : '1');
    if (p != null) {
      final raw = p.unit.trim();
      final matchedPreset =
          UnitCatalogPresets.baseUnits.cast<UnitPreset?>().firstWhere(
                (u) =>
                    u!.displayLabel.toLowerCase() == raw.toLowerCase() ||
                    u.actualName.toLowerCase() == raw.toLowerCase() ||
                    u.shortName.toLowerCase() == raw.toLowerCase(),
                orElse: () => null,
              );
      _selectedUnit =
          matchedPreset?.displayLabel ?? (raw.isNotEmpty ? raw : 'Piece (Pc)');
      if (p.secondaryUnits.isNotEmpty) {
        _secondaryUnits = List<ProductSecondaryUnit>.from(p.secondaryUnits);
      } else if (p.secondaryUnit != null &&
          p.secondaryUnit!.trim().isNotEmpty &&
          p.packSize > 1) {
        _secondaryUnits = [
          ProductSecondaryUnit(
            unitName: p.secondaryUnit!.trim(),
            shortName: p.secondaryUnit!.trim(),
            quantityPerParent: p.packSize,
          ),
        ];
      }
    }

    _loadMeta();
  }

  void _onCostChanged(String val) {
    final cost = double.tryParse(val.trim()) ?? 0.0;
    final margin = double.tryParse(_marginController.text.trim()) ?? 0.0;
    if (cost > 0 && margin > 0) {
      final sell = cost * (1 + (margin / 100));
      _sellingPriceController.text = sell.toStringAsFixed(2);
    }
  }

  void _onMarginChanged(String val) {
    final margin = double.tryParse(val.trim()) ?? 0.0;
    final cost = double.tryParse(_purchasePriceController.text.trim()) ?? 0.0;
    if (cost > 0) {
      final sell = cost * (1 + (margin / 100));
      _sellingPriceController.text = sell.toStringAsFixed(2);
    }
  }

  void _onSellingChanged(String val) {
    final sell = double.tryParse(val.trim()) ?? 0.0;
    final cost = double.tryParse(_purchasePriceController.text.trim()) ?? 0.0;
    if (cost > 0 && sell > cost) {
      final margin = ((sell - cost) / cost) * 100;
      _marginController.text = margin.toStringAsFixed(1);
    }
  }

  Future<void> _loadMeta() async {
    final db = await DatabaseService.initialize();
    final cats = await db.getCategories();
    final brs = await db.getBrands();
    final dbUnits = await db.getUnits();
    final settings = await db.getBusinessSettings();

    if (mounted) {
      setState(() {
        _categories = cats;
        _brands = brs;
        _settings = settings;
        _dbUnits = dbUnits;
        final mergedUnits = <String>{
          for (final u in UnitCatalogPresets.baseUnits) u.displayLabel,
          for (final u in dbUnits.where((u) => u.isBase)) u.displayLabel,
          if (_selectedUnit.trim().isNotEmpty) _selectedUnit.trim(),
        };
        _unitOptions = mergedUnits.toList();
        if (!_unitOptions.contains(_selectedUnit)) {
          _selectedUnit = _unitOptions.first;
        }
        if (cats.isNotEmpty) {
          _selectedCategory = widget.productToEdit?.categoryId != null
              ? cats.firstWhere((c) => c.id == widget.productToEdit!.categoryId,
                  orElse: () => cats.first)
              : cats.first;
        }
        if (brs.isNotEmpty) {
          _selectedBrand = widget.productToEdit?.brandId != null
              ? brs.firstWhere((b) => b.id == widget.productToEdit!.brandId,
                  orElse: () => brs.first)
              : brs.first;
        }
        _loading = false;
      });
    }
  }

  void _generateSku() {
    final code =
        '${_selectedCategory?.code ?? "PRD"}-${1000 + Random().nextInt(9000)}';
    setState(() {
      _skuController.text = code;
      if (_barcodeController.text.isEmpty) {
        _barcodeController.text = code;
      }
    });
  }

  Future<void> _save() async {
    if (_skuController.text.trim().isEmpty) {
      _generateSku();
    }
    if (_purchasePriceController.text.trim().isEmpty) {
      _purchasePriceController.text = '0.00';
    }
    if (_stockController.text.trim().isEmpty) {
      _stockController.text = '0';
    }
    if (_nameController.text.trim().isEmpty &&
        _selectedBrand != null &&
        _selectedBrand!.name.isNotEmpty &&
        _selectedBrand!.name != 'Standard') {
      final catPart = (_selectedCategory != null &&
              _selectedCategory!.name.isNotEmpty &&
              _selectedCategory!.name != 'General')
          ? ' ${_selectedCategory!.name}'
          : '';
      _nameController.text = '${_selectedBrand!.name}$catPart'.trim();
    }

    if (!_formKey.currentState!.validate()) {
      final missing = <String>[];
      if (_nameController.text.trim().isEmpty) missing.add('Product Name');
      if (_sellingPriceController.text.trim().isEmpty) {
        missing.add('Selling Price');
      }
      AppToast.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          content: Text(
            missing.isNotEmpty
                ? 'Please fill required fields: ${missing.join(", ")}'
                : 'Please fill all required fields',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      );
      return;
    }

    final purchaseVal =
        double.tryParse(_purchasePriceController.text.trim()) ?? 0.0;
    final sellingVal =
        double.tryParse(_sellingPriceController.text.trim()) ?? 0.0;
    final curSymbol = _settings?.currencySymbol ?? 'Rs';
    if (purchaseVal > 0 && sellingVal < purchaseVal) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Loss Guard: Selling price ($curSymbol$sellingVal) cannot be lower than purchase cost ($curSymbol$purchaseVal)!',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final db = await DatabaseService.initialize();
      double resolvedStock =
          double.tryParse(_stockController.text.trim()) ?? 0.0;
      if (widget.productToEdit?.id != null) {
        final liveProduct = await db.getProductById(widget.productToEdit!.id!);
        if (liveProduct != null) {
          final initialShown =
              widget.productToEdit!.stockQuantity.toInt().toString();
          if (_stockController.text.trim() == initialShown) {
            resolvedStock = liveProduct.stockQuantity;
          }
        }
      }

      final existing = widget.productToEdit;
      final product = Product(
        id: existing?.id,
        name: InputValidators.toTitleCase(_nameController.text),
        sku: _skuController.text.trim(),
        barcode: _barcodeController.text.trim().isEmpty
            ? _skuController.text.trim()
            : _barcodeController.text.trim(),
        type: existing?.type ?? 'single',
        barcodeType: existing?.barcodeType ??
            BarcodeTypeBadge.normalize(_settings?.defaultBarcodeType),
        categoryId: _selectedCategory?.id,
        categoryName: _selectedCategory?.name ?? 'General',
        brandId: _selectedBrand?.id,
        brandName: _selectedBrand?.name ?? 'Standard',
        unit: _selectedUnit,
        purchasePrice:
            double.tryParse(_purchasePriceController.text.trim()) ?? 0.0,
        sellingPrice:
            double.tryParse(_sellingPriceController.text.trim()) ?? 0.0,
        stockQuantity: resolvedStock,
        alertQuantity: double.tryParse(_alertController.text.trim()) ?? 5.0,
        imageColor: (existing?.imageColor?.startsWith('#') ?? false)
            ? existing!.imageColor
            : '#004EEB',
        imagePath: _pickedImagePath,
        warranty: existing?.warranty,
        batchNumber: _batchController.text.trim().isNotEmpty
            ? _batchController.text.trim()
            : null,
        expiryDate: (_isExpirable && _expiryController.text.trim().isNotEmpty)
            ? _expiryController.text.trim()
            : null,
        bonusMinQty: () {
          final parsed =
              double.tryParse(_bonusMinController.text.trim()) ?? 1.0;
          return parsed <= 0 ? 1.0 : parsed;
        }(),
        bonusQty: double.tryParse(_bonusController.text.trim()) ?? 0.0,
        packSize: _secondaryUnits.isNotEmpty
            ? _secondaryUnits.first.resolveBaseMultiplier(_secondaryUnits)
            : (double.tryParse(_packSizeController.text.trim()) ?? 1.0),
        secondaryUnit:
            _secondaryUnits.isNotEmpty ? _secondaryUnits.first.unitName : null,
        secondaryUnitsJson: ProductSecondaryUnit.encodeList(_secondaryUnits),
        rackLocation: existing?.rackLocation,
        taxRateId: existing?.taxRateId,
        taxGroupId: existing?.taxGroupId,
        taxInclusive: existing?.taxInclusive ?? false,
        isFeatured: _isFeatured,
        isExpirable: _isExpirable,
        manageStock: existing?.manageStock ?? true,
        description: existing?.description,
        subCategory: existing?.subCategory,
      );

      if (widget.productToEdit == null) {
        await db.addProduct(product);
      } else {
        await db.updateProduct(product);
      }

      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Success: Product "${product.name}" and ${product.stockQuantity.toInt()} units stock saved successfully!',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
        widget.onProductSaved();
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _pickProductImage() async {
    if (_isPickingImage) return;
    setState(() => _isPickingImage = true);
    try {
      final picked = await NativeFileHelper.pickProductImage(
        existingImagePath: _pickedImagePath,
      );
      if (picked != null && mounted) {
        setState(() => _pickedImagePath = picked);
      }
    } finally {
      if (mounted) {
        setState(() => _isPickingImage = false);
      }
    }
  }

  Future<void> _pickExpiryDate() async {
    DateTime initial = DateTime.now().add(const Duration(days: 365 * 2));
    final text = _expiryController.text.trim();
    if (text.isNotEmpty) {
      try {
        final clean = text.replaceAll('/', '-');
        final parts = clean.split('-');
        if (parts.length == 2) {
          int m = int.tryParse(parts[0]) ?? 1;
          int y = int.tryParse(parts[1]) ?? DateTime.now().year;
          if (parts[0].length == 4) {
            y = int.tryParse(parts[0]) ?? DateTime.now().year;
            m = int.tryParse(parts[1]) ?? 1;
          }
          if (y < 100) y += 2000;
          if (m >= 1 && m <= 12) {
            initial = DateTime(y, m, 1);
          }
        }
      } catch (e, st) {
        AppLogger.warning(
            'AddProductDialog', 'Failed parsing expiry date "$text"', e, st);
      }
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2045),
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'SELECT EXPIRY DATE',
    );

    if (picked != null) {
      final formatted =
          '${picked.month.toString().padLeft(2, '0')}-${picked.year}';
      setState(() {
        _expiryController.text = formatted;
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _skuController.dispose();
    _barcodeController.dispose();
    _purchasePriceController.dispose();
    _marginController.dispose();
    _sellingPriceController.dispose();
    _stockController.dispose();
    _alertController.dispose();
    _batchController.dispose();
    _expiryController.dispose();
    _bonusMinController.dispose();
    _bonusController.dispose();
    _packSizeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = _settings?.currencySymbol ?? 'Rs';
    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: SizedBox(
        width: 620,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  widget.productToEdit == null
                                      ? Icons.add_box_outlined
                                      : Icons.edit_note,
                                  color: isDark
                                      ? const Color(0xFF818CF8)
                                      : const Color(0xFF004EEB),
                                  size: 24,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  widget.productToEdit == null
                                      ? 'Add New Product'
                                      : 'Edit Product',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                            IconButton(
                              icon: Icon(Icons.close,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B)),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                        Divider(
                            height: 20,
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),

                        // Name
                        TextFormField(
                          controller: _nameController,
                          inputFormatters: InputValidators.titleCaseFormatters,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr('Product Name *'),
                            hintText: PosLocalization.tr(
                                'e.g. Wireless Ergonomic Mouse'),
                            isDense: true,
                          ),
                          validator: (v) => InputValidators.personOrTitleName(
                            v,
                            label: 'Product Name',
                          ),
                        ),
                        const SizedBox(height: 14),

                        // SKU & Barcode Row
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _skuController,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'SKU (Stock Keeping Unit) *'),
                                  hintText:
                                      PosLocalization.tr('e.g. ELEC-1042'),
                                  isDense: true,
                                  suffixIcon: IconButton(
                                    tooltip: PosLocalization.tr('Generate SKU'),
                                    icon: const Icon(Icons.auto_fix_high,
                                        size: 18, color: Color(0xFF004EEB)),
                                    onPressed: _generateSku,
                                  ),
                                ),
                                validator: (v) => v == null || v.trim().isEmpty
                                    ? 'SKU is required'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _barcodeController,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Barcode (EAN/UPC/Code128)'),
                                  hintText: PosLocalization.tr(
                                      'Leave blank to match SKU'),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Category & Brand
                        Row(
                          children: [
                            Expanded(
                              child: SearchableDropdownField<Category>(
                                label: PosLocalization.tr('Category'),
                                selectedItem: _selectedCategory,
                                items: _categories,
                                labelBuilder: (c) => c.name,
                                placeholder:
                                    PosLocalization.tr('Select Category...'),
                                searchHint:
                                    PosLocalization.tr('Search category...'),
                                prefixIcon: Icons.category_outlined,
                                height: 40,
                                allowClear: true,
                                onChanged: (val) =>
                                    setState(() => _selectedCategory = val),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: SearchableDropdownField<Brand>(
                                label: PosLocalization.tr('Brand'),
                                selectedItem: _selectedBrand,
                                items: _brands,
                                labelBuilder: (b) => b.name,
                                placeholder:
                                    PosLocalization.tr('Select Brand...'),
                                searchHint:
                                    PosLocalization.tr('Search brand...'),
                                prefixIcon: Icons.branding_watermark_outlined,
                                height: 40,
                                allowClear: true,
                                onChanged: (val) =>
                                    setState(() => _selectedBrand = val),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 155,
                              child: SmartMenuDropdown<String>(
                                value: _unitOptions.contains(_selectedUnit)
                                    ? _selectedUnit
                                    : _unitOptions.first,
                                items: _unitOptions,
                                labelBuilder: (u) => u,
                                decoration: const InputDecoration(
                                  labelText: 'Base Unit',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (val) =>
                                    setState(() => _selectedUnit = val),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ProductSecondaryUnitsSection(
                          baseUnitLabel: _selectedUnit,
                          dbUnits: _dbUnits,
                          secondaryUnits: _secondaryUnits,
                          onCustomUnitCreated: _loadMeta,
                          onChanged: (next) {
                            setState(() {
                              _secondaryUnits = next;
                              if (next.isNotEmpty) {
                                _packSizeController.text =
                                    ProductSecondaryUnit.formatQty(
                                  next.first.resolveBaseMultiplier(next),
                                );
                              } else {
                                _packSizeController.text = '1';
                              }
                            });
                          },
                        ),
                        const SizedBox(height: 14),

                        // Pricing: Purchase Price, Profit Margin %, Selling Price
                        Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: TextFormField(
                                controller: _purchasePriceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                onChanged: _onCostChanged,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr('Cost Price'),
                                  prefixText: '$currency ',
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    InputValidators.nonNegativeDecimal(v,
                                        label: 'Cost Price'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _marginController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                onChanged: _onMarginChanged,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF10B981)),
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr('Margin %'),
                                  suffixText: '%',
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    InputValidators.nonNegativeDecimal(v,
                                        label: 'Margin %'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 4,
                              child: TextFormField(
                                controller: _sellingPriceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                onChanged: _onSellingChanged,
                                decoration: InputDecoration(
                                  labelText:
                                      PosLocalization.tr('Selling Price *'),
                                  prefixText: '$currency ',
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    InputValidators.positiveDecimal(v,
                                        label: 'Selling Price'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Initial Stock & Alert Quantity
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _stockController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Opening Stock Quantity'),
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    InputValidators.nonNegativeDecimal(v,
                                        label: 'Opening Stock'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _alertController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                decoration: InputDecoration(
                                  labelText: PosLocalization.tr(
                                      'Alert Quantity (Reorder Point)'),
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    InputValidators.nonNegativeDecimal(v,
                                        label: 'Alert Quantity'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Optional: Batch Number & Expiry Date (ONLY if enabled in settings)
                        if (_settings?.isBatchExpiryEnabled == true ||
                            _settings?.isPharmacy == true) ...[
                          const SizedBox(height: 10),
                          CheckboxListTile(
                            value: _isExpirable,
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              PosLocalization.tr(
                                  'Expirable Product (Track Expiry Date)'),
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            onChanged: (v) {
                              setState(() {
                                _isExpirable = v ?? false;
                                if (!_isExpirable) _expiryController.clear();
                              });
                            },
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _batchController,
                                  decoration: InputDecoration(
                                    labelText:
                                        PosLocalization.tr('Batch / Lot No'),
                                    hintText: 'e.g. 02260',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              if (_isExpirable) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _expiryController,
                                    decoration: InputDecoration(
                                      labelText: PosLocalization.tr(
                                          'Expiry Date (MM-YYYY)'),
                                      hintText: 'e.g. 12-2028',
                                      isDense: true,
                                      suffixIcon: IconButton(
                                        icon: const Icon(Icons.calendar_month,
                                            size: 18, color: Color(0xFF004EEB)),
                                        tooltip: PosLocalization.tr(
                                            'Select Expiry Date'),
                                        onPressed: _pickExpiryDate,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                        if (_settings?.enableBonusSystem == true) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _bonusMinController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters:
                                      InputValidators.decimalFormatters,
                                  decoration: InputDecoration(
                                    labelText: PosLocalization.tr(
                                        'Bonus Min Paid Qty'),
                                    hintText: '1',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _bonusController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters:
                                      InputValidators.decimalFormatters,
                                  decoration: InputDecoration(
                                    labelText:
                                        PosLocalization.tr('Bonus Free Qty'),
                                    hintText: '0',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),

                        // Product Image Upload & Preview
                        Row(
                          children: [
                            ProductThumbnail(
                              imagePath: _pickedImagePath,
                              imageColor:
                                  widget.productToEdit?.imageColor ?? '#004EEB',
                              size: 48,
                              borderRadius: 8,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed:
                                    _isPickingImage ? null : _pickProductImage,
                                icon:
                                    const Icon(Icons.image_outlined, size: 18),
                                label: Text(
                                  _isPickingImage
                                      ? 'Processing Image...'
                                      : (_pickedImagePath != null
                                          ? 'Change Product Image'
                                          : 'Select Product Image (Compressed)'),
                                ),
                              ),
                            ),
                            if (_pickedImagePath != null) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: PosLocalization.tr('Remove Image'),
                                onPressed: () =>
                                    setState(() => _pickedImagePath = null),
                                icon: const Icon(Icons.delete_outline,
                                    color: Colors.redAccent),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              PosLocalization.tr(
                                  'Featured Product (Show in POS Featured filter)'),
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                          value: _isFeatured,
                          onChanged: (val) => setState(() => _isFeatured = val),
                        ),
                        const SizedBox(height: 12),

                        // Save buttons
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: Text(PosLocalization.tr('Cancel'),
                                  style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B))),
                            ),
                            const SizedBox(width: 12),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 24, vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.save, size: 18),
                              label: Text(
                                _isSaving ? 'Saving...' : 'Save Product',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              onPressed: _isSaving ? null : _save,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
