/// Role classification for measurement units in Smart POS.
class UnitRole {
  static const String base = 'base';
  static const String secondary = 'secondary';
}

/// Canonical preset definition for base and secondary units.
class UnitPreset {
  final String actualName;
  final String shortName;
  final String category;
  final bool allowDecimal;
  final String unitRole;

  const UnitPreset({
    required this.actualName,
    required this.shortName,
    required this.category,
    required this.allowDecimal,
    required this.unitRole,
  });

  String get displayLabel => '$actualName ($shortName)';
}

/// Official catalog of 20 Base Units and 24 Secondary (product-wise) Units.
class UnitCatalogPresets {
  UnitCatalogPresets._();

  static const List<UnitPreset> baseUnits = [
    UnitPreset(
      actualName: 'Piece',
      shortName: 'Pc',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Kilogram',
      shortName: 'Kg',
      category: 'weight',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Gram',
      shortName: 'g',
      category: 'weight',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Milligram',
      shortName: 'mg',
      category: 'weight',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Metric Ton',
      shortName: 'MT',
      category: 'weight',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Liter',
      shortName: 'L',
      category: 'volume',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Milliliter',
      shortName: 'ml',
      category: 'volume',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Meter',
      shortName: 'm',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Centimeter',
      shortName: 'cm',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Millimeter',
      shortName: 'mm',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Kilometer',
      shortName: 'km',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Inch',
      shortName: 'in',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Foot',
      shortName: 'ft',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Yard',
      shortName: 'yd',
      category: 'length',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Square Meter',
      shortName: 'm²',
      category: 'area',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Square Foot',
      shortName: 'sqft',
      category: 'area',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Square Yard',
      shortName: 'sqyd',
      category: 'area',
      allowDecimal: true,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Dozen',
      shortName: 'Dz',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Pair',
      shortName: 'Pr',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.base,
    ),
    UnitPreset(
      actualName: 'Set',
      shortName: 'Set',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.base,
    ),
  ];

