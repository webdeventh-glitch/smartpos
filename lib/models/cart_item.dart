import '../core/money.dart';
import 'product.dart';
import 'sale_item.dart';

/// Single item in POS Cart / Sale Invoice
class CartItem {
  final Product product;
  final int? variationId;
  final String? variationName;
  double quantity;
  double unitPrice;
  double discount; // amount in currency
  String? batchNumber;
  String? expiryDate;
  double bonusQuantity;
  bool manualBonusOverride;
  double packDiscount; // percentage or fixed
  String? selectedUnitName;
  double unitMultiplier;
  final double basePrice;
  String discountType; // 'fixed' or 'percentage'
  double discountValue;
  double taxAmount;
  String? taxName;
  double unitCostAtSale;
  double netTaxAmount;
  bool taxInclusive;

  CartItem({
    required this.product,
    this.variationId,
    this.variationName,
    double? basePrice,
    this.quantity = 1.0,
    required this.unitPrice,
    this.discount = 0.0,
    this.batchNumber,
    this.expiryDate,
    this.bonusQuantity = 0.0,
    this.manualBonusOverride = false,
    this.packDiscount = 0.0,
    this.selectedUnitName,
    this.unitMultiplier = 1.0,
    String? discountType,
    double? discountValue,
    this.taxAmount = 0.0,
    this.taxName,
    double? unitCostAtSale,
    double? netTaxAmount,
    bool? taxInclusive,
  })  : basePrice = basePrice ?? product.sellingPrice,
        unitCostAtSale = unitCostAtSale ?? product.purchasePrice,
        netTaxAmount = netTaxAmount ?? taxAmount,
        taxInclusive = taxInclusive ?? product.taxInclusive,
        discountType =
            discountType ?? (packDiscount > 0 ? 'percentage' : 'fixed'),
        discountValue =
            discountValue ?? (packDiscount > 0 ? packDiscount : discount) {
    // Do not force product.batchNumber (which holds the latest purchase batch)
    // onto CartItem when no explicit batch was selected; let FIFO/FEFO/LIFO resolve it.
    expiryDate ??= product.expiryDate;
    selectedUnitName ??= product.unit;
    if (this.discountType == 'percentage' &&
        this.discountValue > 0 &&
        packDiscount == 0) {
      packDiscount = this.discountValue;
    } else if (this.discountType == 'fixed' &&
        this.discountValue > 0 &&
        discount == 0) {
      discount = this.discountValue;
    }
  }

  void setItemDiscount(String type, double value) {
    final sanitized = value < 0.0 ? 0.0 : value;
    discountType = type == 'percentage' ? 'percentage' : 'fixed';
    discountValue = sanitized;
    if (discountType == 'percentage') {
      packDiscount = sanitized;
      discount = 0.0;
    } else {
      discount = sanitized;
      packDiscount = 0.0;
    }
  }

  void changeUnit(String newUnitName, double multiplier) {
    selectedUnitName = newUnitName;
    unitMultiplier = multiplier > 0 ? multiplier : 1.0;
    unitPrice = basePrice * unitMultiplier;
  }

  bool get isReturnItem => quantity < 0;

  String get displayName =>
      (variationName != null && variationName!.trim().isNotEmpty)
          ? '${product.name} ($variationName)'
          : product.name;

  double _round2(double v) => Money.round2(v);

  double get subtotal => isReturnItem
      ? -Money.clampNonNegative(packValue.abs() - calculatedDiscount)
      : Money.clampNonNegative(packValue - calculatedDiscount);

  double get packValue => _round2(unitPrice * quantity);

  double get calculatedDiscount {
    final pct = discountType == 'percentage'
        ? (discountValue > 0 ? discountValue : packDiscount)
        : packDiscount;
    final fixedAmt = discountType == 'fixed'
        ? (discountValue > 0 ? discountValue : discount)
        : discount;
    final rawPack = (unitPrice * quantity).abs();
    final total = (pct > 0 ? (rawPack * pct) / 100.0 : 0.0) + fixedAmt;
    return _round2(total.clamp(0.0, rawPack));
  }

  Map<String, dynamic> toMap(int saleId) => {
        'sale_id': saleId,
        'product_id': product.id,
        'variation_id': variationId,
        'variation_name': variationName ?? '',
        'product_name': product.name,
        'sku': product.sku,
        'unit_price': unitPrice,
        'quantity': quantity,
        'discount': calculatedDiscount,
        'subtotal': subtotal,
        'batch_number': batchNumber ?? '',
        'expiry_date': expiryDate ?? '',
        'bonus_quantity': bonusQuantity,
        'pack_discount': packDiscount,
        'unit_name': selectedUnitName ?? product.unit,
        'unit_multiplier': unitMultiplier,
        'discount_type': discountType,
        'discount_value': discountValue,
        'tax_amount': taxAmount,
        'tax_name': taxName ?? '',
        'unit_cost_at_sale': unitCostAtSale,
        'net_tax_amount': netTaxAmount,
        'tax_inclusive': taxInclusive ? 1 : 0,
      };

