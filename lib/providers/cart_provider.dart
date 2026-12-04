import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/money.dart';
import '../models/cart_item.dart';
import '../models/customer_group.dart';
import '../models/product.dart';
import '../models/product_variation.dart';
import '../models/tax_group.dart';
import '../models/tax_rate.dart';

/// Immutable snapshot of POS cart state (items, pricing tiers, tax groups, & discounts).
class CartState {
  final List<CartItem> items;
  final String discountType; // 'fixed' or 'percentage'
  final double discountValue;
  final double orderTax;
  final double shippingCharge;
  final bool isWholesaleMode;
  final double wholesaleDiscountPercent;
  final bool isTaxInclusive;
  final CustomerGroup? activeCustomerGroup;
  final int? activeSellingPriceGroupId;
  final Map<int, double> sellingPriceGroupPrices;
  final TaxGroup? selectedTaxGroup;
  final TaxRate? selectedTaxRate;
  final Map<String, double> taxBreakdown;
  final bool enableBonusSystem;
  final int undoDepth;
  final int redoDepth;

  const CartState({
    this.items = const [],
    this.discountType = 'fixed',
    this.discountValue = 0.0,
    this.orderTax = 0.0,
    this.shippingCharge = 0.0,
    this.isWholesaleMode = false,
    this.wholesaleDiscountPercent = 10.0,
    this.isTaxInclusive = false,
    this.activeCustomerGroup,
    this.activeSellingPriceGroupId,
    this.sellingPriceGroupPrices = const {},
    this.selectedTaxGroup,
    this.selectedTaxRate,
    this.taxBreakdown = const {},
    this.enableBonusSystem = true,
    this.undoDepth = 0,
    this.redoDepth = 0,
  });

  bool get isEmpty => items.isEmpty;
  bool get isNotEmpty => items.isNotEmpty;
  bool get canUndo => undoDepth > 0;
  bool get canRedo => redoDepth > 0;

  static double _round2(double v) => Money.round2(v);

  double get subtotal => Money.fromPaisa(
      items.fold<int>(0, (sum, item) => sum + Money.toPaisa(item.subtotal)));
  double get totalItemDiscounts => Money.fromPaisa(items.fold<int>(
      0, (sum, item) => sum + Money.toPaisa(item.calculatedDiscount)));
  double get totalQuantity =>
      items.fold(0.0, (sum, item) => sum + item.quantity);
  double get salesSubtotal => Money.fromPaisa(items
      .where((item) => item.quantity > 0)
      .fold<int>(0, (sum, item) => sum + Money.toPaisa(item.subtotal)));
  double get returnsSubtotal => Money.fromPaisa(items
      .where((item) => item.quantity < 0)
      .fold<int>(0, (sum, item) => sum + Money.toPaisa(item.subtotal.abs())));
  bool get hasReturns => items.any((item) => item.isReturnItem);

  double get calculatedDiscount {
    final base = Money.gt(salesSubtotal, 0) ? salesSubtotal : subtotal;
    if (Money.lte(base, 0)) return 0.0;
    final raw = discountType == 'percentage'
        ? base * (discountValue / 100.0)
        : discountValue;
    return _round2(raw.clamp(0.0, base));
  }

  double get grossAfterDiscount =>
      Money.clampNonNegative(salesSubtotal - calculatedDiscount);

  double get taxableSubtotal => isTaxInclusive
      ? Money.clampNonNegative(grossAfterDiscount - orderTax)
      : grossAfterDiscount;

  double get grandTotal {
    final netPaisa = Money.toPaisa(subtotal) -
        Money.toPaisa(calculatedDiscount) +
        (isTaxInclusive ? 0 : Money.toPaisa(orderTax)) +
        Money.toPaisa(shippingCharge);
    return Money.fromPaisa(netPaisa);
  }

  CartState _withHistory(int undoLen, int redoLen) => CartState(
        items: List<CartItem>.unmodifiable(items.map((e) => e.clone())),
        discountType: discountType,
        discountValue: discountValue,
        orderTax: orderTax,
        shippingCharge: shippingCharge,
        isWholesaleMode: isWholesaleMode,
        wholesaleDiscountPercent: wholesaleDiscountPercent,
        isTaxInclusive: isTaxInclusive,
        activeCustomerGroup: activeCustomerGroup,
        activeSellingPriceGroupId: activeSellingPriceGroupId,
        sellingPriceGroupPrices:
            Map<int, double>.unmodifiable(sellingPriceGroupPrices),
        selectedTaxGroup: selectedTaxGroup,
        selectedTaxRate: selectedTaxRate,
        taxBreakdown: Map<String, double>.unmodifiable(taxBreakdown),
        enableBonusSystem: enableBonusSystem,
        undoDepth: undoLen,
        redoDepth: redoLen,
      );