  static const List<UnitPreset> secondaryUnits = [
    UnitPreset(
      actualName: 'Pack',
      shortName: 'Pkt',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Box',
      shortName: 'Box',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Carton',
      shortName: 'Ctn',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Bundle',
      shortName: 'Bdl',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Bag',
      shortName: 'Bag',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Sack',
      shortName: 'Sack',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Bottle',
      shortName: 'Btl',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Can',
      shortName: 'Can',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Jar',
      shortName: 'Jar',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Tin',
      shortName: 'Tin',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Roll',
      shortName: 'Roll',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Strip',
      shortName: 'Strip',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Sachet',
      shortName: 'Sct',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Tray',
      shortName: 'Tray',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Sheet',
      shortName: 'Sheet',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Plate',
      shortName: 'Plate',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Bale',
      shortName: 'Bale',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Drum',
      shortName: 'Drum',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Crate',
      shortName: 'Crate',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Pouch',
      shortName: 'Pouch',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Tube',
      shortName: 'Tube',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Dozen Pack',
      shortName: 'D-Pkt',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Reel',
      shortName: 'Reel',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
    UnitPreset(
      actualName: 'Coil',
      shortName: 'Coil',
      category: 'count',
      allowDecimal: false,
      unitRole: UnitRole.secondary,
    ),
  ];

  static final Set<String> _secondaryNameKeys = {
    for (final s in secondaryUnits) s.actualName.toLowerCase(),
  };

  static bool isSecondaryPresetName(String name) =>
      _secondaryNameKeys.contains(name.trim().toLowerCase());

  static const List<String> allCategories = [
    'count',
    'weight',
    'volume',
    'length',
    'area',
  ];

  static String categoryLabel(String category) {
    switch (category.trim().toLowerCase()) {
      case 'weight':
        return 'Weight (g, Kg, MT)';
      case 'volume':
        return 'Volume (ml, L)';
      case 'length':
        return 'Length (mm, cm, m, ft, yd)';
      case 'area':
        return 'Area (sqft, sqyd, m²)';
      default:
        return 'Count & Packaging (Pc, Dz, Pack)';
    }
  }

  static final Map<String, Set<String>> _packagingCategories = {
    'pack': {'count', 'weight', 'volume', 'length', 'area'},
    'box': {'count', 'weight', 'volume', 'length', 'area'},
    'carton': {'count', 'weight', 'volume', 'length', 'area'},
    'bundle': {'count', 'weight', 'volume', 'length', 'area'},
    'crate': {'count', 'weight', 'volume', 'length', 'area'},
    'bag': {'count', 'weight'},
    'sack': {'count', 'weight'},
    'bale': {'count', 'weight', 'length'},
    'pouch': {'count', 'weight', 'volume'},
    'sachet': {'count', 'weight', 'volume'},
    'tin': {'count', 'weight', 'volume'},
    'jar': {'count', 'weight', 'volume'},
    'can': {'count', 'weight', 'volume'},
    'bottle': {'count', 'weight', 'volume'},
    'drum': {'count', 'weight', 'volume'},
    'tube': {'count', 'volume'},
    'roll': {'count', 'length', 'area'},
    'reel': {'count', 'length'},
    'coil': {'count', 'length'},
    'sheet': {'count', 'area'},
    'plate': {'count', 'area'},
    'strip': {'count'},
    'tray': {'count', 'weight'},
    'dozen pack': {'count'},
  };

  /// Canonical conversion scale to the family's base reference unit:
  /// weight -> gram, volume -> ml, length -> meter, area -> sqft, count -> piece.
  static const Map<String, ({String category, double scale})> _unitScales = {
    // Weight (reference: 1 g)
    'milligram': (category: 'weight', scale: 0.001),
    'mg': (category: 'weight', scale: 0.001),
    'gram': (category: 'weight', scale: 1.0),
    'g': (category: 'weight', scale: 1.0),
    'kilogram': (category: 'weight', scale: 1000.0),
    'kg': (category: 'weight', scale: 1000.0),
    'metric ton': (category: 'weight', scale: 1000000.0),
    'mt': (category: 'weight', scale: 1000000.0),
    // Volume (reference: 1 ml)
    'milliliter': (category: 'volume', scale: 1.0),
    'ml': (category: 'volume', scale: 1.0),
    'liter': (category: 'volume', scale: 1000.0),
    'l': (category: 'volume', scale: 1000.0),
    // Length (reference: 1 m)
    'millimeter': (category: 'length', scale: 0.001),
    'mm': (category: 'length', scale: 0.001),
    'centimeter': (category: 'length', scale: 0.01),
    'cm': (category: 'length', scale: 0.01),
    'meter': (category: 'length', scale: 1.0),
    'm': (category: 'length', scale: 1.0),
    'kilometer': (category: 'length', scale: 1000.0),
    'km': (category: 'length', scale: 1000.0),
    'inch': (category: 'length', scale: 0.0254),
    'in': (category: 'length', scale: 0.0254),
    'foot': (category: 'length', scale: 0.3048),
    'ft': (category: 'length', scale: 0.3048),
    'yard': (category: 'length', scale: 0.9144),
    'yd': (category: 'length', scale: 0.9144),
    // Area (reference: 1 sqft)
    'square foot': (category: 'area', scale: 1.0),
    'sqft': (category: 'area', scale: 1.0),
    'square yard': (category: 'area', scale: 9.0),
    'sqyd': (category: 'area', scale: 9.0),
    'square meter': (category: 'area', scale: 10.76391),
    'm²': (category: 'area', scale: 10.76391),
    // Count (reference: 1 pc)
    'piece': (category: 'count', scale: 1.0),
    'pieces': (category: 'count', scale: 1.0),
    'pc': (category: 'count', scale: 1.0),
    'pair': (category: 'count', scale: 2.0),
    'pr': (category: 'count', scale: 2.0),
    'dozen': (category: 'count', scale: 12.0),
    'dz': (category: 'count', scale: 12.0),
  };

  static (String nameLower, String shortLower) _splitUnitLabel(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.contains('(') && trimmed.contains(')')) {
      final idx = trimmed.indexOf('(');
      final namePart = trimmed.substring(0, idx).trim();
      final shortPart = trimmed.substring(idx + 1).replaceAll(')', '').trim();
      return (namePart, shortPart);
    }
    return (trimmed, trimmed);
  }

  static bool _matchesUnitLabel(
    String candidateName,
    String candidateShort,
    String targetLabel,
  ) {
    final (tName, tShort) = _splitUnitLabel(targetLabel);
    final cName = candidateName.trim().toLowerCase();
    final cShort = candidateShort.trim().toLowerCase();
    if (cName.isEmpty) return false;
    return cName == tName ||
        (tShort.isNotEmpty && cShort == tShort) ||
        (tShort.isNotEmpty && cName == tShort) ||
        cShort == tName;
  }

