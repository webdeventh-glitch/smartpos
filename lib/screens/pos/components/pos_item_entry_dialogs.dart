import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../services/weight_scale_service.dart';
import '../../../utils/currency_formatter.dart';
import '../../../utils/input_validators.dart';
import '../../../widgets/smart_menu_dropdown.dart';

/// Ad-hoc custom item entry dialog and multi-unit quantity/weight calculator
/// dialog for PosTerminalScreen.
class PosItemEntryDialogs {
  static Future<void> showCustomProduct(
    BuildContext context, {
    required WidgetRef ref,
    required BusinessSettings settings,
    required Future<DatabaseService> dbFuture,
    required bool isWholesaleMode,
    required double wholesaleDiscountPercent,
  }) async {
    final dbUnits = await (await dbFuture).getUnits();
    if (!context.mounted) return;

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
    final currency = settings.currencySymbol;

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
                        PosLocalization.tr('Add Custom Item',
                            settings: settings),
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: textPrimary),
                      ),
                      Text(
                        PosLocalization.tr(
                            'Sell uncataloged walk-in item, loose weight, cut or service directly',
                            settings: settings),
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
                    Text(PosLocalization.tr('Item Description / Name *'),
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
                        hintText: PosLocalization.tr(
                            'e.g. Loose Sugar, Cut Iron 10m, Labor Charge, Custom Part'),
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
                              Text(
                                  PosLocalization.trParams(
                                      'Unit Price ({currency}) *',
                                      {'currency': currency}),
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: priceCtrl,
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                onChanged: (val) {
                                  final parsed = double.tryParse(val.trim());
                                  String? nextErr;
                                  if (val.trim().isNotEmpty &&
                                      (parsed == null || parsed <= 0)) {
                                    nextErr = 'Enter a valid price > 0';
                                  }
                                  setDlgState(() {
                                    priceError = nextErr;
                                    generalError = null;
                                  });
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
                                      ? PosLocalization.tr(
                                          'Quantity (Decimals OK) *',
                                          settings: settings)
                                      : PosLocalization.tr(
                                          'Quantity (Whole #) *',
                                          settings: settings),
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: qtyCtrl,
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                onChanged: (val) {
                                  final decOk =
                                      isCustomUnitDecimalAllowed(selectedUnit);
                                  final parsed = double.tryParse(val.trim());
                                  String? nextErr;
                                  if (val.trim().isNotEmpty && parsed == null) {
                                    nextErr = PosLocalization.tr(
                                        'Enter a valid number',
                                        settings: settings);
                                  } else if (parsed != null && parsed <= 0) {
                                    nextErr = PosLocalization.tr('Must be > 0',
                                        settings: settings);
                                  } else if (!decOk &&
                                      (val.contains('.') ||
                                          (parsed != null &&
                                              parsed !=
                                                  parsed.roundToDouble()))) {
                                    nextErr = PosLocalization.trParams(
                                        'Decimals not allowed for {unit}',
                                        {'unit': selectedUnit},
                                        settings: settings);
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
                        Text(
                            '${PosLocalization.tr('Quick Qty', settings: settings)}: ',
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

                    Text(
                        PosLocalization.tr('Measurement Unit',
                            settings: settings),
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
                              qtyError = PosLocalization.trParams(
                                  'Decimals not allowed for {unit}',
                                  {'unit': u},
                                  settings: settings);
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
                child: Text(PosLocalization.tr('Cancel'),
                    style: TextStyle(color: textSecondary)),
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
                          packDiscount:
                              isWholesaleMode ? wholesaleDiscountPercent : 0.0,
                        ),
                      );
                },
                icon: const Icon(Icons.add_shopping_cart, size: 18),
                label: Text(PosLocalization.tr('Add to Cart')),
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

  static Future<void> showQuantityDialog(
    BuildContext context, {
    required WidgetRef ref,
    required CartItem item,
    required int index,
    required BusinessSettings settings,
    required Future<List<Unit>> Function(Product p) getCachedConversionUnits,
    required String? Function(
      CartItem item,
      int index,
      double proposedQty,
      double proposedMult,
    ) checkCartBaseQtyError,
  }) async {
    final conversionUnits = await getCachedConversionUnits(item.product);
    if (!context.mounted) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;

    final s = settings;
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

    // 1. Weight / Weighed items (تولنے والا وزن - کلو، گرام، من، دھڑی)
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

    // 2. Liquid / Volume items (مائع پیمائش - لیٹر، ملی لیٹر)
    final isLiquid = rawUnit.contains('liter') ||
        rawUnit.contains('litre') ||
        rawUnit.contains('ltr') ||
        rawUnit.contains('ml') ||
        rawUnit.contains('gallon') ||
        rawUnit.contains('gal');

    // 3. Length / Fabric / Measurement (پیمائش - میٹر، گز، فٹ، انچ)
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
                                      settings: settings),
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
                                  CurrencyFormatter.exact(
                                      (activeUnitPrice).toDouble(),
                                      currency: settings.currencySymbol),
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
                            tooltip: PosLocalization.tr('Decrease'),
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
                            tooltip: PosLocalization.tr('Increase'),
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
                            CurrencyFormatter.exact((totalVal).toDouble(),
                                currency: settings.currencySymbol),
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
                            final stockErr = checkCartBaseQtyError(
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
    );
  }

  /// Fast 1-step catalog product creation directly from POS terminal.
  /// Saves permanently to SQLite `products` and invokes [onProductCreated].
  static Future<void> showQuickCreateCatalogProduct(
    BuildContext context, {
    required BusinessSettings settings,
    required Future<DatabaseService> dbFuture,
    int selectedLocationId = 1,
    required Future<void> Function(Product createdProduct, double billQty)
        onProductCreated,
    String initialQuery = '',
  }) async {
    final db = await dbFuture;
    final dbUnits = await db.getUnits();
    if (!context.mounted) return;

    final unitOptions = <String>[
      for (final u in UnitCatalogPresets.baseUnits) u.displayLabel,
    ];
    for (final u in dbUnits) {
      if (u.isSecondary) continue;
      final label = u.displayLabel;
      if (!unitOptions.contains(label)) {
        unitOptions.add(label);
      }
    }
    if (unitOptions.isEmpty) {
      unitOptions.addAll(['Piece (Pc)', 'Kilogram (Kg)']);
    }

    final trimmed = initialQuery.trim();
    final looksLikeBarcode = trimmed.isNotEmpty &&
        !trimmed.contains(' ') &&
        RegExp(r'^\d{4,}$').hasMatch(trimmed);

    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final nameCtrl = TextEditingController(
      text: looksLikeBarcode ? '' : trimmed,
    );
    final skuCtrl = TextEditingController(
      text: looksLikeBarcode ? trimmed : 'SKU-$stamp',
    );
    final barcodeCtrl = TextEditingController(
      text: looksLikeBarcode ? trimmed : '$stamp',
    );
    final purchasePriceCtrl = TextEditingController(text: '0');
    final sellingPriceCtrl = TextEditingController();
    final stockCtrl = TextEditingController(text: '50');
    final billQtyCtrl = TextEditingController(text: '1');
    String selectedUnit =
        unitOptions.contains('Piece (Pc)') ? 'Piece (Pc)' : unitOptions.first;

    bool isUnitDecimalAllowed(String unitLabel) {
      final norm = unitLabel.toLowerCase().trim();
      for (final u in dbUnits) {
        if (norm == u.displayLabel.toLowerCase().trim() ||
            norm == u.actualName.toLowerCase().trim() ||
            norm == u.shortName.toLowerCase().trim()) {
          return u.allowDecimal;
        }
      }
      for (final p in UnitCatalogPresets.baseUnits) {
        if (norm == p.displayLabel.toLowerCase().trim() ||
            norm == p.actualName.toLowerCase().trim() ||
            norm == p.shortName.toLowerCase().trim()) {
          return p.allowDecimal;
        }
      }
      return false;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final inputBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final currency = settings.currencySymbol;

    String? nameErr;
    String? priceErr;
    String? costErr;
    String? stockErr;
    String? billQtyErr;
    String? generalErr;
    bool saving = false;

    String? validateName(String val) {
      if (val.trim().isEmpty) return 'Product name is required';
      return null;
    }

    String? validateSellingPrice(String val) {
      final t = val.trim();
      if (t.isEmpty) return 'Selling price is required';
      final parsed = double.tryParse(t);
      if (parsed == null || !parsed.isFinite || parsed <= 0) {
        return 'Enter valid price > 0';
      }
      return null;
    }

    String? validatePurchaseCost(String val) {
      final t = val.trim();
      if (t.isEmpty) return null;
      final parsed = double.tryParse(t);
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        return 'Cost cannot be negative';
      }
      return null;
    }

    String? validateInitialStock(String val, String unit) {
      final t = val.trim();
      if (t.isEmpty) return 'Enter 0 or initial stock';
      final parsed = double.tryParse(t);
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        return 'Stock cannot be negative';
      }
      if (!isUnitDecimalAllowed(unit) && parsed != parsed.roundToDouble()) {
        return 'Whole number required for $unit';
      }
      return null;
    }

    String? validateBillQty(String val, String stockVal, String unit) {
      final t = val.trim();
      if (t.isEmpty) return 'Enter Qty >= 0';
      final parsed = double.tryParse(t);
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        return 'Enter Qty >= 0';
      }
      if (parsed > 0 &&
          !isUnitDecimalAllowed(unit) &&
          parsed != parsed.roundToDouble()) {
        return 'Decimals not allowed for $unit';
      }
      final stock = double.tryParse(stockVal.trim()) ?? 0.0;
      if (parsed > 0 && !settings.allowOverselling && parsed > stock) {
        return 'Exceeds initial stock (set Qty = 0 to add stock later)';
      }
      return null;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          void revalidateAll() {
            nameErr = validateName(nameCtrl.text);
            priceErr = validateSellingPrice(sellingPriceCtrl.text);
            costErr = validatePurchaseCost(purchasePriceCtrl.text);
            stockErr = validateInitialStock(stockCtrl.text, selectedUnit);
            billQtyErr =
                validateBillQty(billQtyCtrl.text, stockCtrl.text, selectedUnit);
          }

          Future<void> submit() async {
            if (saving) return;
            setDlgState(() {
              generalErr = null;
              revalidateAll();
            });
            if (nameErr != null ||
                priceErr != null ||
                costErr != null ||
                stockErr != null ||
                billQtyErr != null) {
              return;
            }

            final name = nameCtrl.text.trim();
            final sell = double.parse(sellingPriceCtrl.text.trim());
            final cost = double.tryParse(purchasePriceCtrl.text.trim()) ?? 0.0;
            final stock = double.tryParse(stockCtrl.text.trim()) ?? 0.0;
            final billQty = double.tryParse(billQtyCtrl.text.trim()) ?? 0.0;

            setDlgState(() {
              saving = true;
              generalErr = null;
            });
            try {
              final cleanSku = skuCtrl.text.trim().isEmpty
                  ? 'SKU-${DateTime.now().millisecondsSinceEpoch % 1000000}'
                  : skuCtrl.text.trim();
              final cleanBarcode = barcodeCtrl.text.trim().isEmpty
                  ? cleanSku
                  : barcodeCtrl.text.trim();
              final draft = Product(
                name: name,
                sku: cleanSku,
                barcode: cleanBarcode,
                unit: selectedUnit,
                purchasePrice: cost > 0 ? cost : (sell * 0.8),
                sellingPrice: sell,
                stockQuantity: stock < 0 ? 0.0 : stock,
                alertQuantity: 5.0,
              );
              final newId = await db.addProduct(draft, allowAutoSuffix: true);
              if (selectedLocationId > 0) {
                final rawDb = db.db;
                final existingLoc = await rawDb.query(
                  'product_locations',
                  where: 'product_id = ? AND location_id = ?',
                  whereArgs: [newId, selectedLocationId],
                  limit: 1,
                );
                if (existingLoc.isEmpty) {
                  await rawDb.rawInsert(
                    'INSERT OR REPLACE INTO product_locations (product_id, location_id, qty_available, updated_at) VALUES (?, ?, ?, ?)',
                    [
                      newId,
                      selectedLocationId,
                      draft.stockQuantity,
                      DateTime.now().toIso8601String(),
                    ],
                  );
                }
              }
              final saved =
                  (await db.getProductById(newId)) ?? draft.copyWith(id: newId);
              if (ctx.mounted) Navigator.pop(ctx);
              await onProductCreated(saved, billQty);
            } catch (e) {
              if (ctx.mounted) {
                setDlgState(() {
                  saving = false;
                  generalErr = 'Could not save product: $e';
                });
              }
            }
          }

          final curBillQty = double.tryParse(billQtyCtrl.text.trim()) ?? 0.0;

          return AlertDialog(
            backgroundColor: cardBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.add_business_rounded,
                      color: Color(0xFF059669), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Quick Add Product & Add to Bill'),
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: textPrimary),
                      ),
                      Text(
                        PosLocalization.tr(
                            'Saves permanently to catalog and adds immediately to cart [Ctrl+N]'),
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
              width: 470,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (generalErr != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFFEF4444).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(generalErr!,
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFFDC2626))),
                      ),
                    Text(PosLocalization.tr('Product Name *'),
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: textSecondary)),
                    const SizedBox(height: 5),
                    TextField(
                      controller: nameCtrl,
                      autofocus: nameCtrl.text.isEmpty,
                      inputFormatters: InputValidators.titleCaseFormatters,
                      style: TextStyle(fontSize: 13.5, color: textPrimary),
                      onChanged: (val) {
                        setDlgState(() {
                          nameErr = validateName(val);
                          generalErr = null;
                        });
                      },
                      onSubmitted: (_) => submit(),
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr('e.g. Tapal Danedar 190g'),
                        errorText: nameErr,
                        isDense: true,
                        filled: true,
                        fillColor: inputBg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: inputBorder),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  PosLocalization.trParams(
                                      'Selling Price ({currency}) *',
                                      {'currency': currency}),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 5),
                              TextField(
                                controller: sellingPriceCtrl,
                                autofocus: nameCtrl.text.isNotEmpty,
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style: TextStyle(
                                    fontSize: 13.5, color: textPrimary),
                                onChanged: (val) {
                                  setDlgState(() {
                                    priceErr = val.trim().isEmpty
                                        ? null
                                        : validateSellingPrice(val);
                                    generalErr = null;
                                  });
                                },
                                onSubmitted: (_) => submit(),
                                decoration: InputDecoration(
                                  hintText: '0.00',
                                  errorText: priceErr,
                                  isDense: true,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: inputBorder),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Purchase Cost'),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 5),
                              TextField(
                                controller: purchasePriceCtrl,
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style: TextStyle(
                                    fontSize: 13.5, color: textPrimary),
                                onChanged: (val) {
                                  setDlgState(() {
                                    costErr = validatePurchaseCost(val);
                                    generalErr = null;
                                  });
                                },
                                onSubmitted: (_) => submit(),
                                decoration: InputDecoration(
                                  hintText: PosLocalization.tr('Auto 80%'),
                                  errorText: costErr,
                                  isDense: true,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: inputBorder),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Barcode / SKU'),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 5),
                              TextField(
                                controller: barcodeCtrl,
                                style: TextStyle(
                                    fontSize: 12.5, color: textPrimary),
                                onSubmitted: (_) => submit(),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: inputBorder),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Unit *'),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 5),
                              SmartMenuDropdown<String>(
                                value: unitOptions.contains(selectedUnit)
                                    ? selectedUnit
                                    : unitOptions.first,
                                items: unitOptions,
                                labelBuilder: (u) => u,
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: inputBg,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 9),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: inputBorder),
                                  ),
                                ),
                                onChanged: (val) {
                                  setDlgState(() {
                                    selectedUnit = val;
                                    stockErr = validateInitialStock(
                                        stockCtrl.text, selectedUnit);
                                    billQtyErr = validateBillQty(
                                        billQtyCtrl.text,
                                        stockCtrl.text,
                                        selectedUnit);
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Initial Stock'),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 5),
                              TextField(
                                controller: stockCtrl,
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style: TextStyle(
                                    fontSize: 12.5, color: textPrimary),
                                onChanged: (val) {
                                  setDlgState(() {
                                    stockErr =
                                        validateInitialStock(val, selectedUnit);
                                    billQtyErr = validateBillQty(
                                        billQtyCtrl.text, val, selectedUnit);
                                    generalErr = null;
                                  });
                                },
                                onSubmitted: (_) => submit(),
                                decoration: InputDecoration(
                                  hintText:
                                      PosLocalization.tr('0 or stock count'),
                                  helperText: PosLocalization.tr(
                                      '0 = add stock later via Purchase'),
                                  helperStyle: TextStyle(
                                      fontSize: 10, color: textSecondary),
                                  errorText: stockErr,
                                  isDense: true,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: inputBorder),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(PosLocalization.tr('Qty for Bill'),
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: textSecondary)),
                              const SizedBox(height: 5),
                              TextField(
                                controller: billQtyCtrl,
                                inputFormatters:
                                    InputValidators.decimalFormatters,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                style: TextStyle(
                                    fontSize: 12.5, color: textPrimary),
                                onChanged: (val) {
                                  setDlgState(() {
                                    billQtyErr = validateBillQty(
                                        val, stockCtrl.text, selectedUnit);
                                    generalErr = null;
                                  });
                                },
                                onSubmitted: (_) => submit(),
                                decoration: InputDecoration(
                                  hintText: '1',
                                  helperText: PosLocalization.tr(
                                      '0 = save to catalog only'),
                                  helperStyle: TextStyle(
                                      fontSize: 10, color: textSecondary),
                                  errorText: billQtyErr,
                                  isDense: true,
                                  filled: true,
                                  fillColor: inputBg,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: inputBorder),
                                  ),
                                ),
                              ),
                            ],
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
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel'),
                    style: TextStyle(color: textSecondary)),
              ),
              ElevatedButton.icon(
                onPressed: saving ? null : submit,
                icon: const Icon(Icons.flash_on_rounded, size: 17),
                label: Text(saving
                    ? PosLocalization.tr('Saving...')
                    : (curBillQty > 0
                        ? PosLocalization.tr('Save & Add to Bill [Enter]')
                        : PosLocalization.tr('Save Product [Enter]'))),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