  Map<String, dynamic> toSavedStateMap() => {
        'product': product.toMap(),
        'variation_id': variationId,
        'variation_name': variationName ?? '',
        'base_price': basePrice,
        'quantity': quantity,
        'unit_price': unitPrice,
        'discount': discount,
        'batch_number': batchNumber ?? '',
        'expiry_date': expiryDate ?? '',
        'bonus_quantity': bonusQuantity,
        'manual_bonus_override': manualBonusOverride ? 1 : 0,
        'pack_discount': packDiscount,
        'selected_unit_name': selectedUnitName,
        'unit_multiplier': unitMultiplier,
        'discount_type': discountType,
        'discount_value': discountValue,
        'tax_amount': taxAmount,
        'tax_name': taxName ?? '',
        'unit_cost_at_sale': unitCostAtSale,
        'net_tax_amount': netTaxAmount,
        'tax_inclusive': taxInclusive ? 1 : 0,
      };

  static String? _nonEmptyOrNull(dynamic raw) {
    final s = raw?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  factory CartItem.fromSavedStateMap(Map<String, dynamic> map) => CartItem(
        product: Product.fromMap(map['product'] as Map<String, dynamic>),
        variationId: map['variation_id'] as int?,
        variationName: _nonEmptyOrNull(map['variation_name']),
        basePrice: (map['base_price'] as num?)?.toDouble(),
        quantity: (map['quantity'] as num).toDouble(),
        unitPrice: (map['unit_price'] as num).toDouble(),
        discount: (map['discount'] as num?)?.toDouble() ?? 0.0,
        batchNumber: _nonEmptyOrNull(map['batch_number']),
        expiryDate: _nonEmptyOrNull(map['expiry_date']),
        bonusQuantity: (map['bonus_quantity'] as num?)?.toDouble() ?? 0.0,
        manualBonusOverride: (map['manual_bonus_override'] as int? ?? 0) == 1,
        packDiscount: (map['pack_discount'] as num?)?.toDouble() ?? 0.0,
        selectedUnitName: _nonEmptyOrNull(map['selected_unit_name']),
        unitMultiplier: (map['unit_multiplier'] as num?)?.toDouble() ?? 1.0,
        discountType: _nonEmptyOrNull(map['discount_type']),
        discountValue: (map['discount_value'] as num?)?.toDouble(),
        taxAmount: (map['tax_amount'] as num?)?.toDouble() ?? 0.0,
        taxName: _nonEmptyOrNull(map['tax_name']),
        unitCostAtSale: (map['unit_cost_at_sale'] as num?)?.toDouble(),
        netTaxAmount: (map['net_tax_amount'] as num?)?.toDouble(),
        taxInclusive: map.containsKey('tax_inclusive')
            ? (map['tax_inclusive'] as int? ?? 0) == 1
            : null,
      );

  CartItem clone() => CartItem(
        product: product,
        variationId: variationId,
        variationName: variationName,
        basePrice: basePrice,
        quantity: quantity,
        unitPrice: unitPrice,
        discount: discount,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        bonusQuantity: bonusQuantity,
        manualBonusOverride: manualBonusOverride,
        packDiscount: packDiscount,
        selectedUnitName: selectedUnitName,
        unitMultiplier: unitMultiplier,
        discountType: discountType,
        discountValue: discountValue,
        taxAmount: taxAmount,
        taxName: taxName,
        unitCostAtSale: unitCostAtSale,
        netTaxAmount: netTaxAmount,
        taxInclusive: taxInclusive,
      );

  factory CartItem.fromSaleItem(SaleItem item, [Product? product]) {
    final prod = product ??
        Product(
          id: item.productId,
          name: item.productName,
          sku: item.sku,
          barcode: item.sku,
          sellingPrice: item.unitPrice,
          purchasePrice: item.unitCostAtSale,
          stockQuantity: 999.0,
          unit: item.unitName ?? 'Pc',
          batchNumber: item.batchNumber,
          expiryDate: item.expiryDate,
          taxInclusive: item.taxInclusive,
        );
    return CartItem(
      product: prod,
      variationId: item.variationId,
      variationName: item.variationName,
      basePrice: product?.sellingPrice ??
          (item.unitMultiplier > 0
              ? item.unitPrice / item.unitMultiplier
              : item.unitPrice),
      quantity: item.quantity,
      unitPrice: item.unitPrice,
      discount: item.discountType == 'fixed' ? item.discount : 0.0,
      batchNumber: item.batchNumber,
      expiryDate: item.expiryDate,
      bonusQuantity: item.bonusQuantity,
      packDiscount: item.packDiscount,
      selectedUnitName: item.unitName,
      unitMultiplier: item.unitMultiplier > 0 ? item.unitMultiplier : 1.0,
      discountType: item.discountType,
      discountValue: item.discountValue,
      taxAmount: item.taxAmount,
      taxName: item.taxName,
      unitCostAtSale: item.unitCostAtSale > 0
          ? item.unitCostAtSale
          : (product?.purchasePrice ?? 0.0),
      netTaxAmount: item.netTaxAmount,
      taxInclusive: item.taxInclusive,
    );
  }
}
