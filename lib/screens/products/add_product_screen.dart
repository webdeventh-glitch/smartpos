import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p_path;
import '../../models/models.dart';
import '../../navigation/app_routes.dart';
import '../../services/app_logger.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/regional_data_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/barcode_type_badge.dart';
import '../../widgets/product_thumbnail.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import 'components/product_secondary_units_section.dart';
import '../../utils/currency_formatter.dart';

class AddProductScreen extends StatefulWidget {
  final BusinessSettings settings;
  final Product? productToEdit;
  final bool isDuplicate;
  final VoidCallback onProductCreated;
  final VoidCallback onCancel;

  const AddProductScreen({
    super.key,
    required this.settings,
    this.productToEdit,
    this.isDuplicate = false,
    required this.onProductCreated,
    required this.onCancel,
  });

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _nameFocusNode = FocusNode();

  // Text Controllers
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _alertQtyCtrl = TextEditingController(text: '5');
  final _purchasePriceCtrl = TextEditingController(text: '100.00');
  final _profitMarginCtrl = TextEditingController(text: '25.0');
  final _sellingPriceCtrl = TextEditingController(text: '125.00');
  final _openingStockCtrl = TextEditingController(text: '0');
  final _descCtrl = TextEditingController();
  final _imageCtrl = TextEditingController();

  // Medication / Distribution Specific Controllers
  final _batchCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  final _bonusMinQtyCtrl = TextEditingController(text: '1');
  final _bonusQtyCtrl = TextEditingController(text: '0');
  final _packSizeCtrl = TextEditingController(text: '1');
  final _rackLocationCtrl = TextEditingController();

  // Dropdown States
  String _barcodeType = BarcodeTypeBadge.code128;

  String _productType = 'single'; // 'single' or 'variable'
  List<ProductVariation> _variations = [];

  String _selectedUnit = 'Piece (Pc)';
  final List<String> _units = [];
  List<Unit> _dbUnits = [];
  List<ProductSecondaryUnit> _secondaryUnits = [];

  List<Category> _categories = [];
  Category? _selectedCategory;

  List<Brand> _brands = [];
  Brand? _selectedBrand;

  List<Warranty> _warranties = [];
  Warranty? _selectedWarranty;

  List<TaxRate> _taxRates = [];
  List<TaxGroup> _taxGroups = [];
  int? _selectedTaxRateId;
  int? _selectedTaxGroupId;
  bool _taxInclusive = false;

  String? _selectedSubCategory;

  bool _manageStock = true;
  bool _isFeatured = false;
  bool _isExpirable = false;
  final String _selectedLocation = 'Main Branch HQ';
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isPickingImage = false;
  String _selectedColor = '#004EEB';
  String? _pickedImagePath;
  List<VariationTemplate> _variationTemplates = [];