  /// Resolves the unit family (`weight`, `volume`, `length`, `area`, or `count`)
  /// from [dbUnits], built-in presets, or name/short-code heuristics.
  static String resolveCategory(
    String unitLabelOrName, {
    List<Unit> dbUnits = const [],
  }) {
    final (nameLower, shortLower) = _splitUnitLabel(unitLabelOrName);
    if (nameLower.isEmpty && shortLower.isEmpty) return 'count';

    for (final u in dbUnits) {
      if (_matchesUnitLabel(u.actualName, u.shortName, unitLabelOrName)) {
        final cat = u.category.trim().toLowerCase();
        if (allCategories.contains(cat)) return cat;
      }
    }

    for (final p in [...baseUnits, ...secondaryUnits]) {
      if (_matchesUnitLabel(p.actualName, p.shortName, unitLabelOrName)) {
        return p.category;
      }
    }

    final exactScale = _unitScales[nameLower] ?? _unitScales[shortLower];
    if (exactScale != null) return exactScale.category;

    final combined = '$nameLower $shortLower';
    if (RegExp(r'\b(kg|kilogram|gram|gm|mg|ton|mt|mann|maund|pao)\b')
        .hasMatch(combined)) {
      return 'weight';
    }
    if (RegExp(r'\b(liter|litre|ltr|ml|milliliter|millilitre|gallon)\b')
        .hasMatch(combined)) {
      return 'volume';
    }
    if (RegExp(r'\b(sqft|sqyd|square|m²|acre|marla|kanal)\b')
        .hasMatch(combined)) {
      return 'area';
    }
    if (RegExp(r'\b(meter|metre|cm|mm|km|inch|foot|feet|ft|yard|yd|gaz)\b')
        .hasMatch(combined)) {
      return 'length';
    }
    return 'count';
  }

  /// Suggests how many [baseUnitLabelOrName] equal 1 [secondaryUnitNameOrShort]
  /// when both belong to the same standard measurement family (e.g., 1 Kg = 1000 g).
  static double? suggestedMultiplier(
    String secondaryUnitNameOrShort,
    String baseUnitLabelOrName, {
    List<Unit> dbUnits = const [],
  }) {
    final (secName, secShort) = _splitUnitLabel(secondaryUnitNameOrShort);
    final (baseName, baseShort) = _splitUnitLabel(baseUnitLabelOrName);

    final secScale = _unitScales[secName] ?? _unitScales[secShort];
    final baseScale = _unitScales[baseName] ?? _unitScales[baseShort];
    if (secScale != null &&
        baseScale != null &&
        secScale.category == baseScale.category) {
      final raw = secScale.scale / baseScale.scale;
      if (raw > 0) {
        return double.parse(raw.toStringAsPrecision(7));
      }
    }

    // Fallback to DB relationship (if one references the other directly)
    Unit? secDb;
    Unit? baseDb;
    for (final u in dbUnits) {
      if (secDb == null &&
          _matchesUnitLabel(
              u.actualName, u.shortName, secondaryUnitNameOrShort)) {
        secDb = u;
      }
      if (baseDb == null &&
          _matchesUnitLabel(u.actualName, u.shortName, baseUnitLabelOrName)) {
        baseDb = u;
      }
    }
    if (secDb != null &&
        baseDb != null &&
        secDb.baseUnitId == baseDb.id &&
        secDb.baseUnitMultiplier > 0) {
      return secDb.baseUnitMultiplier;
    }
    if (secDb != null &&
        baseDb != null &&
        baseDb.baseUnitId == secDb.id &&
        baseDb.baseUnitMultiplier > 0) {
      return double.parse(
          (1.0 / baseDb.baseUnitMultiplier).toStringAsPrecision(7));
    }
    return null;
  }

  static bool isPackagingCompatibleWith(
    String packagingName,
    String baseCategory,
  ) {
    final normCat = baseCategory.trim().toLowerCase();
    final key = packagingName.trim().toLowerCase();
    final allowed = _packagingCategories[key];
    if (allowed != null) return allowed.contains(normCat);
    return normCat == 'count';
  }