  CartState copyWith({
    List<CartItem>? items,
    String? discountType,
    double? discountValue,
    double? orderTax,
    double? shippingCharge,
    bool? isWholesaleMode,
    double? wholesaleDiscountPercent,
    bool? isTaxInclusive,
    CustomerGroup? activeCustomerGroup,
    bool clearCustomerGroup = false,
    int? activeSellingPriceGroupId,
    bool clearSellingPriceGroup = false,
    Map<int, double>? sellingPriceGroupPrices,
    TaxGroup? selectedTaxGroup,
    bool clearTaxGroup = false,
    TaxRate? selectedTaxRate,
    bool clearTaxRate = false,
    Map<String, double>? taxBreakdown,
    bool? enableBonusSystem,
    int? undoDepth,
    int? redoDepth,
  }) {
    return CartState(
      items: items ?? this.items,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      orderTax: orderTax ?? this.orderTax,
      shippingCharge: shippingCharge ?? this.shippingCharge,
      isWholesaleMode: isWholesaleMode ?? this.isWholesaleMode,
      wholesaleDiscountPercent:
          wholesaleDiscountPercent ?? this.wholesaleDiscountPercent,
      isTaxInclusive: isTaxInclusive ?? this.isTaxInclusive,
      activeCustomerGroup: clearCustomerGroup
          ? null
          : (activeCustomerGroup ?? this.activeCustomerGroup),
      activeSellingPriceGroupId: clearSellingPriceGroup
          ? null
          : (activeSellingPriceGroupId ?? this.activeSellingPriceGroupId),
      sellingPriceGroupPrices: clearSellingPriceGroup && clearCustomerGroup
          ? const {}
          : (sellingPriceGroupPrices ?? this.sellingPriceGroupPrices),
      selectedTaxGroup:
          clearTaxGroup ? null : (selectedTaxGroup ?? this.selectedTaxGroup),
      selectedTaxRate:
          clearTaxRate ? null : (selectedTaxRate ?? this.selectedTaxRate),
      taxBreakdown: taxBreakdown ?? this.taxBreakdown,
      enableBonusSystem: enableBonusSystem ?? this.enableBonusSystem,
      undoDepth: undoDepth ?? this.undoDepth,
      redoDepth: redoDepth ?? this.redoDepth,
    );
  }
}

/// Manages POS cart items, tiered customer pricing, group taxes, discounts, and multi-step Undo/Redo.
class CartNotifier extends Notifier<CartState> {
  static const int _maxHistory = 50;
  final List<CartState> _undoStack = [];
  final List<CartState> _redoStack = [];
  List<TaxRate> _cachedTaxRates = const [];

  @override
  CartState build() {
    _undoStack.clear();
    _redoStack.clear();
    _cachedTaxRates = const [];
    return const CartState();
  }

  double _resolveTieredUnitPrice({
    required int? productId,
    required double basePrice,
    required double unitMultiplier,
    CustomerGroup? group,
    int? explicitPriceGroupId,
    Map<int, double> groupPrices = const {},
  }) {
    final mult = unitMultiplier > 0 ? unitMultiplier : 1.0;
    final spgPrice = productId != null ? groupPrices[productId] : null;
    if (explicitPriceGroupId != null && spgPrice != null && spgPrice > 0) {
      return Money.round2(spgPrice * mult);
    }
    if (group != null) {
      final groupUnitPrice = spgPrice != null && spgPrice > 0
          ? Money.round2(spgPrice * mult)
          : null;
      return group.applyPricing(
        basePrice * mult,
        sellingPriceGroupPrice: groupUnitPrice,
      );
    }
    return Money.round2(basePrice * mult);
  }