  @override
  void initState() {
    super.initState();
    _barcodeType =
        BarcodeTypeBadge.normalize(widget.settings.defaultBarcodeType);
    _loadMetadata();
    _autoGenerateSku();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _nameFocusNode.dispose();
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _barcodeCtrl.dispose();
    _alertQtyCtrl.dispose();
    _purchasePriceCtrl.dispose();
    _profitMarginCtrl.dispose();
    _sellingPriceCtrl.dispose();
    _openingStockCtrl.dispose();
    _descCtrl.dispose();
    _imageCtrl.dispose();
    _batchCtrl.dispose();
    _expiryCtrl.dispose();
    _bonusMinQtyCtrl.dispose();
    _bonusQtyCtrl.dispose();
    _packSizeCtrl.dispose();
    _rackLocationCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    final db = await DatabaseService.initialize();
    final cats = await db.getCategories();
    final brs = await db.getBrands();
    final wars = await db.getWarranties();
    final unList = await db.getUnits();
    final tRates = await db.getTaxRates();
    final tGroups = await db.getTaxGroups();
    final varTemplates = await db.getVariationTemplates();
    final bizSettings = await db.getBusinessSettings();
    List<ProductVariation> loadedVars = [];
    Product? freshProductToEdit = widget.productToEdit;
    if (widget.productToEdit != null && widget.productToEdit!.id != null) {
      freshProductToEdit =
          (await db.getProductById(widget.productToEdit!.id!)) ??
              widget.productToEdit;
      loadedVars = await db.getProductVariations(widget.productToEdit!.id!);
    }

    if (mounted) {
      setState(() {
        _categories = cats;
        _brands = brs;
        _warranties = wars;
        _dbUnits = unList;
        _taxRates = tRates;
        _taxGroups = tGroups;
        _variationTemplates = varTemplates;
        _units.clear();
        final seenKeys = <String>{};
        for (final preset in UnitCatalogPresets.baseUnits) {
          final label = preset.displayLabel;
          final key =
              '${preset.actualName.toLowerCase()}|${preset.shortName.toLowerCase()}';
          seenKeys.add(key);
          _units.add(label);
        }
        for (final u in unList.where((u) => u.isBase)) {
          final label = u.displayLabel;
          final key =
              '${u.actualName.toLowerCase()}|${u.shortName.toLowerCase()}';
          if (!seenKeys.contains(key) && !_units.contains(label)) {
            seenKeys.add(key);
            _units.add(label);
          }
        }
        if (freshProductToEdit != null) {
          final p = freshProductToEdit;
          final isDup = widget.isDuplicate;
          _nameCtrl.text = isDup ? '${p.name} (Copy)' : p.name;
          if (!isDup) {
            _skuCtrl.text = p.sku;
            _barcodeCtrl.text = p.barcode;
          } else {
            _barcodeCtrl.clear();
          }
          _alertQtyCtrl.text = p.alertQuantity.toString();
          _purchasePriceCtrl.text = p.purchasePrice.toStringAsFixed(2);
          final margin = p.purchasePrice > 0
              ? (((p.sellingPrice - p.purchasePrice) / p.purchasePrice) * 100)
              : 0.0;
          _profitMarginCtrl.text = margin.toStringAsFixed(1);
          _sellingPriceCtrl.text = p.sellingPrice.toStringAsFixed(2);
          _openingStockCtrl.text = isDup ? '0' : p.stockQuantity.toString();
          _barcodeType = BarcodeTypeBadge.normalize(p.barcodeType);
          _productType = p.type;
          _manageStock = p.manageStock;
          _isFeatured = p.isFeatured;
          _selectedUnit = p.unit;
          if (_units.isNotEmpty && !_units.contains(_selectedUnit)) {
            final matched = _units.firstWhere(
              (it) => it.toLowerCase().contains(_selectedUnit.toLowerCase()),
              orElse: () => _selectedUnit,
            );
            _selectedUnit = matched;
          }
          final existingImg = p.resolvedImagePath;
          if (existingImg != null && File(existingImg).existsSync()) {
            _pickedImagePath = existingImg;
            _imageCtrl.text = p_path.basename(existingImg);
            _selectedColor =
                (p.imageColor != null && p.imageColor!.startsWith('#'))
                    ? p.imageColor!
                    : '#4F46E5';
          } else {
            _pickedImagePath = existingImg;
            _selectedColor =
                (p.imageColor != null && p.imageColor!.startsWith('#'))
                    ? p.imageColor!
                    : '#4F46E5';
            _imageCtrl.text = 'Badge ($_selectedColor)';
          }
          _batchCtrl.text = p.batchNumber ?? '';
          _expiryCtrl.text = p.expiryDate ?? '';
          _isExpirable = p.isExpirable ||
              (p.expiryDate != null && p.expiryDate!.trim().isNotEmpty);
          _bonusMinQtyCtrl.text =
              p.bonusMinQty.truncateToDouble() == p.bonusMinQty
                  ? p.bonusMinQty.toInt().toString()
                  : p.bonusMinQty.toString();
          _bonusQtyCtrl.text = p.bonusQty.truncateToDouble() == p.bonusQty
              ? p.bonusQty.toInt().toString()
              : p.bonusQty.toString();
          _packSizeCtrl.text = p.packSize.toString();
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
          } else {
            _secondaryUnits = [];
          }
          _rackLocationCtrl.text = p.rackLocation ?? '';
          _descCtrl.text = p.description ?? '';
          _selectedSubCategory =
              (p.subCategory != null && p.subCategory!.trim().isNotEmpty)
                  ? p.subCategory
                  : null;
          _selectedCategory =
              cats.where((c) => c.id == p.categoryId).firstOrNull ??
                  (cats.isNotEmpty ? cats.first : null);
          _selectedBrand = brs.where((b) => b.id == p.brandId).firstOrNull ??
              (brs.isNotEmpty ? brs.first : null);
          _selectedWarranty =
              wars.where((w) => w.name == p.warranty).firstOrNull ??
                  (wars.isNotEmpty ? wars.first : null);
          _selectedTaxRateId = p.taxRateId;
          _selectedTaxGroupId = p.taxGroupId;
          _taxInclusive = p.taxInclusive;
          _variations = isDup
              ? loadedVars
                  .map((v) => ProductVariation(
                        name: v.name,
                        subSku: '${v.subSku}-COPY',
                        purchasePrice: v.purchasePrice,
                        sellingPrice: v.sellingPrice,
                        stockQuantity: 0.0,
                      ))
                  .toList()
              : List.from(loadedVars);
          if (isDup) {
            _autoGenerateSku();
          }
        } else {
          if (_units.isNotEmpty && !_units.contains(_selectedUnit)) {
            final defaultMatch = _units.firstWhere(
              (it) =>
                  it.toLowerCase().contains('piece') ||
                  it.toLowerCase().contains('pc'),
              orElse: () => _units.first,
            );
            _selectedUnit = defaultMatch;
          }
          if (cats.isNotEmpty) _selectedCategory = cats.first;
          if (brs.isNotEmpty) _selectedBrand = brs.first;
          if (wars.isNotEmpty) _selectedWarranty = wars.first;
          _barcodeType = BarcodeTypeBadge.normalize(
            bizSettings.defaultBarcodeType.isNotEmpty
                ? bizSettings.defaultBarcodeType
                : widget.settings.defaultBarcodeType,
          );
          _autoGenerateSku();
        }
        _isLoading = false;
      });
    }
  }

  void _showQuickAddUnitDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nameCtrl = TextEditingController();
    final shortCtrl = TextEditingController();
    final multCtrl = TextEditingController(text: '1');
    bool allowDecimal = false;
    bool isMultipleOfOther = false;
    int? selectedBaseUnit;
    String? generalError;
    String? nameError;
    String? shortError;
    String? multError;
    String? baseUnitError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final baseCandidates = _dbUnits
              .where((u) => u.id != null && u.baseUnitId == null)
              .toList();
          final safeBaseId = baseCandidates.any((u) => u.id == selectedBaseUnit)
              ? selectedBaseUnit
              : null;
          final unitPreview = nameCtrl.text.trim().isNotEmpty
              ? nameCtrl.text.trim()
              : (shortCtrl.text.trim().isNotEmpty
                  ? shortCtrl.text.trim()
                  : 'New Unit');

          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Add Unit',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        IconButton(
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => Navigator.pop(ctx)),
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
                          borderRadius: BorderRadius.circular(10),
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
                    _buildFieldLabel(
                        'Name (e.g. Solar Panel Container, Strip, Box)',
                        isRequired: true),
                    const SizedBox(height: 4),
                    TextFormField(
                        controller: nameCtrl,
                        onChanged: (_) => setDlgState(() {
                              nameError = null;
                              generalError = null;
                            }),
                        decoration: _inputDecor('e.g. Solar Panel Container')
                            .copyWith(errorText: nameError, errorMaxLines: 2)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildFieldLabel('Short name', isRequired: true),
                              const SizedBox(height: 4),
                              TextFormField(
                                  controller: shortCtrl,
                                  onChanged: (_) => setDlgState(() {
                                        shortError = null;
                                        generalError = null;
                                      }),
                                  decoration: _inputDecor('e.g. Con').copyWith(
                                      errorText: shortError, errorMaxLines: 2)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildFieldLabel('Allow decimal?'),
                              const SizedBox(height: 4),
                              SwitchListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(allowDecimal ? 'Yes' : 'No',
                                    style: const TextStyle(fontSize: 12)),
                                value: allowDecimal,
                                onChanged: (v) =>
                                    setDlgState(() => allowDecimal = v),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setDlgState(() {
                        isMultipleOfOther = !isMultipleOfOther;
                        if (!isMultipleOfOther) {
                          selectedBaseUnit = null;
                          multCtrl.text = '1';
                        } else if (safeBaseId == null &&
                            baseCandidates.isNotEmpty) {
                          selectedBaseUnit = baseCandidates.first.id;
                        }
                      }),
                      child: Row(
                        children: [
                          Checkbox(
                            value: isMultipleOfOther,
                            activeColor: const Color(0xFF4F46E5),
                            onChanged: (v) => setDlgState(() {
                              isMultipleOfOther = v ?? false;
                              if (!isMultipleOfOther) {
                                selectedBaseUnit = null;
                                multCtrl.text = '1';
                              } else if (safeBaseId == null &&
                                  baseCandidates.isNotEmpty) {
                                selectedBaseUnit = baseCandidates.first.id;
                              }
                            }),
                          ),
                          const Text('Add as multiple of other unit',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    if (isMultipleOfOther) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            Flexible(
                              flex: 3,
                              child: Text('1 $unitPreview',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Text('=',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold)),
                            ),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: multCtrl,
                                onChanged: (_) => setDlgState(() {
                                  multError = null;
                                  generalError = null;
                                }),
                                textAlign: TextAlign.center,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: _inputDecor('20').copyWith(
                                    errorText: multError, errorMaxLines: 2),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 4,
                              child: SmartMenuDropdown<int?>(
                                value: safeBaseId,
                                items: baseCandidates.map((u) => u.id).toList(),
                                decoration: _inputDecor('Base Unit').copyWith(
                                    errorText: baseUnitError, errorMaxLines: 2),
                                hintText: 'Base Unit',
                                textStyle: const TextStyle(fontSize: 12),
                                labelBuilder: (id) {
                                  final u = baseCandidates
                                      .where((c) => c.id == id)
                                      .firstOrNull;
                                  return u == null
                                      ? 'Base Unit'
                                      : '${u.actualName} (${u.shortName})';
                                },
                                onChanged: (v) => setDlgState(() {
                                  selectedBaseUnit = v;
                                  baseUnitError = null;
                                  generalError = null;
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Close')),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white),
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            final short = shortCtrl.text.trim();
                            final effectiveBase =
                                isMultipleOfOther ? safeBaseId : null;
                            final mult = isMultipleOfOther
                                ? (double.tryParse(multCtrl.text.trim()) ?? 0.0)
                                : 1.0;

                            final nextNameErr =
                                name.isEmpty ? 'Unit name is required' : null;
                            final nextShortErr =
                                short.isEmpty ? 'Short name is required' : null;
                            final nextMultErr = (isMultipleOfOther && mult <= 0)
                                ? 'Enter a multiplier > 0'
                                : null;
                            final nextBaseErr =
                                (isMultipleOfOther && effectiveBase == null)
                                    ? 'Select a base unit'
                                    : null;
                            final nextGeneralErr = (isMultipleOfOther &&
                                    baseCandidates.isEmpty)
                                ? 'No base unit is available. Create a base unit first.'
                                : null;

                            if (nextNameErr != null ||
                                nextShortErr != null ||
                                nextMultErr != null ||
                                nextBaseErr != null ||
                                nextGeneralErr != null) {
                              setDlgState(() {
                                nameError = nextNameErr;
                                shortError = nextShortErr;
                                multError = nextMultErr;
                                baseUnitError = nextBaseErr;
                                generalError = nextGeneralErr;
                              });
                              return;
                            }

                            try {
                              final baseCategory = effectiveBase != null
                                  ? baseCandidates
                                      .firstWhere((b) => b.id == effectiveBase)
                                      .category
                                  : 'count';
                              final newUnit = Unit(
                                actualName: name,
                                shortName: short.isNotEmpty ? short : name,
                                allowDecimal: allowDecimal,
                                baseUnitId: effectiveBase,
                                baseUnitMultiplier: mult,
                                category: baseCategory,
                              );
                              final db = await DatabaseService.initialize();
                              await db.addUnit(newUnit);
                              if (ctx.mounted) Navigator.pop(ctx);
                              await _loadMetadata();
                              final newLabel = short.isNotEmpty && short != name
                                  ? '$name ($short)'
                                  : name;
                              setState(() {
                                _selectedUnit = newLabel;
                                if (!_units.contains(_selectedUnit)) {
                                  _units.add(_selectedUnit);
                                }
                              });
                            } catch (e) {
                              if (ctx.mounted) {
                                setDlgState(() {
                                  generalError = 'Failed to save unit: $e';
                                });
                              }
                            }
                          },
                          child: const Text('Save'),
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
    );
  }

  void _autoGenerateSku() {
    final rand = 1000 + Random().nextInt(9000);
    final prefix = _selectedCategory?.code.isNotEmpty == true
        ? _selectedCategory!.code
        : 'PRD';
    final sku = '$prefix-$rand';
    _skuCtrl.text = sku;
    if (_barcodeCtrl.text.isEmpty) {
      _barcodeCtrl.text = sku;
    }
  }

  void _recalcSellingPrice() {
    final purchase = double.tryParse(_purchasePriceCtrl.text.trim()) ?? 0.0;
    final margin = double.tryParse(_profitMarginCtrl.text.trim()) ?? 0.0;
    final sell = purchase * (1 + (margin / 100));
    _sellingPriceCtrl.text = sell.toStringAsFixed(2);
  }

  void _recalcMargin() {
    final purchase = double.tryParse(_purchasePriceCtrl.text.trim()) ?? 0.0;
    final sell = double.tryParse(_sellingPriceCtrl.text.trim()) ?? 0.0;
    if (purchase > 0) {
      final margin = ((sell - purchase) / purchase) * 100;
      _profitMarginCtrl.text = margin.toStringAsFixed(1);
    }
  }

  void _useAiDescription() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Please enter a product name first to generate description with AI.')),
      );
      return;
    }
    setState(() {
      _descCtrl.text =
          'Premium quality $name designed for durability and high performance. Features advanced craftsmanship, ergonomic handling, and backed by a comprehensive 1-year manufacturer warranty.';
    });
    AppToast.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF6366F1),
        content: Row(
          children: [
            Icon(Icons.auto_awesome, color: Colors.white, size: 18),
            SizedBox(width: 8),
            Text('AI Description generated successfully!'),
          ],
        ),
      ),
    );
  }

  Future<void> _pickProductImage() async {
    if (_isPickingImage) return;
    setState(() => _isPickingImage = true);
    try {
      final picked = await NativeFileHelper.pickProductImage(
        existingImagePath: _pickedImagePath,
      );
      if (picked != null && mounted) {
        setState(() {
          _pickedImagePath = picked;
          _imageCtrl.text = p_path.basename(picked);
        });
        AppToast.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Text('Product image selected: ${p_path.basename(picked)}'),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error picking product image: $e');
    } finally {
      if (mounted) {
        setState(() => _isPickingImage = false);
      }
    }
  }

  void _removeProductImage() {
    setState(() {
      _pickedImagePath = null;
      _imageCtrl.clear();
    });
  }

  Future<void> _pickExpiryDate([TextEditingController? targetCtrl]) async {
    final ctrl = targetCtrl ?? _expiryCtrl;
    DateTime initial = DateTime.now()
        .add(const Duration(days: 365 * 2)); // default 2 years ahead

    // Parse existing text if valid
    final text = ctrl.text.trim();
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
            'AddProductScreen', 'Failed parsing expiry date "$text"', e, st);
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
        ctrl.text = formatted;
      });
    }
  }

  void _useAiImage() {
    final colors = [
      '#004EEB',
      '#10B981',
      '#F59E0B',
      '#EF4444',
      '#8B5CF6',
      '#06B6D4'
    ];
    final pickedColor = colors[Random().nextInt(colors.length)];
    setState(() {
      _pickedImagePath = null;
      _selectedColor = pickedColor;
      _imageCtrl.text = 'Generated Badge ($pickedColor)';
    });
    AppToast.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF6366F1),
        content: Row(
          children: [
            Icon(Icons.auto_awesome, color: Colors.white, size: 18),
            SizedBox(width: 8),
            Text('Smart visual badge assigned!'),
          ],
        ),
      ),
    );
  }

  Future<void> _quickAddCategory() async {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    String? nameError;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          void trySubmit() {
            final err = InputValidators.personOrTitleName(
              nameCtrl.text,
              label: 'Category Name',
            );
            if (err != null) {
              setDlgState(() => nameError = err);
              return;
            }
            Navigator.pop(ctx, true);
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Add Category',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(ctx, false),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    onChanged: (_) {
                      if (nameError != null) {
                        setDlgState(() => nameError = null);
                      }
                    },
                    onSubmitted: (_) => trySubmit(),
                    decoration: InputDecoration(
                      labelText: 'Category Name *',
                      hintText: 'e.g. Solar Panels, Beverages, Electronics',
                      border: const OutlineInputBorder(),
                      errorText: nameError,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: codeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    onSubmitted: (_) => trySubmit(),
                    decoration: const InputDecoration(
                      labelText: 'Short Code (Optional, e.g. ELEC)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white),
                onPressed: trySubmit,
                child: const Text('Save Category'),
              ),
            ],
          );
        },
      ),
    );

    if (result == true) {
      final name = nameCtrl.text.trim();
      if (name.isEmpty) return;
      final rawCode = codeCtrl.text.trim().toUpperCase();
      final resolvedCode = rawCode.isNotEmpty
          ? rawCode
          : name
              .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
              .toUpperCase()
              .padRight(3, 'X')
              .substring(0, 3);
      final db = await DatabaseService.initialize();
      final id = await db.insertCategory(Category(
        name: name,
        code: resolvedCode,
      ));
      await _loadMetadata();
      if (!mounted) return;
      setState(() {
        _selectedCategory = _categories.firstWhere((c) => c.id == id,
            orElse: () => _categories.last);
      });
    }
  }

  Future<void> _quickAddBrand() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String? nameError;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          void trySubmit() {
            final err = InputValidators.personOrTitleName(
              nameCtrl.text,
              label: 'Brand Name',
            );
            if (err != null) {
              setDlgState(() => nameError = err);
              return;
            }
            Navigator.pop(ctx, true);
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Add Brand',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(ctx, false),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    onChanged: (_) {
                      if (nameError != null) {
                        setDlgState(() => nameError = null);
                      }
                    },
                    onSubmitted: (_) => trySubmit(),
                    decoration: InputDecoration(
                      labelText: 'Brand Name *',
                      hintText: 'e.g. Canadian Solar, Inverex, Samsung',
                      border: const OutlineInputBorder(),
                      errorText: nameError,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Short Description (Optional)',
                      hintText: 'Notes, warranty, specs or origin',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: trySubmit,
                child: const Text('Save Brand'),
              ),
            ],
          );
        },
      ),
    );

    if (result == true) {
      final name = nameCtrl.text.trim();
      final desc = descCtrl.text.trim();
      if (name.isEmpty) return;

      // Duplicate check (Ultimate POS parity)
      final existing = _brands
          .where((b) => b.name.trim().toLowerCase() == name.toLowerCase())
          .firstOrNull;

      if (existing != null) {
        setState(() {
          _selectedBrand = existing;
          if (_nameCtrl.text.trim().isEmpty) {
            _nameCtrl.text = existing.name;
          }
        });
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text("Brand '$name' already exists. Selected!"),
              backgroundColor: const Color(0xFF4F46E5),
            ),
          );
        }
        return;
      }

      final db = await DatabaseService.initialize();
      final id = await db.insertBrand(
        Brand(name: name, description: desc.isEmpty ? null : desc),
      );
      await _loadMetadata();
      if (!mounted) return;
      setState(() {
        _selectedBrand =
            _brands.firstWhere((b) => b.id == id, orElse: () => _brands.last);
        if (_nameCtrl.text.trim().isEmpty && _selectedBrand != null) {
          _nameCtrl.text = _selectedBrand!.name;
        }
      });
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text("Brand '$name' added & selected!"),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
  }

  void _showAddVariationModal() {
    final nameCtrl = TextEditingController();
    final purchaseCtrl =
        TextEditingController(text: _purchasePriceCtrl.text.trim());
    final sellingCtrl =
        TextEditingController(text: _sellingPriceCtrl.text.trim());
    final stockCtrl = TextEditingController(text: '10');
    String? nameError;
    String? purchaseError;
    String? sellingError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: const Row(
            children: [
              Icon(Icons.style, color: Color(0xFF0038B8)),
              SizedBox(width: 8),
              Text('Add Product Variation',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  onChanged: (_) {
                    if (nameError != null) {
                      setDlgState(() => nameError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Variation Value (e.g. Small, Medium, XL, Red)*',
                    isDense: true,
                    errorText: nameError,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: purchaseCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: InputValidators.decimalFormatters,
                        onChanged: (_) {
                          if (purchaseError != null || sellingError != null) {
                            setDlgState(() {
                              purchaseError = null;
                              sellingError = null;
                            });
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Purchase Price*',
                          isDense: true,
                          errorText: purchaseError,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: sellingCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: InputValidators.decimalFormatters,
                        onChanged: (_) {
                          if (sellingError != null) {
                            setDlgState(() => sellingError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Selling Price*',
                          isDense: true,
                          errorText: sellingError,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: stockCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: InputValidators.decimalFormatters,
                  decoration: const InputDecoration(
                      labelText: 'Opening Stock', isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0038B8),
                  foregroundColor: Colors.white),
              onPressed: () {
                final valName = nameCtrl.text.trim();
                final pErr = InputValidators.nonNegativeDecimal(
                  purchaseCtrl.text,
                  label: 'Purchase Price',
                );
                final sErr = InputValidators.positiveDecimal(
                  sellingCtrl.text,
                  label: 'Selling Price',
                );
                final pPrice = InputValidators.parseAmount(purchaseCtrl.text);
                final sPrice = InputValidators.parseAmount(sellingCtrl.text);
                final lossErr = (sErr == null && pPrice > 0 && sPrice < pPrice)
                    ? 'Cannot be lower than cost'
                    : null;

                if (valName.isEmpty ||
                    pErr != null ||
                    sErr != null ||
                    lossErr != null) {
                  setDlgState(() {
                    nameError =
                        valName.isEmpty ? 'Variation value is required' : null;
                    purchaseError = pErr;
                    sellingError = sErr ?? lossErr;
                  });
                  return;
                }

                final baseSku =
                    _skuCtrl.text.trim().isEmpty ? 'PRD' : _skuCtrl.text.trim();
                final subSku =
                    '$baseSku-${valName.toUpperCase().replaceAll(' ', '-')}';
                final st = InputValidators.parseAmount(stockCtrl.text);

                setState(() {
                  _variations.add(
                    ProductVariation(
                      name: valName,
                      subSku: subSku,
                      purchasePrice: pPrice,
                      sellingPrice: sPrice,
                      stockQuantity: st < 0 ? 0.0 : st,
                    ),
                  );
                });
                Navigator.pop(ctx);
              },
              child: const Text('Add Variation'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showApplyTemplateDialog() async {
    if (_variationTemplates.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No variation templates configured yet. Go to Products -> Variations to create reusable templates (e.g. Size, Color).',
          ),
        ),
      );
      return;
    }
    VariationTemplate selected = _variationTemplates.first;
    final pCtrl = TextEditingController(text: _purchasePriceCtrl.text);
    final sCtrl = TextEditingController(text: _sellingPriceCtrl.text);
    final stCtrl = TextEditingController(text: '10');

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: const Text(
            'Generate Variations from Template',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SearchableDropdownField<VariationTemplate>(
                  label: 'Select Variation Template',
                  selectedItem: selected,
                  items: _variationTemplates,
                  labelBuilder: (t) => '${t.name} (${t.values.join(", ")})',
                  placeholder: 'Select Variation Template...',
                  searchHint: 'Search variation template...',
                  prefixIcon: Icons.tune_rounded,
                  height: 40,
                  onChanged: (val) {
                    if (val != null) setDlgState(() => selected = val);
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: selected.values
                      .map((v) => Chip(
                            label:
                                Text(v, style: const TextStyle(fontSize: 12)),
                            visualDensity: VisualDensity.compact,
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: pCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: _inputDecor('Cost Price'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: sCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: _inputDecor('Selling Price'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: stCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: _inputDecor('Stock Each'),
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
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: Text('Generate ${selected.values.length} Variations'),
              onPressed: () {
                final pPrice = double.tryParse(pCtrl.text.trim()) ?? 0.0;
                final sPrice = double.tryParse(sCtrl.text.trim()) ?? 0.0;
                final stockVal = double.tryParse(stCtrl.text.trim()) ?? 0.0;
                final baseSku = _skuCtrl.text.trim().isNotEmpty
                    ? _skuCtrl.text.trim()
                    : 'VAR';
                final existingNames =
                    _variations.map((v) => v.name.toLowerCase().trim()).toSet();
                setState(() {
                  for (final rawVal in selected.values) {
                    final label = '${selected.name}: $rawVal';
                    if (existingNames.contains(label.toLowerCase())) continue;
                    final suffix = rawVal
                        .trim()
                        .toUpperCase()
                        .replaceAll(RegExp(r'[^A-Z0-9]+'), '-');
                    _variations.add(
                      ProductVariation(
                        productId: widget.productToEdit?.id ?? 0,
                        name: label,
                        subSku: '$baseSku-$suffix',
                        purchasePrice: pPrice,
                        sellingPrice: sPrice,
                        stockQuantity: stockVal,
                      ),
                    );
                    existingNames.add(label.toLowerCase());
                  }
                });
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _saveProduct() async {
    // 1. If Product Name is empty, but user selected Brand or Category, auto-fill
    if (_nameCtrl.text.trim().isEmpty) {
      if (_selectedBrand != null &&
          _selectedBrand!.name.isNotEmpty &&
          _selectedBrand!.name != 'Standard') {
        final catPart = (_selectedCategory != null &&
                _selectedCategory!.name.isNotEmpty &&
                _selectedCategory!.name != 'General')
            ? ' ${_selectedCategory!.name}'
            : '';
        _nameCtrl.text = '${_selectedBrand!.name}$catPart'.trim();
      }
    }

    // 2. Auto-generate SKU if left empty
    if (_skuCtrl.text.trim().isEmpty) {
      _autoGenerateSku();
    }
    // 3. Sync barcode if empty
    if (_barcodeCtrl.text.trim().isEmpty) {
      _barcodeCtrl.text = _skuCtrl.text.trim();
    }
    // 4. Default purchase price to 0 if left empty
    if (_purchasePriceCtrl.text.trim().isEmpty) {
      _purchasePriceCtrl.text = '0.00';
    }
    // 5. Default opening stock to 0 if left empty
    if (_openingStockCtrl.text.trim().isEmpty) {
      _openingStockCtrl.text = '0';
    }
    // 6. Default selling price if empty
    if (_sellingPriceCtrl.text.trim().isEmpty) {
      _recalcSellingPrice();
      if (_sellingPriceCtrl.text.trim().isEmpty ||
          _sellingPriceCtrl.text.trim() == '0.00') {
        _sellingPriceCtrl.text = _purchasePriceCtrl.text.trim();
      }
    }

    if (!_formKey.currentState!.validate() || _nameCtrl.text.trim().isEmpty) {
      // Smoothly scroll to the top so the user instantly sees the missing fields
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
      _nameFocusNode.requestFocus();

      final missing = <String>[];
      if (_nameCtrl.text.trim().isEmpty) {
        missing
            .add(PosLocalization.tr('Product Name', settings: widget.settings));
      }
      final sellingVal = double.tryParse(_sellingPriceCtrl.text.trim()) ?? 0.0;
      if (sellingVal <= 0 && _productType == 'single') {
        missing.add(
            PosLocalization.tr('Selling Price', settings: widget.settings));
      }

      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded,
                    color: Colors.amber, size: 28),
                SizedBox(width: 10),
                Text('Required Fields Missing',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ],
            ),
            content: Text(
              missing.isNotEmpty
                  ? PosLocalization.trParams(
                      'Please fill in the following required fields:\n\n• {fields}',
                      {'fields': missing.join('\n• ')},
                      settings: widget.settings,
                    )
                  : PosLocalization.tr(
                      'Please correct all highlighted required fields.',
                      settings: widget.settings,
                    ),
              style: const TextStyle(fontSize: 14, height: 1.5),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  _nameFocusNode.requestFocus();
                },
                child:
                    Text(PosLocalization.tr('Done', settings: widget.settings)),
              ),
            ],
          ),
        );
      }
      return false;
    }

    final name = _nameCtrl.text.trim();
    final purchase = double.tryParse(_purchasePriceCtrl.text.trim()) ?? 0.0;
    final selling = double.tryParse(_sellingPriceCtrl.text.trim()) ?? 0.0;

    if (_productType == 'single') {
      if (selling <= 0) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
                backgroundColor: Colors.red,
                content: Text(PosLocalization.tr(
                    'Selling Price must be greater than 0',
                    settings: widget.settings))),
          );
        }
        return false;
      }
      if (purchase < 0) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            const SnackBar(
                backgroundColor: Colors.red,
                content: Text('Purchase Price cannot be negative.')),
          );
        }
        return false;
      }
      if (purchase > 0 && selling < purchase) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red,
              content: Text(PosLocalization.trParams(
                'Loss Guard: Selling price ({sell}) cannot be lower than purchase cost ({cost})!',
                {
                  'sell': '${widget.settings.currencySymbol}$selling',
                  'cost': '${widget.settings.currencySymbol}$purchase'
                },
                settings: widget.settings,
              )),
            ),
          );
        }
        return false;
      }
    }

    String expRaw =
        _isExpirable ? _expiryCtrl.text.trim().replaceAll('/', '-') : '';
    if (expRaw.isNotEmpty) {
      final parts = expRaw.split('-');
      if (parts.length == 2) {
        int? m = int.tryParse(parts[0]);
        int? y = int.tryParse(parts[1]);
        if (m != null && y != null && m >= 1 && m <= 12) {
          if (y < 100) y += 2000;
          final lastDay = DateTime(y, m + 1, 0).day;
          expRaw =
              '$y-${m.toString().padLeft(2, '0')}-${lastDay.toString().padLeft(2, '0')}';
          _expiryCtrl.text = expRaw;
        }
      }
      final expRegex =
          RegExp(r'^(0[1-9]|1[0-2])-\d{4}$|^\d{4}-(0[1-9]|1[0-2])(-\d{2})?$');
      if (!expRegex.hasMatch(expRaw)) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            const SnackBar(
                backgroundColor: Colors.orange,
                content: Text(
                    'Expiry Date format should be MM-YYYY (e.g. 12-2028). Click calendar to select.')),
          );
        }
        return false;
      }
    }

    if (_productType == 'variable' && _variations.isEmpty) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.orange,
            content: Text(
                'Please add at least one variation (e.g. Small, Medium) for variable product.'),
          ),
        );
      }
      return false;
    }

    if (_productType == 'variable') {
      final lossVariation = _variations.cast<ProductVariation?>().firstWhere(
            (v) => v!.purchasePrice > 0 && v.sellingPrice < v.purchasePrice,
            orElse: () => null,
          );
      if (lossVariation != null) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red,
              content: Text(
                'Loss Guard: Variation "${lossVariation.name}" selling price (${widget.settings.currencySymbol}${lossVariation.sellingPrice}) cannot be lower than purchase cost (${widget.settings.currencySymbol}${lossVariation.purchasePrice})!',
              ),
            ),
          );
        }
        return false;
      }
    }

    setState(() => _isSaving = true);
    try {
      final db = await DatabaseService.initialize();
      final stock = _manageStock
          ? (double.tryParse(_openingStockCtrl.text.trim()) ?? 0.0)
          : 0.0;
      final alert = double.tryParse(_alertQtyCtrl.text.trim()) ?? 5.0;

      final totalVarStock =
          _variations.fold(0.0, (sum, v) => sum + v.stockQuantity);
      final batchVal =
          _batchCtrl.text.trim().isNotEmpty ? _batchCtrl.text.trim() : null;
      final expVal = (_isExpirable && _expiryCtrl.text.trim().isNotEmpty)
          ? _expiryCtrl.text.trim()
          : null;
      final parsedBonusMin =
          double.tryParse(_bonusMinQtyCtrl.text.trim()) ?? 1.0;
      final bonusMinVal = parsedBonusMin <= 0 ? 1.0 : parsedBonusMin;
      final bonusVal = double.tryParse(_bonusQtyCtrl.text.trim()) ?? 0.0;
      final packVal = double.tryParse(_packSizeCtrl.text.trim()) ?? 1.0;

      final product = Product(
        name: name,
        sku: _skuCtrl.text.trim().isEmpty
            ? 'SKU-${Random().nextInt(99999)}'
            : _skuCtrl.text.trim(),
        barcode: _barcodeCtrl.text.trim().isEmpty
            ? _skuCtrl.text.trim()
            : _barcodeCtrl.text.trim(),
        type: _productType,
        barcodeType: _barcodeType,
        categoryId: _selectedCategory?.id,
        categoryName: _selectedCategory?.name ?? 'General',
        brandId: _selectedBrand?.id,
        brandName: _selectedBrand?.name ?? 'Standard',
        unit: _selectedUnit,
        purchasePrice: _productType == 'variable' && _variations.isNotEmpty
            ? _variations.first.purchasePrice
            : purchase,
        sellingPrice: _productType == 'variable' && _variations.isNotEmpty
            ? _variations.first.sellingPrice
            : selling,
        stockQuantity: _productType == 'variable' ? totalVarStock : stock,
        alertQuantity: alert,
        imageColor: _selectedColor,
        imagePath: _pickedImagePath,
        warranty: _selectedWarranty?.name,
        batchNumber: batchVal,
        expiryDate: expVal,
        bonusMinQty: bonusMinVal,
        bonusQty: bonusVal,
        packSize: _secondaryUnits.isNotEmpty
            ? _secondaryUnits.first.resolveBaseMultiplier(_secondaryUnits)
            : packVal,
        secondaryUnit:
            _secondaryUnits.isNotEmpty ? _secondaryUnits.first.unitName : null,
        secondaryUnitsJson: ProductSecondaryUnit.encodeList(_secondaryUnits),
        rackLocation: _rackLocationCtrl.text.trim().isNotEmpty
            ? _rackLocationCtrl.text.trim()
            : null,
        taxRateId: _selectedTaxRateId,
        taxGroupId: _selectedTaxGroupId,
        taxInclusive: _taxInclusive,
        isFeatured: _isFeatured,
        manageStock: _manageStock,
        isExpirable: _isExpirable,
        description:
            _descCtrl.text.trim().isNotEmpty ? _descCtrl.text.trim() : null,
        subCategory: _selectedSubCategory,
      );

      if (!widget.isDuplicate &&
          widget.productToEdit != null &&
          widget.productToEdit!.id != null) {
        final liveProduct = await db.getProductById(widget.productToEdit!.id!);
        final origStock = widget.productToEdit!.stockQuantity;
        final userChangedStock = (stock - origStock).abs() > 0.0001;
        final resolvedEditStock = userChangedStock
            ? stock
            : (liveProduct?.stockQuantity ?? origStock);
        final toUpdate = Product(
          id: widget.productToEdit!.id,
          name: name,
          sku: _skuCtrl.text.trim(),
          barcode: _barcodeCtrl.text.trim(),
          type: _productType,
          barcodeType: _barcodeType,
          categoryId: _selectedCategory?.id,
          categoryName: _selectedCategory?.name ?? 'General',
          brandId: _selectedBrand?.id,
          brandName: _selectedBrand?.name ?? 'Standard',
          unit: _selectedUnit,
          purchasePrice: _productType == 'variable' && _variations.isNotEmpty
              ? _variations.first.purchasePrice
              : purchase,
          sellingPrice: _productType == 'variable' && _variations.isNotEmpty
              ? _variations.first.sellingPrice
              : selling,
          stockQuantity: _productType == 'variable'
              ? totalVarStock
              : (_manageStock ? resolvedEditStock : 0.0),
          alertQuantity: alert,
          imageColor: _selectedColor,
          imagePath: _pickedImagePath,
          warranty: _selectedWarranty?.name,
          batchNumber: batchVal,
          expiryDate: expVal,
          bonusMinQty: bonusMinVal,
          bonusQty: bonusVal,
          packSize: _secondaryUnits.isNotEmpty
              ? _secondaryUnits.first.resolveBaseMultiplier(_secondaryUnits)
              : packVal,
          secondaryUnit: _secondaryUnits.isNotEmpty
              ? _secondaryUnits.first.unitName
              : null,
          secondaryUnitsJson: ProductSecondaryUnit.encodeList(_secondaryUnits),
          rackLocation: _rackLocationCtrl.text.trim().isNotEmpty
              ? _rackLocationCtrl.text.trim()
              : null,
          taxRateId: _selectedTaxRateId,
          taxGroupId: _selectedTaxGroupId,
          taxInclusive: _taxInclusive,
          isFeatured: _isFeatured,
          isExpirable: _isExpirable,
          manageStock: _manageStock,
          description:
              _descCtrl.text.trim().isNotEmpty ? _descCtrl.text.trim() : null,
          subCategory: _selectedSubCategory,
        );
        if (_productType == 'variable' && _variations.isNotEmpty) {
          await db.updateProductWithVariations(toUpdate, _variations);
        } else {
          await db.updateProduct(toUpdate);
        }
      } else if (_productType == 'variable' && _variations.isNotEmpty) {
        await db.addProductWithVariations(product, _variations);
      } else {
        await db.insertProduct(product);
      }

      if (mounted) {
        final savedName = name;
        final savedStock = _productType == 'variable' ? totalVarStock : stock;
        AppToast.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    PosLocalization.trParams(
                      'Success: Product "{name}" saved with {stock} units in stock!',
                      {
                        'name': savedName,
                        'stock': '${savedStock.toInt()}',
                      },
                      settings: widget.settings,
                    ),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      return true;
    } catch (e, stack) {
      debugPrint('Error saving product: $e\n$stack');
      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: const Row(
              children: [
                Icon(Icons.error_outline_rounded, color: Colors.red, size: 28),
                SizedBox(width: 10),
                Text('Save Failed',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ],
            ),
            content: Text(
              PosLocalization.trParams(
                'Could not save product:\n\n{error}',
                {'error': '$e'},
                settings: widget.settings,
              ),
              style: const TextStyle(fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildFieldLabel(String label,
      {bool isRequired = false, bool hasInfo = false, String info = ''}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final localizedLabel = PosLocalization.tr(label, settings: widget.settings);
    final localizedInfo = info.isNotEmpty
        ? PosLocalization.tr(info, settings: widget.settings)
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              localizedLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF1E293B)),
            ),
          ),
          if (isRequired)
            const Text(
              '*',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFEF4444)),
            ),
          if (hasInfo) ...[
            const SizedBox(width: 4),
            Tooltip(
              message:
                  localizedInfo.isNotEmpty ? localizedInfo : localizedLabel,
              child: const Icon(Icons.info, size: 14, color: Color(0xFF06B6D4)),
            ),
          ],
        ],
      ),
    );
  }

  InputDecoration _inputDecor(String hint) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
          fontSize: 13,
          color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
      filled: true,
      fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: borderCol),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: borderCol),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
          width: 1.4,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
          width: 1.8,
        ),
      ),
      errorStyle: TextStyle(
        color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
      isDense: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final currency = widget.settings.currencySymbol;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            () async {
          if (_isSaving) return;
          final success = await _saveProduct();
          if (success) widget.onProductCreated();
        },
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Page Title (matching Screenshot 4: "Add new product")
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        PosLocalization.tr(
                          widget.isDuplicate
                              ? 'Duplicate product'
                              : (widget.productToEdit != null
                                  ? 'Edit product'
                                  : 'Add new product'),
                          settings: widget.settings,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: widget.onCancel,
                          icon: const Icon(Icons.close, size: 16),
                          label: Text(PosLocalization.tr('Cancel',
                              settings: widget.settings)),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: _isSaving
                              ? null
                              : () async {
                                  final success = await _saveProduct();
                                  if (success) {
                                    widget.onProductCreated();
                                  }
                                },
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.check, size: 16),
                          label: Text(PosLocalization.tr(
                            _isSaving
                                ? 'Saving...'
                                : ((!widget.isDuplicate &&
                                        widget.productToEdit != null)
                                    ? 'Update Product'
                                    : 'Save Product'),
                            settings: widget.settings,
                          )),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Main Form Container Card (Theme-aware Card with Border)
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.02),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ROW 1: Product Name | SKU | Barcode Type
                      LayoutBuilder(builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 800;
                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Product Name
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFieldLabel(
                                        PosLocalization.tr('Product Name',
                                            settings: widget.settings),
                                        isRequired: true),
                                    TextFormField(
                                      controller: _nameCtrl,
                                      focusNode: _nameFocusNode,
                                      inputFormatters:
                                          InputValidators.titleCaseFormatters,
                                      decoration: _inputDecor(
                                          'e.g. Pepsi 500ml, Panadol 500mg, Cotton T-Shirt'),
                                      validator: (val) =>
                                          InputValidators.personOrTitleName(
                                        val,
                                        label: 'Product Name',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),

                              // SKU
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFieldLabel('SKU',
                                        hasInfo: true,
                                        info: 'Stock Keeping Unit unique code'),
                                    TextFormField(
                                      controller: _skuCtrl,
                                      decoration: _inputDecor('SKU').copyWith(
                                        suffixIcon: IconButton(
                                          icon: const Icon(Icons.auto_awesome,
                                              size: 16,
                                              color: Color(0xFF4F46E5)),
                                          tooltip: PosLocalization.tr(
                                              'Auto-generate SKU',
                                              settings: widget.settings),
                                          onPressed: _autoGenerateSku,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),

                              // Barcode Type
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFieldLabel('Barcode Type',
                                        isRequired: true),
                                    BarcodeTypeDropdown(
                                      value: _barcodeType,
                                      decoration: _inputDecor(''),
                                      onChanged: (val) =>
                                          setState(() => _barcodeType = val),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        } else {
                          // Stacked layout on smaller screens
                          return Column(
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildFieldLabel(
                                      PosLocalization.tr('Product Name',
                                          settings: widget.settings),
                                      isRequired: true),
                                  TextFormField(
                                    controller: _nameCtrl,
                                    focusNode: _nameFocusNode,
                                    inputFormatters:
                                        InputValidators.titleCaseFormatters,
                                    decoration: _inputDecor(
                                        'e.g. Pepsi 500ml, Panadol 500mg'),
                                    validator: (val) =>
                                        InputValidators.personOrTitleName(
                                      val,
                                      label: 'Product Name',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildFieldLabel('SKU',
                                      hasInfo: true,
                                      info: 'Stock Keeping Unit'),
                                  TextFormField(
                                    controller: _skuCtrl,
                                    decoration: _inputDecor('SKU').copyWith(
                                      suffixIcon: IconButton(
                                        icon: const Icon(Icons.auto_awesome,
                                            size: 16, color: Color(0xFF4F46E5)),
                                        tooltip: PosLocalization.tr(
                                            'Auto-generate SKU',
                                            settings: widget.settings),
                                        onPressed: _autoGenerateSku,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildFieldLabel('Barcode Type',
                                      isRequired: true),
                                  BarcodeTypeDropdown(
                                    value: _barcodeType,
                                    decoration: _inputDecor(''),
                                    onChanged: (val) =>
                                        setState(() => _barcodeType = val),
                                  ),
                                ],
                              ),
                            ],
                          );
                        }
                      }),
                      const SizedBox(height: 20),

                      // ROW 2: Unit | Brand | Category (Searchable Selects)
                      LayoutBuilder(builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 800;
                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Unit with [+] button
                              Expanded(
                                flex: 4,
                                child: SearchableDropdownField<String>(
                                  label: PosLocalization.tr('Base Unit',
                                      settings: widget.settings),
                                  isRequired: true,
                                  selectedItem: _selectedUnit.isNotEmpty
                                      ? _selectedUnit
                                      : null,
                                  items: _units,
                                  labelBuilder: (u) => u,
                                  placeholder: PosLocalization.tr(
                                      'Select Base Unit',
                                      settings: widget.settings),
                                  searchHint: PosLocalization.tr(
                                      'Search unit (e.g. Pc, Kg, L)...',
                                      settings: widget.settings),
                                  prefixIcon: Icons.straighten_rounded,
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _selectedUnit = val);
                                    }
                                  },
                                  onAdd: _showQuickAddUnitDialog,
                                ),
                              ),
                              const SizedBox(width: 20),

                              // Brand with [+] button
                              Expanded(
                                flex: 4,
                                child: SearchableDropdownField<Brand>(
                                  label: PosLocalization.tr('Brand',
                                      settings: widget.settings),
                                  selectedItem: _selectedBrand,
                                  items: _brands,
                                  labelBuilder: (b) => b.name,
                                  subtitleBuilder: (b) => b.description,
                                  placeholder: PosLocalization.tr(
                                      'Select Brand',
                                      settings: widget.settings),
                                  searchHint: PosLocalization.tr(
                                      'Search brand...',
                                      settings: widget.settings),
                                  prefixIcon: Icons.branding_watermark_outlined,
                                  allowClear: true,
                                  clearLabel: PosLocalization.tr(
                                      'None / Clear Brand',
                                      settings: widget.settings),
                                  onChanged: (val) =>
                                      setState(() => _selectedBrand = val),
                                  onAdd: _quickAddBrand,
                                ),
                              ),
                              const SizedBox(width: 20),

                              // Category with [+] button
                              Expanded(
                                flex: 4,
                                child: SearchableDropdownField<Category>(
                                  label: PosLocalization.tr('Category',
                                      settings: widget.settings),
                                  isRequired: true,
                                  selectedItem: _selectedCategory,
                                  items: _categories
                                      .where((c) => c.parentId == null)
                                      .toList(),
                                  labelBuilder: (c) => c.name,
                                  subtitleBuilder: (c) =>
                                      c.code.isNotEmpty ? c.code : null,
                                  placeholder: PosLocalization.tr(
                                      'Select Category',
                                      settings: widget.settings),
                                  searchHint: PosLocalization.tr(
                                      'Search category...',
                                      settings: widget.settings),
                                  prefixIcon: Icons.category_outlined,
                                  allowClear: true,
                                  clearLabel: PosLocalization.tr(
                                      'None / Clear Category',
                                      settings: widget.settings),
                                  onChanged: (val) {
                                    setState(() => _selectedCategory = val);
                                    _autoGenerateSku();
                                  },
                                  onAdd: _quickAddCategory,
                                ),
                              ),
                            ],
                          );
                        } else {
                          return Column(
                            children: [
                              SearchableDropdownField<String>(
                                label: PosLocalization.tr('Base Unit',
                                    settings: widget.settings),
                                isRequired: true,
                                selectedItem: _selectedUnit.isNotEmpty
                                    ? _selectedUnit
                                    : null,
                                items: _units,
                                labelBuilder: (u) => u,
                                placeholder: PosLocalization.tr(
                                    'Select Base Unit',
                                    settings: widget.settings),
                                searchHint: PosLocalization.tr(
                                    'Search base unit...',
                                    settings: widget.settings),
                                prefixIcon: Icons.straighten_rounded,
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedUnit = val);
                                  }
                                },
                                onAdd: _showQuickAddUnitDialog,
                              ),
                              const SizedBox(height: 16),
                              SearchableDropdownField<Brand>(
                                label: PosLocalization.tr('Brand',
                                    settings: widget.settings),
                                selectedItem: _selectedBrand,
                                items: _brands,
                                labelBuilder: (b) => b.name,
                                subtitleBuilder: (b) => b.description,
                                placeholder: PosLocalization.tr('Select Brand',
                                    settings: widget.settings),
                                searchHint: 'Search brand...',
                                prefixIcon: Icons.branding_watermark_outlined,
                                allowClear: true,
                                clearLabel: PosLocalization.tr(
                                    'None / Clear Brand',
                                    settings: widget.settings),
                                onChanged: (val) =>
                                    setState(() => _selectedBrand = val),
                                onAdd: _quickAddBrand,
                              ),
                              const SizedBox(height: 16),
                              SearchableDropdownField<Category>(
                                label: PosLocalization.tr('Category',
                                    settings: widget.settings),
                                isRequired: true,
                                selectedItem: _selectedCategory,
                                items: _categories
                                    .where((c) => c.parentId == null)
                                    .toList(),
                                labelBuilder: (c) => c.name,
                                subtitleBuilder: (c) =>
                                    c.code.isNotEmpty ? c.code : null,
                                placeholder: PosLocalization.tr(
                                    'Select Category',
                                    settings: widget.settings),
                                searchHint: PosLocalization.tr(
                                    'Search category...',
                                    settings: widget.settings),
                                prefixIcon: Icons.category_outlined,
                                allowClear: true,
                                clearLabel: PosLocalization.tr(
                                    'None / Clear Category',
                                    settings: widget.settings),
                                onChanged: (val) {
                                  setState(() => _selectedCategory = val);
                                  _autoGenerateSku();
                                },
                                onAdd: _quickAddCategory,
                              ),
                            ],
                          );
                        }
                      }),
                      const SizedBox(height: 16),

                      ProductSecondaryUnitsSection(
                        baseUnitLabel: _selectedUnit,
                        dbUnits: _dbUnits,
                        secondaryUnits: _secondaryUnits,
                        onCustomUnitCreated: _loadMetadata,
                        onChanged: (next) {
                          setState(() {
                            _secondaryUnits = next;
                            if (next.isNotEmpty) {
                              _packSizeCtrl.text =
                                  ProductSecondaryUnit.formatQty(
                                next.first.resolveBaseMultiplier(next),
                              );
                            } else {
                              _packSizeCtrl.text = '1';
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 20),

                      // ROW 3: Sub Category | Business Locations | Warranty
                      LayoutBuilder(builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 800;
                        final dbSubs = _categories
                            .where((c) =>
                                c.parentId != null &&
                                (_selectedCategory == null ||
                                    c.parentId == _selectedCategory!.id))
                            .map((c) => c.name);
                        final subOptions = <String>{
                          ...dbSubs,
                          if (_selectedSubCategory != null &&
                              _selectedSubCategory!.trim().isNotEmpty)
                            _selectedSubCategory!.trim(),
                        }.toList();
                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Sub category with Searchable Dropdown
                              Expanded(
                                flex: 4,
                                child: SearchableDropdownField<String>(
                                  label: PosLocalization.tr('Sub category',
                                      settings: widget.settings),
                                  selectedItem: _selectedSubCategory,
                                  items: subOptions,
                                  labelBuilder: (s) => s,
                                  placeholder: PosLocalization.tr(
                                      'Select Sub category',
                                      settings: widget.settings),
                                  searchHint: PosLocalization.tr(
                                      'Search sub category...',
                                      settings: widget.settings),
                                  prefixIcon: Icons.alt_route_rounded,
                                  allowClear: true,
                                  clearLabel: PosLocalization.tr(
                                      'None / Clear Sub category',
                                      settings: widget.settings),
                                  onChanged: (val) => setState(
                                      () => _selectedSubCategory = val),
                                ),
                              ),
                              const SizedBox(width: 20),

                              // Business Locations
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFieldLabel('Business Locations',
                                        hasInfo: true,
                                        info:
                                            'Location where product is available'),
                                    Container(
                                      height: 44,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? const Color(0xFF0F172A)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color:
                                                Theme.of(context).brightness ==
                                                        Brightness.dark
                                                    ? const Color(0xFF334155)
                                                    : const Color(0xFFCBD5E1)),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0284C7),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.close,
                                                    size: 14,
                                                    color: Colors.white),
                                                const SizedBox(width: 4),
                                                Text(
                                                  _selectedLocation,
                                                  style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Colors.white),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),

                              // Warranty
                              Expanded(
                                flex: 4,
                                child: SearchableDropdownField<Warranty>(
                                  label: PosLocalization.tr('Warranty',
                                      settings: widget.settings),
                                  selectedItem: _selectedWarranty,
                                  items: _warranties,
                                  labelBuilder: (w) =>
                                      w.name.trim().toLowerCase() ==
                                              'no warranty'
                                          ? PosLocalization.tr('No Warranty',
                                              settings: widget.settings)
                                          : w.name,
                                  placeholder: PosLocalization.tr('No Warranty',
                                      settings: widget.settings),
                                  searchHint: PosLocalization.tr(
                                      'Search warranty...',
                                      settings: widget.settings),
                                  prefixIcon: Icons.verified_user_outlined,
                                  allowClear: true,
                                  clearLabel: PosLocalization.tr('No Warranty',
                                      settings: widget.settings),
                                  onChanged: (val) =>
                                      setState(() => _selectedWarranty = val),
                                ),
                              ),
                            ],
                          );
                        } else {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SearchableDropdownField<String>(
                                label: PosLocalization.tr('Sub category',
                                    settings: widget.settings),
                                selectedItem: _selectedSubCategory,
                                items: subOptions,
                                labelBuilder: (s) => s,
                                placeholder: PosLocalization.tr(
                                    'Select Sub category',
                                    settings: widget.settings),
                                searchHint: PosLocalization.tr(
                                    'Search sub category...',
                                    settings: widget.settings),
                                prefixIcon: Icons.alt_route_rounded,
                                allowClear: true,
                                clearLabel: PosLocalization.tr(
                                    'None / Clear Sub category',
                                    settings: widget.settings),
                                onChanged: (val) =>
                                    setState(() => _selectedSubCategory = val),
                              ),
                              const SizedBox(height: 16),
                              SearchableDropdownField<Warranty>(
                                label: PosLocalization.tr('Warranty',
                                    settings: widget.settings),
                                selectedItem: _selectedWarranty,
                                items: _warranties,
                                labelBuilder: (w) =>
                                    w.name.trim().toLowerCase() == 'no warranty'
                                        ? PosLocalization.tr('No Warranty',
                                            settings: widget.settings)
                                        : w.name,
                                placeholder: PosLocalization.tr('No Warranty',
                                    settings: widget.settings),
                                searchHint: PosLocalization.tr(
                                    'Search warranty...',
                                    settings: widget.settings),
                                prefixIcon: Icons.verified_user_outlined,
                                allowClear: true,
                                clearLabel: PosLocalization.tr('No Warranty',
                                    settings: widget.settings),
                                onChanged: (val) =>
                                    setState(() => _selectedWarranty = val),
                              ),
                            ],
                          );
                        }
                      }),
                      const SizedBox(height: 20),

                      // ROW 4: Manage Stock, Featured, Expirable Checkboxes | Alert Quantity
                      Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: _manageStock,
                                activeColor: const Color(0xFF0284C7),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4)),
                                onChanged: (val) =>
                                    setState(() => _manageStock = val ?? true),
                              ),
                              InkWell(
                                onTap: () => setState(
                                    () => _manageStock = !_manageStock),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          PosLocalization.tr('Manage Stock?',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF1E293B)),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(Icons.info,
                                            size: 14, color: Color(0xFF06B6D4)),
                                      ],
                                    ),
                                    Text(
                                      PosLocalization.tr(
                                          'Enable stock management at product level',
                                          settings: widget.settings),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontStyle: FontStyle.italic,
                                          color: Color(0xFF64748B)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: _isFeatured,
                                activeColor: const Color(0xFF4F46E5),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4)),
                                onChanged: (val) =>
                                    setState(() => _isFeatured = val ?? false),
                              ),
                              InkWell(
                                onTap: () =>
                                    setState(() => _isFeatured = !_isFeatured),
                                child: Text(
                                  PosLocalization.tr('Featured Product (POS)',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1E293B)),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: _isExpirable,
                                activeColor: const Color(0xFFDC2626),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4)),
                                onChanged: (val) {
                                  setState(() {
                                    _isExpirable = val ?? false;
                                    if (!_isExpirable) _expiryCtrl.clear();
                                  });
                                },
                              ),
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _isExpirable = !_isExpirable;
                                    if (!_isExpirable) _expiryCtrl.clear();
                                  });
                                },
                                child: Text(
                                  PosLocalization.tr(
                                      'Expirable Product (Track Expiry Date)',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: _isExpirable
                                          ? const Color(0xFFB91C1C)
                                          : const Color(0xFF1E293B)),
                                ),
                              ),
                            ],
                          ),
                          if (_manageStock)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildFieldLabel('Alert quantity',
                                    hasInfo: true,
                                    info:
                                        'Notify when stock falls below this number'),
                                SizedBox(
                                  width: 160,
                                  child: TextFormField(
                                    controller: _alertQtyCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    inputFormatters:
                                        InputValidators.decimalFormatters,
                                    decoration: _inputDecor('Alert quantity'),
                                    validator: (val) =>
                                        InputValidators.nonNegativeDecimal(val,
                                            label: 'Alert quantity'),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Industry & Pharmacy Specific Card: Batch No, Expiry Date, Bonus Qty, Pack Size (Conditional)
                      if (_isExpirable ||
                          widget.settings.isBatchExpiryEnabled ||
                          widget.settings.isPharmacy) ...[
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: widget.settings.isPharmacy
                                ? const Color(0xFFF0FDF4)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: widget.settings.isPharmacy
                                  ? const Color(0xFFBBF7D0)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.medication_outlined,
                                    size: 18,
                                    color: widget.settings.isPharmacy
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFF0038B8),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    widget.settings.isPharmacy
                                        ? 'Pharmaceutical Specifications (Batch, Expiry & Bonus Scheme)'
                                        : 'Extended Product Specifications (Batch, Expiry & Pack Size)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: widget.settings.isPharmacy
                                          ? const Color(0xFF166534)
                                          : const Color(0xFF1E293B),
                                    ),
                                  ),
                                  if (widget.settings.isPharmacy) ...[
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDCFCE7),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                            color: const Color(0xFF86EFAC)),
                                      ),
                                      child: const Text(
                                        'Drug Act 1976 Compliant',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF15803D)),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 14),
                              LayoutBuilder(builder: (context, constraints) {
                                final isWide = constraints.maxWidth > 800;
                                if (isWide) {
                                  return Row(
                                    children: [
                                      // Batch Number
                                      Expanded(
                                        flex: 3,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildFieldLabel('Batch Number',
                                                hasInfo: true,
                                                info:
                                                    'Manufacturer lot/batch number'),
                                            TextFormField(
                                              controller: _batchCtrl,
                                              decoration: _inputDecor(
                                                  'e.g. 02260 or DW001'),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 16),

                                      // Expiry Date (only when Expirable is selected)
                                      if (_isExpirable) ...[
                                        Expanded(
                                          flex: 3,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              _buildFieldLabel('Expiry Date',
                                                  hasInfo: true,
                                                  info:
                                                      'MM-YYYY format e.g. 12-2028 (Click calendar to pick)'),
                                              TextFormField(
                                                controller: _expiryCtrl,
                                                decoration: _inputDecor(
                                                        'MM-YYYY (e.g. 12-2028)')
                                                    .copyWith(
                                                  suffixIcon: IconButton(
                                                    icon: const Icon(
                                                        Icons.calendar_month,
                                                        size: 20,
                                                        color:
                                                            Color(0xFF4F46E5)),
                                                    tooltip: PosLocalization.tr(
                                                        'Select Expiry Date',
                                                        settings:
                                                            widget.settings),
                                                    onPressed: () =>
                                                        _pickExpiryDate(
                                                            _expiryCtrl),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 16),
                                      ],

                                      // Pack Size
                                      Expanded(
                                        flex: 3,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildFieldLabel(
                                                'Pack Size / Multiplier',
                                                hasInfo: true,
                                                info: 'Units per retail pack'),
                                            TextFormField(
                                              controller: _packSizeCtrl,
                                              keyboardType: const TextInputType
                                                  .numberWithOptions(
                                                  decimal: true),
                                              inputFormatters: InputValidators
                                                  .decimalFormatters,
                                              decoration: _inputDecor('1'),
                                              validator: (val) =>
                                                  InputValidators
                                                      .nonNegativeDecimal(val,
                                                          label: 'Pack Size'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                } else {
                                  return Column(
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                _buildFieldLabel(
                                                    'Batch Number'),
                                                TextFormField(
                                                    controller: _batchCtrl,
                                                    decoration:
                                                        _inputDecor('Batch #')),
                                              ],
                                            ),
                                          ),
                                          if (_isExpirable) ...[
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  _buildFieldLabel(
                                                      'Expiry (MM-YYYY)'),
                                                  TextFormField(
                                                    controller: _expiryCtrl,
                                                    decoration:
                                                        _inputDecor('12-2028')
                                                            .copyWith(
                                                      suffixIcon: IconButton(
                                                        icon: const Icon(
                                                            Icons
                                                                .calendar_month,
                                                            size: 18,
                                                            color: Color(
                                                                0xFF004EEB)),
                                                        tooltip: PosLocalization.tr(
                                                            'Select Expiry Date',
                                                            settings: widget
                                                                .settings),
                                                        onPressed: () =>
                                                            _pickExpiryDate(
                                                                _expiryCtrl),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                _buildFieldLabel('Pack Size'),
                                                TextFormField(
                                                    controller: _packSizeCtrl,
                                                    keyboardType:
                                                        const TextInputType
                                                            .numberWithOptions(
                                                            decimal: true),
                                                    inputFormatters:
                                                        InputValidators
                                                            .decimalFormatters,
                                                    decoration:
                                                        _inputDecor('1'),
                                                    validator: (val) =>
                                                        InputValidators
                                                            .nonNegativeDecimal(
                                                                val,
                                                                label:
                                                                    'Pack Size')),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                _buildFieldLabel(
                                                    PosLocalization.tr(
                                                        'Rack / Shelf Location',
                                                        settings:
                                                            widget.settings)),
                                                TextFormField(
                                                  controller: _rackLocationCtrl,
                                                  decoration: _inputDecor(
                                                      'e.g. Rack A, Shelf 3, Bin 12'),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  );
                                }
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],

                      if (widget.settings.enableBonusSystem) ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFBBF7D0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.card_giftcard_rounded,
                                      size: 18, color: Color(0xFF16A34A)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      PosLocalization.tr(
                                          'Product Bonus System (Free Qty Offer)',
                                          settings: widget.settings),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Color(0xFF166534),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _buildFieldLabel(
                                          'Every Paid Qty (Min)',
                                          hasInfo: true,
                                          info:
                                              'Customer must buy at least this paid quantity per bonus step (e.g. Buy 10)',
                                        ),
                                        TextFormField(
                                          controller: _bonusMinQtyCtrl,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          inputFormatters:
                                              InputValidators.decimalFormatters,
                                          decoration: _inputDecor('1'),
                                          validator: (val) {
                                            final parsed = double.tryParse(
                                                (val ?? '').trim());
                                            if (parsed == null || parsed <= 0) {
                                              return 'Enter Every Paid Qty > 0';
                                            }
                                            return null;
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _buildFieldLabel(
                                          'Free Bonus Qty',
                                          hasInfo: true,
                                          info:
                                              'Free units added automatically for each step (set 0 for no bonus)',
                                        ),
                                        TextFormField(
                                          controller: _bonusQtyCtrl,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          inputFormatters:
                                              InputValidators.decimalFormatters,
                                          decoration: _inputDecor('0'),
                                          validator: (val) => InputValidators
                                              .nonNegativeDecimal(val,
                                                  label: 'Bonus Qty'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],

                      // ROW 5: Product Description (with AI + WYSIWYG) & Product Image
                      LayoutBuilder(builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 800;
                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Product Description
                              Expanded(
                                flex: 7,
                                child: _buildDescriptionSection(),
                              ),
                              const SizedBox(width: 24),

                              // Product Image
                              Expanded(
                                flex: 5,
                                child: _buildImageSection(),
                              ),
                            ],
                          );
                        } else {
                          return Column(
                            children: [
                              _buildDescriptionSection(),
                              const SizedBox(height: 20),
                              _buildImageSection(),
                            ],
                          );
                        }
                      }),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // Pricing & Stock Card
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.02),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            PosLocalization.tr('Product Type & Pricing Engine',
                                settings: widget.settings),
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                          ),
                          // Segmented Button Toggle for Single vs Variable Product
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant),
                            ),
                            child: Row(
                              children: [
                                InkWell(
                                  onTap: () =>
                                      setState(() => _productType = 'single'),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: _productType == 'single'
                                          ? const Color(0xFF0038B8)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      PosLocalization.tr('Single Product',
                                          settings: widget.settings),
                                      style: TextStyle(
                                        color: _productType == 'single'
                                            ? Colors.white
                                            : const Color(0xFF64748B),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: () =>
                                      setState(() => _productType = 'variable'),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: _productType == 'variable'
                                          ? const Color(0xFF0038B8)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      PosLocalization.tr('Variable Product',
                                          settings: widget.settings),
                                      style: TextStyle(
                                        color: _productType == 'variable'
                                            ? Colors.white
                                            : const Color(0xFF64748B),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_taxRates.isNotEmpty || _taxGroups.isNotEmpty) ...[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildFieldLabel(
                                'Default Applicable Tax (Rate / Compound Group)'),
                            Builder(
                              builder: (_) {
                                final groupKey = _selectedTaxGroupId != null &&
                                        _taxGroups.any(
                                            (g) => g.id == _selectedTaxGroupId)
                                    ? 'group:$_selectedTaxGroupId'
                                    : null;
                                final rateKey = _selectedTaxRateId != null &&
                                        _taxRates.any(
                                            (r) => r.id == _selectedTaxRateId)
                                    ? 'rate:$_selectedTaxRateId'
                                    : null;
                                final currentVal =
                                    groupKey ?? rateKey ?? 'none';
                                final taxOptions = <String>[
                                  'none',
                                  ..._taxRates.map((r) => 'rate:${r.id}'),
                                  ..._taxGroups.map((g) => 'group:${g.id}'),
                                ];
                                String taxLabel(String opt) {
                                  if (opt == 'none') {
                                    return 'None (Exempt / Use Order Tax)';
                                  }
                                  if (opt.startsWith('rate:')) {
                                    final id = int.tryParse(opt.substring(5));
                                    final match =
                                        _taxRates.cast<TaxRate?>().firstWhere(
                                              (r) => r!.id == id,
                                              orElse: () => null,
                                            );
                                    if (match != null) {
                                      return '${match.name} (${match.amount.toStringAsFixed(2)}%)';
                                    }
                                  }
                                  if (opt.startsWith('group:')) {
                                    final id = int.tryParse(opt.substring(6));
                                    final match =
                                        _taxGroups.cast<TaxGroup?>().firstWhere(
                                              (g) => g!.id == id,
                                              orElse: () => null,
                                            );
                                    if (match != null) {
                                      return '[${match.isCompound ? "Compound" : "Additive"} Group] ${match.name} (${match.computeEffectiveRate(_taxRates).toStringAsFixed(2)}%)';
                                    }
                                  }
                                  return opt;
                                }

                                return SmartMenuDropdown<String>(
                                  value: currentVal,
                                  items: taxOptions,
                                  labelBuilder: taxLabel,
                                  decoration:
                                      _inputDecor('Tax Exempt / Order Default'),
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == 'none') {
                                        _selectedTaxRateId = null;
                                        _selectedTaxGroupId = null;
                                      } else if (val.startsWith('rate:')) {
                                        _selectedTaxRateId =
                                            int.tryParse(val.substring(5));
                                        _selectedTaxGroupId = null;
                                      } else if (val.startsWith('group:')) {
                                        _selectedTaxGroupId =
                                            int.tryParse(val.substring(6));
                                        _selectedTaxRateId = null;
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      Material(
                        type: MaterialType.transparency,
                        child: CheckboxListTile(
                          value: _taxInclusive,
                          onChanged: (v) =>
                              setState(() => _taxInclusive = v ?? false),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          dense: true,
                          title: Text(
                            PosLocalization.tr(
                                'Selling Price Includes Tax (Tax-Inclusive)',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            PosLocalization.tr(
                                'When enabled, applicable tax is extracted from the selling price instead of added on top.',
                                settings: widget.settings),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_productType == 'single') ...[
                        Builder(builder: (context) {
                          final canViewCost = RoutePermissions.canViewCostPrice(
                              AuthService.currentUser);
                          return Row(
                            children: [
                              if (canViewCost) ...[
                                // Purchase Price
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _buildFieldLabel(
                                          '${PosLocalization.tr("Purchase Cost per Unit", settings: widget.settings)} ($currency)'),
                                      TextFormField(
                                        controller: _purchasePriceCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        inputFormatters:
                                            InputValidators.decimalFormatters,
                                        decoration: _inputDecor('0.00'),
                                        onChanged: (_) => _recalcSellingPrice(),
                                        validator: (val) =>
                                            InputValidators.nonNegativeDecimal(
                                                val,
                                                label: 'Purchase Cost'),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 16),

                                // Profit Margin (%)
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _buildFieldLabel('Profit Margin (%)'),
                                      TextFormField(
                                        controller: _profitMarginCtrl,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        inputFormatters:
                                            InputValidators.decimalFormatters,
                                        decoration: _inputDecor('25.0'),
                                        onChanged: (_) => _recalcSellingPrice(),
                                        validator: (val) =>
                                            InputValidators.nonNegativeDecimal(
                                                val,
                                                label: 'Profit Margin'),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 16),
                              ],
                              const SizedBox(width: 16),

                              // Selling Price
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFieldLabel(
                                        '${PosLocalization.tr("Selling Price", settings: widget.settings)} ($currency)',
                                        isRequired: true),
                                    TextFormField(
                                      controller: _sellingPriceCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      inputFormatters:
                                          InputValidators.decimalFormatters,
                                      decoration: _inputDecor('0.00'),
                                      onChanged: (_) => _recalcMargin(),
                                      validator: (val) =>
                                          InputValidators.positiveDecimal(val,
                                              label: 'Selling Price'),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),

                              // Opening Stock (Read-only when editing an existing product)
                              if (_manageStock)
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _buildFieldLabel(PosLocalization.tr(
                                          (widget.productToEdit != null &&
                                                  !widget.isDuplicate)
                                              ? 'Current Stock (Managed via Purchase / + Stock)'
                                              : 'Opening Stock (Units)',
                                          settings: widget.settings)),
                                      TextFormField(
                                        controller: _openingStockCtrl,
                                        readOnly:
                                            widget.productToEdit != null &&
                                                !widget.isDuplicate,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        inputFormatters:
                                            InputValidators.decimalFormatters,
                                        decoration: _inputDecor('0'),
                                        validator: (val) =>
                                            InputValidators.nonNegativeDecimal(
                                                val,
                                                label: 'Opening Stock'),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        }),
                      ] else ...[
                        // Variable Product Variations Matrix
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              PosLocalization.trParams(
                                  'Variations Matrix ({count} variations configured)',
                                  {'count': '${_variations.length}'},
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: Color(0xFF1E293B)),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF0038B8),
                                    side: const BorderSide(
                                        color: Color(0xFF0038B8)),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(6)),
                                  ),
                                  icon:
                                      const Icon(Icons.auto_awesome, size: 16),
                                  label: Text(PosLocalization.tr(
                                      'Generate from Template',
                                      settings: widget.settings)),
                                  onPressed: _showApplyTemplateDialog,
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0038B8),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(6)),
                                  ),
                                  icon: const Icon(Icons.add, size: 16),
                                  label: Text(PosLocalization.tr(
                                      'Add Variation Option',
                                      settings: widget.settings)),
                                  onPressed: _showAddVariationModal,
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_variations.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant),
                            ),
                            child: Column(
                              children: [
                                const Icon(Icons.style_outlined,
                                    size: 36, color: Color(0xFF94A3B8)),
                                const SizedBox(height: 8),
                                Text(
                                  PosLocalization.tr('No variations added yet.',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF475569)),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  PosLocalization.tr(
                                      'Click "+ Add Variation Option" to define variants like Small, Medium, Large or Color choices.',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context).brightness ==
                                              Brightness.dark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          )
                        else
                          Table(
                            border: TableBorder.all(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                                borderRadius: BorderRadius.circular(6)),
                            columnWidths: const {
                              0: FlexColumnWidth(2),
                              1: FlexColumnWidth(2.5),
                              2: FlexColumnWidth(1.5),
                              3: FlexColumnWidth(1.5),
                              4: FlexColumnWidth(1.2),
                              5: FixedColumnWidth(60),
                            },
                            children: [
                              TableRow(
                                decoration: BoxDecoration(
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xFF0F172A)
                                        : const Color(0xFFF1F5F9)),
                                children: [
                                  Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                          PosLocalization.tr('Variation',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13))),
                                  Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                          PosLocalization.tr('Sub-SKU',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13))),
                                  Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                          RoutePermissions.canViewCostPrice(
                                                  AuthService.currentUser)
                                              ? PosLocalization.tr(
                                                  'Purchase Price',
                                                  settings: widget.settings)
                                              : PosLocalization.tr('Cost',
                                                  settings: widget.settings),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13))),
                                  Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                          PosLocalization.tr('Selling Price',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13))),
                                  Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                          PosLocalization.tr('Opening Stock',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13))),
                                  Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Text(
                                          PosLocalization.tr('Action',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13))),
                                ],
                              ),
                              ..._variations.asMap().entries.map((entry) {
                                final idx = entry.key;
                                final v = entry.value;
                                final showVarCost =
                                    RoutePermissions.canViewCostPrice(
                                        AuthService.currentUser);
                                return TableRow(
                                  children: [
                                    Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(v.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600))),
                                    Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(v.subSku,
                                            style: const TextStyle(
                                                fontFamily: 'monospace'))),
                                    Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(showVarCost
                                            ? CurrencyFormatter.exact(
                                                (v.purchasePrice).toDouble(),
                                                currency: currency)
                                            : '—')),
                                    Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(
                                            CurrencyFormatter.exact(
                                                (v.sellingPrice).toDouble(),
                                                currency: currency),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF16A34A)))),
                                    Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(
                                            '${v.stockQuantity.toInt()} Pcs')),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: Colors.red, size: 20),
                                      onPressed: () => setState(
                                          () => _variations.removeAt(idx)),
                                    ),
                                  ],
                                );
                              }),
                            ],
                          ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // Bottom Actions Bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 16),
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        foregroundColor: const Color(0xFF475569),
                      ),
                      onPressed: widget.onCancel,
                      child: Text(
                          PosLocalization.tr('Cancel',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 16),
                        side: const BorderSide(color: Color(0xFF4F46E5)),
                        foregroundColor: const Color(0xFF4F46E5),
                      ),
                      onPressed: _isSaving
                          ? null
                          : () async {
                              final messenger = AppToast.of(context);
                              final success = await _saveProduct();
                              if (!mounted) return;
                              if (success) {
                                messenger.showSnackBar(
                                  const SnackBar(
                                    backgroundColor: Color(0xFF10B981),
                                    content: Text(
                                        'Product added successfully! Enter next product.'),
                                  ),
                                );
                                _nameCtrl.clear();
                                _autoGenerateSku();
                                if (_scrollController.hasClients) {
                                  _scrollController.animateTo(0.0,
                                      duration:
                                          const Duration(milliseconds: 300),
                                      curve: Curves.easeOut);
                                }
                              }
                            },
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                          PosLocalization.tr('Save & Add Another',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 32, vertical: 16),
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 2,
                      ),
                      onPressed: _isSaving
                          ? null
                          : () async {
                              final success = await _saveProduct();
                              if (success) {
                                widget.onProductCreated();
                              }
                            },
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check, size: 18),
                      label: Text(
                        PosLocalization.tr(
                          _isSaving
                              ? 'Saving Product...'
                              : ((!widget.isDuplicate &&
                                      widget.productToEdit != null)
                                  ? 'Update Product'
                                  : 'Save Product'),
                          settings: widget.settings,
                        ),
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDescriptionSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildFieldLabel('Product Description:'),
            InkWell(
              onTap: _useAiDescription,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.auto_awesome,
                        color: Colors.white, size: 13),
                    const SizedBox(width: 4),
                    Text(
                        PosLocalization.tr('Use AI', settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Rich Editor Simulation (matching Screenshot 4 WYSIWYG)
        Builder(builder: (context) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final borderCol =
              isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
          final barBg1 =
              isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
          final barBg2 =
              isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
          final iconCol =
              isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
          return Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              children: [
                // WYSIWYG Menus (My Favorites | File | Edit | View | Insert | Format | Tools | Table | Help)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: barBg1,
                    border: Border(bottom: BorderSide(color: borderCol)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final m in [
                          'My Favorites',
                          'File',
                          'Edit',
                          'View',
                          'Insert',
                          'Format',
                          'Tools',
                          'Table',
                          'Help'
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Text(
                              PosLocalization.tr(m, settings: widget.settings),
                              style: TextStyle(fontSize: 11, color: iconCol),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // WYSIWYG Icons Bar (Undo, Redo, Paragraph, B, I, Alignments, etc.)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: barBg2,
                    border: Border(bottom: BorderSide(color: borderCol)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Icon(Icons.undo, size: 16, color: iconCol),
                        const SizedBox(width: 8),
                        Icon(Icons.redo, size: 16, color: iconCol),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color:
                                isDark ? const Color(0xFF0F172A) : Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: borderCol),
                          ),
                          child: Row(
                            children: [
                              Text(
                                  PosLocalization.tr('Paragraph',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF334155))),
                              Icon(Icons.arrow_drop_down,
                                  size: 14, color: iconCol),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Icon(Icons.format_bold,
                            size: 16,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A)),
                        const SizedBox(width: 8),
                        Icon(Icons.format_italic, size: 16, color: iconCol),
                        const SizedBox(width: 12),
                        Icon(Icons.format_align_left, size: 16, color: iconCol),
                        const SizedBox(width: 8),
                        Icon(Icons.format_align_center,
                            size: 16, color: iconCol),
                        const SizedBox(width: 8),
                        Icon(Icons.format_align_right,
                            size: 16, color: iconCol),
                        const SizedBox(width: 8),
                        Icon(Icons.format_align_justify,
                            size: 16, color: iconCol),
                        const SizedBox(width: 12),
                        Icon(Icons.more_horiz, size: 16, color: iconCol),
                      ],
                    ),
                  ),
                ),

                // Actual text field area
                TextFormField(
                  controller: _descCtrl,
                  maxLines: 4,
                  inputFormatters: InputValidators.urduPhoneticFormatters,
                  decoration: InputDecoration(
                    hintText: PosLocalization.tr(
                      'Enter product description, key highlights, specifications...',
                      settings: widget.settings,
                    ),
                    hintStyle:
                        const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    contentPadding: const EdgeInsets.all(12),
                    border: InputBorder.none,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildImageSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildFieldLabel('Product image:'),
            InkWell(
              onTap: _useAiImage,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)]),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.auto_awesome,
                        color: Colors.white, size: 13),
                    const SizedBox(width: 4),
                    Text(
                        PosLocalization.tr('Use AI', settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // File upload row (matching Screenshot 4)
        Row(
          children: [
            Expanded(
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF0F172A)
                      : Colors.white,
                  borderRadius: const BorderRadiusDirectional.horizontal(
                      start: Radius.circular(6)),
                  border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1)),
                ),
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  _imageCtrl.text.isEmpty
                      ? PosLocalization.tr('No file selected',
                          settings: widget.settings)
                      : _imageCtrl.text,
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            InkWell(
              onTap: _isPickingImage ? null : _pickProductImage,
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: _isPickingImage
                      ? const Color(0xFF64748B)
                      : const Color(0xFF4F46E5),
                  borderRadius: const BorderRadiusDirectional.horizontal(
                      end: Radius.circular(6)),
                ),
                child: Row(
                  children: [
                    if (_isPickingImage) ...[
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Text(
                          PosLocalization.tr('Selecting...',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                    ] else ...[
                      const Icon(Icons.folder_open,
                          size: 16, color: Colors.white),
                      const SizedBox(width: 6),
                      Text(
                          PosLocalization.tr('Browse..',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          PosLocalization.tr(
              'Max File size: 5MB • Formats: PNG, JPG, JPEG, WEBP\nAspect ratio: 1:1 recommended',
              settings: widget.settings),
          style: const TextStyle(
              fontSize: 11, color: Color(0xFF94A3B8), height: 1.3),
        ),

        const SizedBox(height: 12),
        // Live swatch or image preview
        Row(
          children: [
            ProductThumbnail(
              imagePath: _pickedImagePath,
              imageColor: _selectedColor,
              size: 64,
              borderRadius: 8,
            ),
            if (_pickedImagePath != null &&
                File(_pickedImagePath!).existsSync()) ...[
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _removeProductImage,
                icon: const Icon(Icons.delete_outline,
                    size: 16, color: Colors.red),
                label: Text(
                    PosLocalization.tr('Remove Image',
                        settings: widget.settings),
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Colors.redAccent),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