  /// Returns product-wise secondary unit options relevant to [baseUnitLabel]:
  /// 1) Same-family measurement units (e.g. `Kilogram (Kg)` for `Gram (g)`),
  ///    excluding the product's active base unit itself.
  /// 2) Compatible packaging units (omitting unrelated units like `Meter`, `Roll`,
  ///    `Reel` for a `weight` product).
  static List<UnitPreset> compatibleSecondaryOptionsFor(
    String baseUnitLabel, {
    List<Unit> dbUnits = const [],
  }) {
    final baseCategory = resolveCategory(baseUnitLabel, dbUnits: dbUnits);
    final result = <String, UnitPreset>{};

    // 1. Same-family primary/measurement units (built-in + custom DB base units)
    for (final p in baseUnits) {
      if (p.category == baseCategory &&
          !_matchesUnitLabel(p.actualName, p.shortName, baseUnitLabel)) {
        result[p.actualName.toLowerCase()] = p;
      }
    }
    for (final u in dbUnits) {
      if (u.unitRole == UnitRole.base &&
          !_matchesUnitLabel(u.actualName, u.shortName, baseUnitLabel)) {
        final cat = resolveCategory(u.displayLabel, dbUnits: dbUnits);
        if (cat == baseCategory) {
          final key = u.actualName.trim().toLowerCase();
          result.putIfAbsent(
            key,
            () => UnitPreset(
              actualName: u.actualName.trim(),
              shortName: u.shortName.trim().isNotEmpty
                  ? u.shortName.trim()
                  : u.actualName.trim(),
              category: cat,
              allowDecimal: u.allowDecimal,
              unitRole: UnitRole.base,
            ),
          );
        }
      }
    }

    // 2. Compatible packaging secondary presets + custom DB secondary units
    for (final p in secondaryUnits) {
      if (isPackagingCompatibleWith(p.actualName, baseCategory)) {
        result.putIfAbsent(p.actualName.toLowerCase(), () => p);
      }
    }
    for (final u in dbUnits) {
      if ((u.unitRole == UnitRole.secondary ||
              isSecondaryPresetName(u.actualName)) &&
          !_matchesUnitLabel(u.actualName, u.shortName, baseUnitLabel)) {
        final key = u.actualName.trim().toLowerCase();
        final isPreset = isSecondaryPresetName(u.actualName);
        final compatible = isPreset
            ? isPackagingCompatibleWith(u.actualName, baseCategory)
            : u.category.trim().toLowerCase() == baseCategory;
        if (compatible) {
          result.putIfAbsent(
            key,
            () => UnitPreset(
              actualName: u.actualName.trim(),
              shortName: u.shortName.trim().isNotEmpty
                  ? u.shortName.trim()
                  : u.actualName.trim(),
              category: u.category,
              allowDecimal: u.allowDecimal,
              unitRole: UnitRole.secondary,
            ),
          );
        }
      }
    }

    return result.values.toList();
  }
}

/// Unit representation in Smart POS (with role, categories, and multipliers).
class Unit {
  final int? id;
  final String actualName;
  final String shortName;
  final bool allowDecimal;
  final int? baseUnitId;
  final double baseUnitMultiplier;
  final String
      category; // 'count', 'weight', 'volume', 'length', 'area', 'time'
  final String unitRole; // 'base' or 'secondary'

  Unit({
    this.id,
    required this.actualName,
    required this.shortName,
    this.allowDecimal = false,
    this.baseUnitId,
    this.baseUnitMultiplier = 1.0,
    this.category = 'count',
    this.unitRole = UnitRole.base,
  });

  bool get isSecondary => unitRole == UnitRole.secondary;
  bool get isBase => !isSecondary;

  String get displayLabel => shortName.trim().isNotEmpty &&
          shortName.trim().toLowerCase() != actualName.trim().toLowerCase()
      ? '$actualName ($shortName)'
      : actualName;

  Unit copyWith({
    int? id,
    String? actualName,
    String? shortName,
    bool? allowDecimal,
    int? baseUnitId,
    double? baseUnitMultiplier,
    String? category,
    String? unitRole,
  }) =>
      Unit(
        id: id ?? this.id,
        actualName: actualName ?? this.actualName,
        shortName: shortName ?? this.shortName,
        allowDecimal: allowDecimal ?? this.allowDecimal,
        baseUnitId: baseUnitId ?? this.baseUnitId,
        baseUnitMultiplier: baseUnitMultiplier ?? this.baseUnitMultiplier,
        category: category ?? this.category,
        unitRole: unitRole ?? this.unitRole,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'actual_name': actualName,
        'short_name': shortName,
        'allow_decimal': allowDecimal ? 1 : 0,
        'base_unit_id': baseUnitId,
        'base_unit_multiplier': baseUnitMultiplier,
        'category': category,
        'unit_role': unitRole,
      };

  factory Unit.fromMap(Map<String, dynamic> map) => Unit(
        id: map['id'] as int?,
        actualName: map['actual_name'] as String,
        shortName: map['short_name'] as String,
        allowDecimal: (map['allow_decimal'] as int? ?? 0) == 1,
        baseUnitId: map['base_unit_id'] as int?,
        baseUnitMultiplier:
            (map['base_unit_multiplier'] as num?)?.toDouble() ?? 1.0,
        category: map['category'] as String? ?? 'count',
        unitRole: (map['unit_role'] as String?) ??
            (UnitCatalogPresets.isSecondaryPresetName(
                    map['actual_name'] as String? ?? '')
                ? UnitRole.secondary
                : UnitRole.base),
      );
}