  CartState _recomputeAutoTax(CartState candidate) {
    final grossBase = candidate.grossAfterDiscount;
    if (candidate.selectedTaxGroup != null && _cachedTaxRates.isNotEmpty) {
      if (candidate.isTaxInclusive) {
        final effRate =
            candidate.selectedTaxGroup!.computeEffectiveRate(_cachedTaxRates);
        final exTaxBase = effRate > 0
            ? Money.round2(grossBase / (1.0 + effRate / 100.0))
            : grossBase;
        final total = Money.clampNonNegative(grossBase - exTaxBase);
        final breakdown = Map<String, double>.from(
          candidate.selectedTaxGroup!
              .calculateBreakdown(exTaxBase, _cachedTaxRates),
        );
        if (breakdown.isNotEmpty) {
          final sumBk =
              breakdown.values.fold<int>(0, (s, v) => s + Money.toPaisa(v));
          final diff = Money.toPaisa(total) - sumBk;
          if (diff != 0) {
            final lastKey = breakdown.keys.last;
            breakdown[lastKey] =
                Money.fromPaisa(Money.toPaisa(breakdown[lastKey]!) + diff);
          }
        }
        return candidate.copyWith(
          orderTax: total,
          taxBreakdown: Map<String, double>.unmodifiable(breakdown),
        );
      }
      final breakdown = candidate.selectedTaxGroup!
          .calculateBreakdown(grossBase, _cachedTaxRates);
      final total = candidate.selectedTaxGroup!
          .calculateTotalTax(grossBase, _cachedTaxRates);
      return candidate.copyWith(
        orderTax: total,
        taxBreakdown: Map<String, double>.unmodifiable(breakdown),
      );
    }
    if (candidate.selectedTaxRate != null) {
      final r = candidate.selectedTaxRate!;
      final amt = candidate.isTaxInclusive
          ? (r.amount > 0
              ? Money.round2(grossBase * r.amount / (100.0 + r.amount))
              : 0.0)
          : Money.round2(grossBase * (r.amount / 100.0));
      return candidate.copyWith(
        orderTax: amt,
        taxBreakdown: Map<String, double>.unmodifiable({
          '${r.name} (${r.amount}%)': amt,
        }),
      );
    }
    return candidate;
  }

  void _commit(
    CartState nextState, {
    bool recordUndo = true,
    bool recomputeTax = true,
  }) {
    if (recordUndo) {
      _undoStack.add(state._withHistory(0, 0));
      if (_undoStack.length > _maxHistory) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
    }
    final prepared = recomputeTax ? _recomputeAutoTax(nextState) : nextState;
    final clonedItems = prepared.items.map((e) => e.clone()).toList();
    final posSubPaisa = clonedItems
        .where((i) => i.quantity > 0)
        .fold<int>(0, (s, i) => s + Money.toPaisa(i.subtotal));
    final orderTaxPaisa = Money.toPaisa(prepared.orderTax);
    int allocatedTaxPaisa = 0;
    final positiveIndices = <int>[];
    for (int i = 0; i < clonedItems.length; i++) {
      if (prepared.isTaxInclusive) {
        clonedItems[i].taxInclusive = true;
      }
      if (clonedItems[i].quantity > 0 && posSubPaisa > 0 && orderTaxPaisa > 0) {
        positiveIndices.add(i);
      } else {
        clonedItems[i].netTaxAmount = clonedItems[i].taxAmount;
      }
    }
    for (int k = 0; k < positiveIndices.length; k++) {
      final idx = positiveIndices[k];
      if (k == positiveIndices.length - 1) {
        final rem = orderTaxPaisa - allocatedTaxPaisa;
        clonedItems[idx].netTaxAmount = Money.fromPaisa(
            (rem < 0 ? 0 : rem) + Money.toPaisa(clonedItems[idx].taxAmount));
      } else {
        final share =
            ((orderTaxPaisa * Money.toPaisa(clonedItems[idx].subtotal)) /
                    posSubPaisa)
                .round();
        allocatedTaxPaisa += share;
        clonedItems[idx].netTaxAmount =
            Money.fromPaisa(share + Money.toPaisa(clonedItems[idx].taxAmount));
      }
    }
    state = prepared.copyWith(
      items: List<CartItem>.unmodifiable(clonedItems),
      taxBreakdown: Map<String, double>.unmodifiable(prepared.taxBreakdown),
      undoDepth: _undoStack.length,
      redoDepth: _redoStack.length,
    );
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    final previous = _undoStack.removeLast();
    _redoStack.add(state._withHistory(0, 0));
    state = previous.copyWith(
      undoDepth: _undoStack.length,
      redoDepth: _redoStack.length,
    );
    return true;
  }

