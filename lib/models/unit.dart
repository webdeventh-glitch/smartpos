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
