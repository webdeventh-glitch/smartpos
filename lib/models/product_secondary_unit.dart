import 'dart:convert';

/// Product-specific secondary packaging/selling unit with hierarchical
/// conversion support (e.g., 1 Pack = 36 Pc, 1 Container = 6 Pack = 216 Pc).
class ProductSecondaryUnit {
  final String unitName;
  final String shortName;
  final double quantityPerParent;

  /// Name of parent unit inside this product's unit hierarchy (`null`/empty =
  /// counts directly in the product's Base Unit).
  final String? parentUnitName;
  final bool allowDecimal;

  const ProductSecondaryUnit({
    required this.unitName,
    required this.shortName,
    required this.quantityPerParent,
    this.parentUnitName,
    this.allowDecimal = false,
  });

  static String formatQty(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    final decimals = (v > 0 && v < 0.001) ? 6 : 4;
    return v
        .toStringAsFixed(decimals)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Resolves how many Base Units make 1 unit of `this`, following any
  /// `parentUnitName` links safely with cycle protection.
  double resolveBaseMultiplier(
    List<ProductSecondaryUnit> allSecondaryUnits, {
    Set<String>? visited,
  }) {
    final safeQty = quantityPerParent > 0 ? quantityPerParent : 1.0;
    final parent = parentUnitName?.trim() ?? '';
    if (parent.isEmpty) return safeQty;

    final seen = {...?visited, unitName.trim().toLowerCase()};
    final parentLower = parent.toLowerCase();
    if (seen.contains(parentLower)) return safeQty;

    for (final candidate in allSecondaryUnits) {
      if (candidate.unitName.trim().toLowerCase() == parentLower ||
          candidate.shortName.trim().toLowerCase() == parentLower) {
        return safeQty *
            candidate.resolveBaseMultiplier(allSecondaryUnits, visited: seen);
      }
    }
    return safeQty;
  }

  /// Resolves the short code of this entry's direct parent unit (`baseShort`
  /// when directly measured in Base Unit).
  String resolveParentShortName(
    List<ProductSecondaryUnit> allSecondaryUnits,
    String baseShort,
  ) {
    final parent = parentUnitName?.trim() ?? '';
    if (parent.isEmpty) return baseShort;
    final parentLower = parent.toLowerCase();
    for (final candidate in allSecondaryUnits) {
      if (candidate.unitName.trim().toLowerCase() == parentLower ||
          candidate.shortName.trim().toLowerCase() == parentLower) {
        return candidate.shortName.trim().isNotEmpty
            ? candidate.shortName.trim()
            : candidate.unitName;
      }
    }
    return baseShort;
  }

  /// Human-readable label for POS/Purchases/Admin (e.g.
  /// `Pack (36 Pc)` or `Container (6 Pkt = 216 Pc)`).
  String formatUnitLabel(
    List<ProductSecondaryUnit> allSecondaryUnits,
    String baseShort,
  ) {
    final effMult = resolveBaseMultiplier(allSecondaryUnits);
    final effStr = formatQty(effMult);
    final qtyStr = formatQty(quantityPerParent);
    final parent = parentUnitName?.trim() ?? '';
    if (parent.isEmpty) {
      return '$unitName ($effStr $baseShort)';
    }
    final parentShort = resolveParentShortName(allSecondaryUnits, baseShort);
    return '$unitName ($qtyStr $parentShort = $effStr $baseShort)';
  }

  ProductSecondaryUnit copyWith({
    String? unitName,
    String? shortName,
    double? quantityPerParent,
    String? parentUnitName,
    bool clearParentUnit = false,
    bool? allowDecimal,
  }) =>
      ProductSecondaryUnit(
        unitName: unitName ?? this.unitName,
        shortName: shortName ?? this.shortName,
        quantityPerParent: quantityPerParent ?? this.quantityPerParent,
        parentUnitName:
            clearParentUnit ? null : (parentUnitName ?? this.parentUnitName),
        allowDecimal: allowDecimal ?? this.allowDecimal,
      );

  Map<String, dynamic> toMap() => {
        'unit_name': unitName,
        'short_name': shortName,
        'qty': quantityPerParent,
        if (parentUnitName != null && parentUnitName!.trim().isNotEmpty)
          'parent_unit': parentUnitName!.trim(),
        'allow_decimal': allowDecimal,
      };

  factory ProductSecondaryUnit.fromMap(Map<String, dynamic> map) =>
      ProductSecondaryUnit(
        unitName: (map['unit_name'] as String? ?? '').trim(),
        shortName: (map['short_name'] as String? ?? '').trim(),
        quantityPerParent: (map['qty'] as num?)?.toDouble() ?? 1.0,
        parentUnitName: (map['parent_unit'] as String?)?.trim(),
        allowDecimal: map['allow_decimal'] == true || map['allow_decimal'] == 1,
      );

  static List<ProductSecondaryUnit> decodeList(String? jsonStr) {
    final raw = jsonStr?.trim() ?? '';
    if (raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (m) => ProductSecondaryUnit.fromMap(Map<String, dynamic>.from(m)),
          )
          .where((u) => u.unitName.isNotEmpty && u.quantityPerParent > 0)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String? encodeList(List<ProductSecondaryUnit> items) {
    final valid = items
        .where((u) => u.unitName.trim().isNotEmpty && u.quantityPerParent > 0)
        .map((u) => u.toMap())
        .toList();
    if (valid.isEmpty) return null;
    return jsonEncode(valid);
  }
}