  bool redo() {
    if (_redoStack.isEmpty) return false;
    final restored = _redoStack.removeLast();
    _undoStack.add(state._withHistory(0, 0));
    state = restored.copyWith(
      undoDepth: _undoStack.length,
      redoDepth: _redoStack.length,
    );
    return true;
  }

  void _syncAutoBonus(CartItem item, {bool? bonusEnabled}) {
    final enabled = bonusEnabled ?? state.enableBonusSystem;
    if (!enabled) {
      item.bonusQuantity = 0.0;
      item.manualBonusOverride = false;
      return;
    }
    if (item.manualBonusOverride) return;
    if (item.quantity <= 0) {
      item.bonusQuantity = 0.0;
    } else {
      item.bonusQuantity = item.product.calculateAutoBonus(item.quantity);
    }
  }

  /// Enables or disables the global bonus system on the active cart.
  void setBonusSystemEnabled(bool enabled) {
    if (state.enableBonusSystem == enabled) return;
    final updated = state.items.map((e) => e.clone()).toList();
    for (final item in updated) {
      _syncAutoBonus(item, bonusEnabled: enabled);
    }
    _commit(state.copyWith(
      items: updated,
      enableBonusSystem: enabled,
    ));
  }

  void addProduct(
    Product product, {
    double quantity = 1.0,
    bool mergeByUnitPrice = false,
    ProductVariation? variation,
    String? batchNumber,
    String? expiryDate,
    String? selectedUnitName,
    double unitMultiplier = 1.0,
    double? customUnitPrice,
    String? selectedBatchNumber,
  }) {
    final effectiveMult = unitMultiplier > 0 ? unitMultiplier : 1.0;
    final targetUnitName =
        (selectedUnitName != null && selectedUnitName.trim().isNotEmpty)
            ? selectedUnitName.trim()
            : product.unit;
    final defaultBasePrice = variation?.sellingPrice ?? product.sellingPrice;
    final basePrice = (customUnitPrice != null && customUnitPrice > 0)
        ? double.parse((customUnitPrice / effectiveMult).toStringAsFixed(4))
        : defaultBasePrice;
    final unitCost = variation?.purchasePrice ?? product.purchasePrice;
    final tieredPrice = customUnitPrice ??
        _resolveTieredUnitPrice(
          productId: product.id,
          basePrice: basePrice,
          unitMultiplier: effectiveMult,
          group: state.activeCustomerGroup,
          explicitPriceGroupId: state.activeSellingPriceGroupId,
          groupPrices: state.sellingPriceGroupPrices,
        );
    final targetBatch = selectedBatchNumber ?? batchNumber;
    final targetExpiry = expiryDate ?? product.expiryDate;
    final isIncomingReturn = quantity < 0;
    final updated = state.items.map((e) => e.clone()).toList();
    final idx = updated.indexWhere(
      (item) =>
          item.product.id == product.id &&
          item.variationId == variation?.id &&
          item.batchNumber == targetBatch &&
          item.isReturnItem == isIncomingReturn &&
          (item.selectedUnitName ?? item.product.unit) == targetUnitName &&
          (item.unitMultiplier - effectiveMult).abs() < 0.0001 &&
          (!mergeByUnitPrice || item.unitPrice == tieredPrice),
    );

    if (idx >= 0) {
      updated[idx].quantity += quantity;
      _syncAutoBonus(updated[idx]);
    } else {
      final lineProduct =
          (variation != null && variation.subSku.trim().isNotEmpty)
              ? product.copyWith(sku: variation.subSku.trim())
              : product;
      updated.add(
        CartItem(
          product: lineProduct,
          variationId: variation?.id,
          variationName: variation?.name,
          basePrice: basePrice,
          unitCostAtSale: unitCost,
          taxInclusive: state.isTaxInclusive || product.taxInclusive,
          quantity: quantity,
          unitPrice: tieredPrice,
          batchNumber: targetBatch,
          expiryDate: targetExpiry,
          bonusQuantity: state.enableBonusSystem && quantity > 0
              ? lineProduct.calculateAutoBonus(quantity)
              : 0.0,
          selectedUnitName: targetUnitName,
          unitMultiplier: effectiveMult,
          packDiscount:
              state.isWholesaleMode ? state.wholesaleDiscountPercent : 0.0,
        ),
      );
    }
    _commit(state.copyWith(items: updated));
  }

  void addCustomItem(CartItem item) {
    final updated = [...state.items.map((e) => e.clone()), item.clone()];
    _commit(state.copyWith(items: updated));
  }

  void addBundleItems(List<CartItem> bundleItems) {
    if (bundleItems.isEmpty) return;
    final updated = [
      ...state.items.map((e) => e.clone()),
      ...bundleItems.map((e) => e.clone()),
    ];
    _commit(state.copyWith(items: updated));
  }

  static bool _supportsFractionalStep(CartItem item) {
    final unit =
        (item.selectedUnitName ?? item.product.unit).trim().toLowerCase();
    const fractionalUnits = {
      'kg',
      'g',
      'gm',
      'gram',
      'grams',
      'mg',
      'l',
      'ltr',
      'liter',
      'litre',
      'ml',
      'm',
      'mtr',
      'meter',
      'metre',
      'cm',
      'ft',
      'feet',
      'yd',
      'yard',
      'lb',
      'lbs',
      'oz',
      'ton',
      'maund',
    };
    if (fractionalUnits.contains(unit)) return true;
    final absQty = item.quantity.abs();
    return (absQty - absQty.roundToDouble()).abs() > 0.0001;
  }

  void incrementQuantity(int index) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    final item = updated[index];
    final cur = item.quantity;
    final allowFrac = _supportsFractionalStep(item);
    if (cur < 0) {
      // For return lines (qty < 0), '+' increases return quantity magnitude (-1 -> -2)
      final absCur = cur.abs();
      final nextAbs = (allowFrac && absCur < 1 && absCur >= 0.25)
          ? absCur + 0.25
          : absCur + 1.0;
      item.quantity = -nextAbs;
    } else {
      item.quantity =
          (allowFrac && cur < 1 && cur >= 0.25) ? cur + 0.25 : cur + 1.0;
    }
    _syncAutoBonus(item);
    _commit(state.copyWith(items: updated));
  }

  void decrementQuantity(int index) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    final item = updated[index];
    final cur = item.quantity;
    final allowFrac = _supportsFractionalStep(item);
    var removed = false;
    if (cur < 0) {
      // For return lines (qty < 0), '-' reduces return magnitude (-2 -> -1 -> remove at 0)
      final absCur = cur.abs();
      if (absCur > 1) {
        item.quantity = -(absCur - 1.0);
      } else if (allowFrac && absCur > 0.25) {
        item.quantity = -(absCur - 0.25);
      } else {
        updated.removeAt(index);
        removed = true;
      }
    } else if (cur > 1) {
      item.quantity = cur - 1.0;
    } else if (allowFrac && cur > 0.25) {
      item.quantity = cur - 0.25;
    } else {
      updated.removeAt(index);
      removed = true;
    }
    if (!removed) {
      _syncAutoBonus(item);
    }
    _commit(state.copyWith(items: updated));
  }

  void setQuantity(int index, double quantity, {bool allowNegative = true}) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    if (quantity == 0 || (quantity < 0 && !allowNegative)) {
      updated.removeAt(index);
    } else {
      updated[index].quantity = quantity;
      _syncAutoBonus(updated[index]);
    }
    _commit(state.copyWith(items: updated));
  }

  void toggleItemAsReturn(int index) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    final item = updated[index];
    if (item.quantity > 0) {
      item.quantity = -item.quantity.abs();
    } else {
      item.quantity = item.quantity.abs();
    }
    _syncAutoBonus(item);
    _commit(state.copyWith(items: updated));
  }

  void updateLineItem(
    int index, {
    required double unitPrice,
    double discount = 0.0,
    double packDiscount = 0.0,
    String? discountType,
    double? discountValue,
    double? bonusQuantity,
    bool? manualBonusOverride,
  }) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    updated[index].unitPrice = unitPrice < 0 ? 0.0 : unitPrice;
    if (bonusQuantity != null) {
      if (!state.enableBonusSystem) {
        updated[index].bonusQuantity = 0.0;
        updated[index].manualBonusOverride = false;
      } else {
        updated[index].bonusQuantity = bonusQuantity < 0 ? 0.0 : bonusQuantity;
        updated[index].manualBonusOverride = manualBonusOverride ?? true;
      }
    } else if (manualBonusOverride == false) {
      updated[index].manualBonusOverride = false;
      _syncAutoBonus(updated[index]);
    }
    if (discountType != null && discountValue != null) {
      updated[index].setItemDiscount(discountType, discountValue);
    } else if (packDiscount > 0 && discount == 0) {
      updated[index].setItemDiscount('percentage', packDiscount);
    } else if (discount > 0 && packDiscount == 0) {
      updated[index].setItemDiscount('fixed', discount);
    } else {
      updated[index].discount = discount < 0 ? 0.0 : discount;
      updated[index].packDiscount = packDiscount < 0 ? 0.0 : packDiscount;
      updated[index].discountType = packDiscount > 0 ? 'percentage' : 'fixed';
      updated[index].discountValue = packDiscount > 0
          ? updated[index].packDiscount
          : updated[index].discount;
    }
    _commit(state.copyWith(items: updated));
  }

  void setItemDiscount(int index, String type, double value) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    updated[index].setItemDiscount(type, value);
    _commit(state.copyWith(items: updated));
  }

  void changeItemUnit(int index, String unitName, double multiplier) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList();
    updated[index].changeUnit(unitName, multiplier);
    updated[index].unitPrice = _resolveTieredUnitPrice(
      productId: updated[index].product.id,
      basePrice: updated[index].basePrice,
      unitMultiplier: updated[index].unitMultiplier,
      group: state.activeCustomerGroup,
      explicitPriceGroupId: state.activeSellingPriceGroupId,
      groupPrices: state.sellingPriceGroupPrices,
    );
    _commit(state.copyWith(items: updated));
  }

  void removeAt(int index) {
    if (index < 0 || index >= state.items.length) return;
    final updated = state.items.map((e) => e.clone()).toList()..removeAt(index);
    _commit(state.copyWith(items: updated));
  }

  /// Applies a [CustomerGroup] pricing tier (percentage or Selling Price Group matrix)
  /// to all current and future cart items. Pass `null` to revert to base selling prices.
  void applyCustomerGroup(
    CustomerGroup? group, {
    Map<int, double>? sellingPriceGroupPrices,
    bool preserveCartPrices = false,
  }) {
    final nextPrices = sellingPriceGroupPrices ??
        (group?.sellingPriceGroupId != null
            ? state.sellingPriceGroupPrices
            : const <int, double>{});
    final updated = state.items.map((e) => e.clone()).toList();
    if (!preserveCartPrices) {
      for (final item in updated) {
        item.unitPrice = _resolveTieredUnitPrice(
          productId: item.product.id,
          basePrice: item.basePrice,
          unitMultiplier: item.unitMultiplier,
          group: group,
          explicitPriceGroupId: null,
          groupPrices: nextPrices,
        );
      }
    }
    _commit(
      state.copyWith(
        items: updated,
        activeCustomerGroup: group,
        clearCustomerGroup: group == null,
        clearSellingPriceGroup: true,
        sellingPriceGroupPrices: Map<int, double>.unmodifiable(nextPrices),
      ),
    );
  }

  /// Applies a direct [SellingPriceGroup] product price matrix to all cart items.
  void applySellingPriceGroup(
    int? sellingPriceGroupId,
    Map<int, double> groupPrices,
  ) {
    final updated = state.items.map((e) => e.clone()).toList();
    for (final item in updated) {
      item.unitPrice = _resolveTieredUnitPrice(
        productId: item.product.id,
        basePrice: item.basePrice,
        unitMultiplier: item.unitMultiplier,
        group: sellingPriceGroupId == null ? state.activeCustomerGroup : null,
        explicitPriceGroupId: sellingPriceGroupId,
        groupPrices: groupPrices,
      );
    }
    _commit(
      state.copyWith(
        items: updated,
        activeSellingPriceGroupId: sellingPriceGroupId,
        clearSellingPriceGroup: sellingPriceGroupId == null,
        sellingPriceGroupPrices: Map<int, double>.unmodifiable(groupPrices),
      ),
    );
  }

  /// Switches between Tax-Exclusive (`false`, tax added on top) and
  /// Tax-Inclusive (`true`, tax extracted from item prices) billing modes.
  void setTaxInclusive(bool enabled) {
    final updated = state.items.map((e) {
      final c = e.clone();
      c.taxInclusive = enabled;
      return c;
    }).toList();
    _commit(
      state.copyWith(items: updated, isTaxInclusive: enabled),
      recomputeTax: true,
    );
  }

  void toggleWholesaleMode() {
    final nextWholesale = !state.isWholesaleMode;
    final pct = state.wholesaleDiscountPercent;
    final updated = state.items.map((e) => e.clone()).toList();
    for (final item in updated) {
      if (nextWholesale) {
        if (item.packDiscount == 0.0 && item.discount == 0.0) {
          item.setItemDiscount('percentage', pct);
        }
      } else {
        if (item.discountType == 'percentage' && item.discountValue == pct) {
          item.setItemDiscount('fixed', 0.0);
        }
      }
    }
    _commit(state.copyWith(items: updated, isWholesaleMode: nextWholesale));
  }

  void setOrderDiscount(String type, double value) {
    _commit(
      state.copyWith(
        discountType: type,
        discountValue: value < 0 ? 0.0 : value,
      ),
    );
  }

  void setOrderTax(double tax) {
    final cleanTax = tax < 0.0 ? 0.0 : tax;
    _commit(
      state.copyWith(
        orderTax: cleanTax,
        clearTaxGroup: true,
        clearTaxRate: true,
        taxBreakdown: const {},
      ),
      recomputeTax: false,
    );
  }

  void applyTaxGroup(TaxGroup? group, List<TaxRate> availableRates) {
    _cachedTaxRates = List<TaxRate>.unmodifiable(availableRates);
    if (group == null) {
      _commit(
        state.copyWith(
          orderTax: 0.0,
          clearTaxGroup: true,
          clearTaxRate: true,
          taxBreakdown: const {},
        ),
        recomputeTax: false,
      );
      return;
    }
    final next = state.copyWith(
      selectedTaxGroup: group,
      clearTaxRate: true,
    );
    _commit(next, recomputeTax: true);
  }

  void applyTaxRate(TaxRate? rate) {
    if (rate == null) {
      _commit(
        state.copyWith(
          orderTax: 0.0,
          clearTaxGroup: true,
          clearTaxRate: true,
          taxBreakdown: const {},
        ),
        recomputeTax: false,
      );
      return;
    }
    final next = state.copyWith(
      selectedTaxRate: rate,
      clearTaxGroup: true,
    );
    _commit(next, recomputeTax: true);
  }

  void setShippingCharge(double shipping) {
    _commit(state.copyWith(shippingCharge: shipping < 0.0 ? 0.0 : shipping));
  }

  void loadFromSaved({
    required List<CartItem> items,
    String discountType = 'fixed',
    double discountValue = 0.0,
    double orderTax = 0.0,
    double shippingCharge = 0.0,
    bool? isWholesaleMode,
    bool? isTaxInclusive,
    CustomerGroup? activeCustomerGroup,
    TaxGroup? selectedTaxGroup,
    List<TaxRate>? availableTaxRates,
    Map<String, double> taxBreakdown = const {},
  }) {
    if (availableTaxRates != null) {
      _cachedTaxRates = List<TaxRate>.unmodifiable(availableTaxRates);
    }
    _commit(
      CartState(
        items: items.map((e) => e.clone()).toList(),
        discountType: discountType,
        discountValue: discountValue,
        orderTax: orderTax,
        shippingCharge: shippingCharge,
        isWholesaleMode: isWholesaleMode ?? state.isWholesaleMode,
        isTaxInclusive: isTaxInclusive ??
            (items.isNotEmpty && items.every((i) => i.taxInclusive)),
        wholesaleDiscountPercent: state.wholesaleDiscountPercent,
        activeCustomerGroup: activeCustomerGroup,
        selectedTaxGroup: selectedTaxGroup,
        taxBreakdown: Map<String, double>.unmodifiable(taxBreakdown),
        enableBonusSystem: state.enableBonusSystem,
      ),
      recomputeTax: selectedTaxGroup != null,
    );
  }

  void clear({bool resetHistory = false}) {
    final fresh = CartState(
      isWholesaleMode: state.isWholesaleMode,
      wholesaleDiscountPercent: state.wholesaleDiscountPercent,
      isTaxInclusive: state.isTaxInclusive,
      enableBonusSystem: state.enableBonusSystem,
    );
    if (resetHistory) {
      _undoStack.clear();
      _redoStack.clear();
      state = fresh;
      return;
    }
    _commit(fresh, recomputeTax: false);
  }
}

final cartProvider =
    NotifierProvider<CartNotifier, CartState>(CartNotifier.new);
