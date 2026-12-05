import 'dart:convert';
import 'dart:math';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../models/models.dart';
import '../services/app_logger.dart';
import '../services/database_service.dart';
import '../services/product_image_service.dart';
import 'base_repository.dart';

/// Manages products, variations, units & conversions, selling price groups, warranties, categories, and brands.
class ProductRepository extends BaseRepository {
  const ProductRepository([super.dbService]);

  // Units
  Future<List<Unit>> getUnits() async {
    final rows = await db.query('units', orderBy: 'actual_name ASC');
    return rows.map((r) => Unit.fromMap(r)).toList();
  }

  Future<int> addUnit(Unit unit) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    return await db.insert('units', unit.toMap());
  }

  Future<int> updateUnit(Unit unit) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    if (unit.id == null) return 0;
    return await db
        .update('units', unit.toMap(), where: 'id = ?', whereArgs: [unit.id]);
  }

  Future<void> deleteUnit(int id) async {
    requirePermission('product.delete', anyOf: const ['product.edit']);
    await db.delete('units', where: 'id = ?', whereArgs: [id]);
  }

  bool _inferAllowDecimal(String rawUnit) {
    final u = rawUnit.toLowerCase().trim();
    return u.contains('kg') ||
        u.contains('kilo') ||
        u.contains('gram') ||
        u.contains('gm') ||
        u == 'g' ||
        u.contains('mg') ||
        u.contains('metric ton') ||
        u == 'mt' ||
        u.contains('mann') ||
        u.contains('maund') ||
        u.contains('dhari') ||
        u.contains('pao') ||
        u.contains('ton') ||
        u.contains('liter') ||
        u.contains('litre') ||
        u.contains('ltr') ||
        u == 'l' ||
        u.contains('ml') ||
        u.contains('meter') ||
        u.contains('mtr') ||
        u == 'm' ||
        u == 'cm' ||
        u == 'mm' ||
        u == 'km' ||
        u.contains('inch') ||
        u == 'in' ||
        u.contains('foot') ||
        u.contains('feet') ||
        u == 'ft' ||
        u.contains('yard') ||
        u == 'yd' ||
        u.contains('gaz') ||
        u.contains('sq') ||
        u.contains('m²') ||
        u.contains('hour') ||
        u == 'hr';
  }

  /// Returns all available selling units and sub-units for a product (Base unit + Sub-units)
  Future<List<Unit>> getConversionUnitsForProduct(Product product) async {
    final allUnits = await getUnits();
    final rawUnit = product.unit.toLowerCase().trim();

    // 1. Find matching base unit in DB with prioritized exact matching first
    // (prevents substring collisions like "Box (12 Pcs)" matching "Pc" before "Box (12 Pcs)")
    Unit? findFirst(bool Function(Unit u) test) {
      for (final u in allUnits) {
        if (test(u)) return u;
      }
      return null;
    }

    Unit? matchedBase;
    if (rawUnit.isNotEmpty) {
      matchedBase = findFirst(
        (u) =>
            '${u.actualName} (${u.shortName})'.toLowerCase().trim() == rawUnit,
      );
      matchedBase ??= findFirst(
        (u) =>
            u.actualName.toLowerCase().trim() == rawUnit ||
            u.shortName.toLowerCase().trim() == rawUnit,
      );
      matchedBase ??= findFirst(
        (u) =>
            u.baseUnitId == null &&
            (rawUnit.contains(u.actualName.toLowerCase().trim()) ||
                (u.shortName.trim().length >= 2 &&
                    rawUnit.contains(u.shortName.toLowerCase().trim()))),
      );
      matchedBase ??= findFirst(
        (u) =>
            rawUnit.contains(u.actualName.toLowerCase().trim()) ||
            (u.shortName.trim().length >= 2 &&
                rawUnit.contains(u.shortName.toLowerCase().trim())),
      );
    }

    final results = <Unit>[];

    // Always add primary/base unit (multiplier = 1.0)
    final baseName = product.unit.isNotEmpty ? product.unit : 'Pieces (Pc)';
    final baseShort = matchedBase?.shortName ??
        (product.unit.contains('(')
            ? product.unit.split('(').last.replaceAll(')', '').trim()
            : 'Pc');
    results.add(Unit(
      id: matchedBase?.id,
      actualName: baseName,
      shortName: baseShort,
      allowDecimal: matchedBase?.allowDecimal ?? _inferAllowDecimal(baseName),
      baseUnitMultiplier: 1.0,
      category: matchedBase?.category ?? 'count',
    ));

    // Explicit "none" means this product is sold strictly in its primary unit only
    final rawSubIds = product.subUnitIds?.trim() ?? '';
    if (rawSubIds.toLowerCase() == 'none') {
      return results;
    }

    // 1b. Product-wise configured Secondary Units (with hierarchical chains,
    // e.g. Pack = 36 Pc, Container = 6 Pack = 216 Pc).
    final productSecondary = product.secondaryUnits;
    if (productSecondary.isNotEmpty) {
      for (final sec in productSecondary) {
        final effMult = sec.resolveBaseMultiplier(productSecondary);
        final displayLabel = sec.formatUnitLabel(productSecondary, baseShort);
        final shortLabel = sec.shortName.trim().isNotEmpty
            ? sec.shortName.trim()
            : sec.unitName;
        if (!results.any(
            (r) => r.actualName.toLowerCase() == displayLabel.toLowerCase())) {
          results.add(Unit(
            actualName: displayLabel,
            shortName: shortLabel,
            allowDecimal: sec.allowDecimal,
            baseUnitMultiplier: effMult,
            category: matchedBase?.category ?? 'count',
            unitRole: UnitRole.secondary,
          ));
        }
      }
      return results;
    }

    // Check if product has specifically allowed sub-units (Ultimate POS sub_unit_ids style)
    final allowedSubUnitIds = rawSubIds.isNotEmpty
        ? rawSubIds
            .split(',')
            .map((s) => int.tryParse(s.trim()))
            .whereType<int>()
            .toSet()
        : null;

    // 2. Add units that reference this base unit in DB
    if (matchedBase != null && matchedBase.id != null) {
      for (final u in allUnits) {
        if (u.baseUnitId == matchedBase.id &&
            !results.any((r) =>
                r.actualName.toLowerCase() == u.actualName.toLowerCase())) {
          if (allowedSubUnitIds == null ||
              (u.id != null && allowedSubUnitIds.contains(u.id))) {
            results.add(u);
          }
        }
      }
    }

    // 2b. If product has custom secondary unit / pack size defined on the product itself
    if (product.secondaryUnit != null &&
        product.secondaryUnit!.trim().isNotEmpty &&
        product.packSize > 1) {
      final customName =
          '${product.secondaryUnit!.trim()} (${product.packSize.toInt()} $baseShort)';
      if (!results
          .any((r) => r.actualName.toLowerCase() == customName.toLowerCase())) {
        results.add(Unit(
          actualName: customName,
          shortName: product.secondaryUnit!.trim(),
          allowDecimal: false,
          baseUnitMultiplier: product.packSize,
          category: matchedBase?.category ?? 'count',
        ));
      }
    }

    // 3. Smart Commercial Fallback Presets if no custom sub-units exist in DB
    // (e.g. Pharmacy strips/boxes, Grocery Pao/Dhari/Mann, Textile meters/suits)
    if (results.length == 1) {
      if (rawUnit.contains('tab') ||
          rawUnit.contains('cap') ||
          rawUnit.contains('pill')) {
        results.add(Unit(
            actualName: 'Strip (10 Tabs)',
            shortName: 'Strip',
            allowDecimal: false,
            baseUnitMultiplier: 10.0));
        results.add(Unit(
            actualName: 'Box (100 Tabs)',
            shortName: 'Box',
            allowDecimal: false,
            baseUnitMultiplier: 100.0));
        results.add(Unit(
            actualName: 'Master Carton (2000)',
            shortName: 'Ctn',
            allowDecimal: false,
            baseUnitMultiplier: 2000.0));
      } else if (rawUnit.contains('strip')) {
        results.add(Unit(
            actualName: 'Box (10 Strips)',
            shortName: 'Box',
            allowDecimal: false,
            baseUnitMultiplier: 10.0));
        results.add(Unit(
            actualName: 'Master Carton (100 Strips)',
            shortName: 'Ctn',
            allowDecimal: false,
            baseUnitMultiplier: 100.0));
      } else if (rawUnit.contains('box') || rawUnit.contains('pack')) {
        final packMult = product.packSize > 1 ? product.packSize : 12.0;
        results.add(Unit(
            actualName: 'Carton (${packMult.toInt() * 10} Units)',
            shortName: 'Ctn',
            allowDecimal: false,
            baseUnitMultiplier: 10.0));
      } else if (rawUnit.contains('gm') ||
          rawUnit.contains('gram') ||
          rawUnit == 'g') {
        results.add(Unit(
            actualName: 'Pao (250 Grams)',
            shortName: 'Pao',
            allowDecimal: true,
            baseUnitMultiplier: 250.0));
        results.add(Unit(
            actualName: 'Aadha Kg (500 Grams)',
            shortName: '0.5Kg',
            allowDecimal: true,
            baseUnitMultiplier: 500.0));
        results.add(Unit(
            actualName: 'Kilogram (1,000 Grams)',
            shortName: 'Kg',
            allowDecimal: true,
            baseUnitMultiplier: 1000.0));
        results.add(Unit(
            actualName: 'Dhari (5 Kg)',
            shortName: 'Dhari',
            allowDecimal: true,
            baseUnitMultiplier: 5000.0));
        results.add(Unit(
            actualName: 'Mann (40 Kg)',
            shortName: 'Mann',
            allowDecimal: true,
            baseUnitMultiplier: 40000.0));
      } else if (rawUnit.contains('kg') || rawUnit.contains('kilo')) {
        results.add(Unit(
            actualName: 'Pao (0.25 Kg)',
            shortName: 'Pao',
            allowDecimal: true,
            baseUnitMultiplier: 0.25));
        results.add(Unit(
            actualName: 'Aadha Kg (0.5 Kg)',
            shortName: '0.5Kg',
            allowDecimal: true,
            baseUnitMultiplier: 0.5));
        results.add(Unit(
            actualName: '3 Pao (0.75 Kg)',
            shortName: '3 Pao',
            allowDecimal: true,
            baseUnitMultiplier: 0.75));
        results.add(Unit(
            actualName: 'Dhari (5 Kg)',
            shortName: 'Dhari',
            allowDecimal: true,
            baseUnitMultiplier: 5.0));
        results.add(Unit(
            actualName: 'Mann (40 Kg)',
            shortName: 'Mann',
            allowDecimal: true,
            baseUnitMultiplier: 40.0));
        results.add(Unit(
            actualName: 'Bori (50 Kg)',
            shortName: 'Bori',
            allowDecimal: true,
            baseUnitMultiplier: 50.0));
      } else if (rawUnit.contains('ml') || rawUnit.contains('milli')) {
        results.add(Unit(
            actualName: 'Bottle (60 ML)',
            shortName: '60ml',
            allowDecimal: false,
            baseUnitMultiplier: 60.0));
        results.add(Unit(
            actualName: 'Bottle (120 ML)',
            shortName: '120ml',
            allowDecimal: false,
            baseUnitMultiplier: 120.0));
        results.add(Unit(
            actualName: 'Liter (1,000 ML)',
            shortName: 'Ltr',
            allowDecimal: true,
            baseUnitMultiplier: 1000.0));
      } else if (rawUnit.contains('liter') ||
          rawUnit.contains('litre') ||
          rawUnit.contains('ltr')) {
        results.add(Unit(
            actualName: 'Bottle (500 ML)',
            shortName: '0.5L',
            allowDecimal: true,
            baseUnitMultiplier: 0.5));
        results.add(Unit(
            actualName: 'Can (5 Liters)',
            shortName: '5L Can',
            allowDecimal: true,
            baseUnitMultiplier: 5.0));
        results.add(Unit(
            actualName: 'Carton (16 Liters)',
            shortName: '16L Tin',
            allowDecimal: true,
            baseUnitMultiplier: 16.0));
      } else if (rawUnit.contains('meter') ||
          rawUnit.contains('mtr') ||
          rawUnit == 'm') {
        final settings = await dbService.settingsRepo.getBusinessSettings();
        final isFabrics = settings.isFabrics;
        final prodNameLower = product.name.toLowerCase();
        final prodCatLower = product.categoryName.toLowerCase();
        final isFabricItem = isFabrics ||
            prodNameLower.contains('cloth') ||
            prodNameLower.contains('fabric') ||
            prodNameLower.contains('kapra') ||
            prodNameLower.contains('lawn') ||
            prodCatLower.contains('cloth') ||
            prodCatLower.contains('fabric');

        if (isFabricItem) {
          results.add(Unit(
              actualName: 'Shalwar Piece (2.25 Mtr)',
              shortName: '2.25m',
              allowDecimal: true,
              baseUnitMultiplier: 2.25));
          results.add(Unit(
              actualName: 'Suit Piece (2.5 Mtr)',
              shortName: '2.5m',
              allowDecimal: true,
              baseUnitMultiplier: 2.5));
          results.add(Unit(
              actualName: 'Full Suit (4 Mtr)',
              shortName: '4m',
              allowDecimal: true,
              baseUnitMultiplier: 4.0));
          results.add(Unit(
              actualName: 'Thaan (20 Mtr)',
              shortName: 'Thaan',
              allowDecimal: true,
              baseUnitMultiplier: 20.0));
          results.add(Unit(
              actualName: 'Roll (100 Mtr)',
              shortName: 'Roll',
              allowDecimal: true,
              baseUnitMultiplier: 100.0));
        } else {
          // Hardware, Cables, Wires, Solar, Pipes, Electrical (Coil, Roll, Bundle)
          results.add(Unit(
              actualName: 'Coil (90 Mtr)',
              shortName: 'Coil',
              allowDecimal: true,
              baseUnitMultiplier: 90.0));
          results.add(Unit(
              actualName: 'Roll (100 Mtr)',
              shortName: 'Roll',
              allowDecimal: true,
              baseUnitMultiplier: 100.0));
          results.add(Unit(
              actualName: 'Bundle (50 Mtr)',
              shortName: 'Bundle',
              allowDecimal: true,
              baseUnitMultiplier: 50.0));
        }
      } else if (rawUnit.contains('hour') ||
          rawUnit == 'hr' ||
          rawUnit.contains('ghanta')) {
        results.add(Unit(
            actualName: 'Half Hour (30 Min)',
            shortName: '30 Min',
            allowDecimal: false,
            baseUnitMultiplier: 0.5,
            category: 'time'));
        results.add(Unit(
            actualName: 'Full Day (24 Hrs)',
            shortName: 'Day',
            allowDecimal: false,
            baseUnitMultiplier: 24.0,
            category: 'time'));
      } else if (rawUnit.contains('min') || rawUnit.contains('minute')) {
        results.add(Unit(
            actualName: 'Hour (60 Mins)',
            shortName: 'Hr',
            allowDecimal: false,
            baseUnitMultiplier: 60.0,
            category: 'time'));
      } else if (rawUnit.contains('foot') ||
          rawUnit.contains('feet') ||
          rawUnit == 'ft') {
        results.add(Unit(
            actualName: 'Yard / Gaz (3 Ft)',
            shortName: 'Gaz',
            allowDecimal: true,
            baseUnitMultiplier: 3.0,
            category: 'length'));
      }
    }

    return results;
  }

  // Selling Price Groups
  Future<List<SellingPriceGroup>> getSellingPriceGroups() async {
    final rows = await db.query('selling_price_groups', orderBy: 'id ASC');
    return rows.map((r) => SellingPriceGroup.fromMap(r)).toList();
  }

  Future<int> addSellingPriceGroup(SellingPriceGroup group) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    return await db.insert('selling_price_groups', group.toMap());
  }

  Future<int> updateSellingPriceGroup(SellingPriceGroup group) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    if (group.id == null) return 0;
    return await db.update('selling_price_groups', group.toMap(),
        where: 'id = ?', whereArgs: [group.id]);
  }

  Future<void> deleteSellingPriceGroup(int id) async {
    requirePermission('product.delete', anyOf: const ['product.edit']);
    await db.transaction((txn) async {
      await txn.delete('product_group_prices',
          where: 'selling_price_group_id = ?', whereArgs: [id]);
      await txn.rawUpdate(
        'UPDATE customer_groups SET selling_price_group_id = NULL WHERE selling_price_group_id = ?',
        [id],
      );
      await txn
          .delete('selling_price_groups', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Returns `productId -> groupPrice` matrix for a [sellingPriceGroupId].
  Future<Map<int, double>> getProductPricesForGroup(
      int sellingPriceGroupId) async {
    final rows = await db.query(
      'product_group_prices',
      columns: ['product_id', 'group_price'],
      where:
          'selling_price_group_id = ? AND variation_id = 0 AND group_price > 0',
      whereArgs: [sellingPriceGroupId],
    );
    return {
      for (final r in rows)
        if (r['product_id'] != null)
          r['product_id'] as int: (r['group_price'] as num).toDouble(),
    };
  }

  /// Upserts (or clears when `<= 0`) a single product's group price.
  Future<void> setProductGroupPrice({
    required int productId,
    required int sellingPriceGroupId,
    required double groupPrice,
    int variationId = 0,
  }) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    final now = DateTime.now().toIso8601String();
    if (groupPrice <= 0) {
      await db.delete(
        'product_group_prices',
        where:
            'product_id = ? AND variation_id = ? AND selling_price_group_id = ?',
        whereArgs: [productId, variationId, sellingPriceGroupId],
      );
      return;
    }
    await db.insert(
      'product_group_prices',
      {
        'product_id': productId,
        'variation_id': variationId,
        'selling_price_group_id': sellingPriceGroupId,
        'group_price': double.parse(groupPrice.toStringAsFixed(2)),
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Atomically saves a full product price matrix for [sellingPriceGroupId].
  Future<void> saveProductGroupPricesBatch(
    int sellingPriceGroupId,
    Map<int, double> prices,
  ) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    final now = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      await txn.delete(
        'product_group_prices',
        where: 'selling_price_group_id = ? AND variation_id = 0',
        whereArgs: [sellingPriceGroupId],
      );
      for (final entry in prices.entries) {
        if (entry.value <= 0) continue;
        await txn.insert(
          'product_group_prices',
          {
            'product_id': entry.key,
            'variation_id': 0,
            'selling_price_group_id': sellingPriceGroupId,
            'group_price': double.parse(entry.value.toStringAsFixed(2)),
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  // Warranties
  Future<List<Warranty>> getWarranties() async {
    final rows = await db.query('warranties', orderBy: 'duration ASC');
    return rows.map((r) => Warranty.fromMap(r)).toList();
  }

  Future<int> addWarranty(Warranty warranty) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    return await db.insert('warranties', warranty.toMap());
  }

  Future<int> updateWarranty(Warranty warranty) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    if (warranty.id == null) return 0;
    return await db.update('warranties', warranty.toMap(),
        where: 'id = ?', whereArgs: [warranty.id]);
  }

  Future<void> deleteWarranty(int id) async {
    requirePermission('product.delete', anyOf: const ['product.edit']);
    await db.delete('warranties', where: 'id = ?', whereArgs: [id]);
  }

  // Variation Templates
  Future<List<VariationTemplate>> getVariationTemplates() async {
    final rows = await db.query('variation_templates', orderBy: 'name ASC');
    return rows.map((r) => VariationTemplate.fromMap(r)).toList();
  }

  Future<int> addVariationTemplate(VariationTemplate template) async {
    return await db.insert('variation_templates', template.toMap());
  }

  Future<int> updateVariationTemplate(VariationTemplate template) async {
    if (template.id == null) return 0;
    return await db.update('variation_templates', template.toMap(),
        where: 'id = ?', whereArgs: [template.id]);
  }

  Future<void> deleteVariationTemplate(int id) async {
    await db.delete('variation_templates', where: 'id = ?', whereArgs: [id]);
  }

  // Product Variations
  Future<List<ProductVariation>> getProductVariations(int productId) async {
    final rows = await db
        .query('variations', where: 'product_id = ?', whereArgs: [productId]);
    return rows.map((r) => ProductVariation.fromMap(r)).toList();
  }

  Future<int> addProductWithVariations(
    Product product,
    List<ProductVariation> variations, {
    bool allowAutoSuffix = false,
  }) async {
    requirePermission('product.create', anyOf: const ['product.import']);
    return await db.transaction((txn) async {
      String uniqueSku = product.sku.trim();
      if (uniqueSku.isEmpty) {
        uniqueSku = 'PRD-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      }
      final existingActiveSku = await txn.query('products',
          where: 'sku = ? COLLATE NOCASE AND deleted_at IS NULL',
          whereArgs: [uniqueSku],
          limit: 1);
      if (existingActiveSku.isNotEmpty) {
        if (!allowAutoSuffix) {
          throw StateError('A product with SKU "$uniqueSku" already exists.');
        }
        uniqueSku = '$uniqueSku-${Random().nextInt(900) + 100}';
      } else {
        final existingAnySku = await txn.query('products',
            columns: ['id'],
            where: 'sku = ? COLLATE NOCASE',
            whereArgs: [uniqueSku],
            limit: 1);
        if (existingAnySku.isNotEmpty) {
          uniqueSku = '$uniqueSku-${Random().nextInt(900) + 100}';
        }
      }

      String uniqueBarcode = product.barcode.trim();
      if (uniqueBarcode.isEmpty) {
        uniqueBarcode = uniqueSku;
      }
      final existingActiveBarcode = await txn.query('products',
          where: 'barcode = ? COLLATE NOCASE AND deleted_at IS NULL',
          whereArgs: [uniqueBarcode],
          limit: 1);
      if (existingActiveBarcode.isNotEmpty) {
        if (!allowAutoSuffix) {
          throw StateError(
              'A product with Barcode "$uniqueBarcode" already exists.');
        }
        uniqueBarcode = '$uniqueBarcode-${Random().nextInt(900) + 100}';
      } else {
        final existingAnyBarcode = await txn.query('products',
            columns: ['id'],
            where: 'barcode = ? COLLATE NOCASE',
            whereArgs: [uniqueBarcode],
            limit: 1);
        if (existingAnyBarcode.isNotEmpty) {
          uniqueBarcode = '$uniqueBarcode-${Random().nextInt(900) + 100}';
        }
      }

      final pToSave = product.copyWith(sku: uniqueSku, barcode: uniqueBarcode);
      final prodId = await txn.insert('products', pToSave.toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort);
      final defaultLocId = await resolveDefaultLocationId(txn);
      await txn.rawInsert(
        'INSERT OR REPLACE INTO product_locations (product_id, location_id, qty_available, updated_at) VALUES (?, ?, ?, ?)',
        [
          prodId,
          defaultLocId,
          pToSave.stockQuantity,
          DateTime.now().toIso8601String(),
        ],
      );
      for (var v in variations) {
        await txn.insert('variations', v.toMap(prodId),
            conflictAlgorithm: ConflictAlgorithm.abort);
      }
      await queueProductSnapshotsInTxn(txn, [prodId]);
      return prodId;
    }).then((prodId) {
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'product_create',
        extra: {'productId': prodId},
      );
      return prodId;
    });
  }

  Future<void> _assertNoProductCollision(
    DatabaseExecutor txn,
    Product product,
  ) async {
    final sku = product.sku.trim();
    if (sku.isNotEmpty) {
      final skuCollision = await txn.query(
        'products',
        columns: ['id', 'name'],
        where: 'sku = ? COLLATE NOCASE AND id != ?',
        whereArgs: [sku, product.id ?? -1],
        limit: 1,
      );
      if (skuCollision.isNotEmpty) {
        throw StateError(
          'SKU "$sku" is already used by product "${skuCollision.first['name']}".',
        );
      }
    }
    final barcode = product.barcode.trim();
    if (barcode.isNotEmpty) {
      final bcCollision = await txn.query(
        'products',
        columns: ['id', 'name'],
        where: 'barcode = ? COLLATE NOCASE AND id != ?',
        whereArgs: [barcode, product.id ?? -1],
        limit: 1,
      );
      if (bcCollision.isNotEmpty) {
        throw StateError(
          'Barcode "$barcode" is already used by product "${bcCollision.first['name']}".',
        );
      }
    }
  }

  Future<void> updateProductWithVariations(
      Product product, List<ProductVariation> variations) async {
    requirePermission('product.edit');
    if (product.id == null) {
      throw ArgumentError(
          'Product ID is required for updateProductWithVariations.');
    }
    final prodId = product.id!;
    await db.transaction((txn) async {
      await _assertNoProductCollision(txn, product);

      final oldProdRows = await txn.query(
        'products',
        columns: ['stock_quantity'],
        where: 'id = ?',
        whereArgs: [prodId],
        limit: 1,
      );
      final oldStock = oldProdRows.isNotEmpty
          ? ((oldProdRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0)
          : 0.0;
      final stockDiff = product.stockQuantity - oldStock;
      if (stockDiff.abs() > 0.0001) {
        final defaultLocId = await resolveDefaultLocationId(txn);
        await adjustLocationStock(
          txn,
          productId: prodId,
          locationId: defaultLocId,
          delta: stockDiff,
        );
      }

      await txn.update(
        'products',
        product.toMap(),
        where: 'id = ?',
        whereArgs: [prodId],
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      // Upsert variations in place to preserve historical sale_items.variation_id links
      final existingVarRows = await txn.query(
        'variations',
        columns: ['id'],
        where: 'product_id = ?',
        whereArgs: [prodId],
      );
      final existingIds =
          existingVarRows.map((r) => r['id'] as int?).whereType<int>().toSet();
      final retainedIds = <int>{};

      for (final v in variations) {
        if (v.id != null && existingIds.contains(v.id)) {
          retainedIds.add(v.id!);
          await txn.update(
            'variations',
            v.toMap(prodId),
            where: 'id = ? AND product_id = ?',
            whereArgs: [v.id, prodId],
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        } else {
          final map = v.toMap(prodId)..remove('id');
          await txn.insert(
            'variations',
            map,
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        }
      }

      for (final removedId in existingIds.difference(retainedIds)) {
        final usageRows = await txn.rawQuery(
          'SELECT COUNT(*) AS cnt FROM sale_items WHERE variation_id = ?',
          [removedId],
        );
        final usedInSales = (usageRows.first['cnt'] as num?)?.toInt() ?? 0;
        if (usedInSales > 0) {
          throw StateError(
            'Cannot delete variation #$removedId because it is referenced in $usedInSales historical sale line(s).',
          );
        }
        await txn.delete(
          'variations',
          where: 'id = ? AND product_id = ?',
          whereArgs: [removedId, prodId],
        );
      }
      await queueProductSnapshotsInTxn(txn, [prodId]);
    });
    notifySyncAndRealtime(
      stockChanged: true,
      source: 'product_update',
      extra: {'productId': prodId},
    );
  }

  // Products
  Future<List<Product>> getProducts(
      {int? categoryId, int? brandId, String? search}) async {
    final List<String> conditions = ['deleted_at IS NULL'];
    final List<dynamic> whereArgs = [];

    if (categoryId != null) {
      conditions.add('category_id = ?');
      whereArgs.add(categoryId);
    }
    if (brandId != null) {
      conditions.add('brand_id = ?');
      whereArgs.add(brandId);
    }
    if (search != null && search.isNotEmpty) {
      conditions.add('(name LIKE ? OR sku LIKE ? OR barcode LIKE ?)');
      whereArgs.addAll(['%$search%', '%$search%', '%$search%']);
    }

    final where = conditions.isNotEmpty ? conditions.join(' AND ') : null;
    final rows = await db.query('products',
        where: where,
        whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
        orderBy: 'name ASC');
    return rows.map((e) => Product.fromMap(e)).toList();
  }

  /// Builds shared SQLite filter predicates for product list & cursor queries.
  ({List<String> conditions, List<dynamic> args})
      _buildProductFilterPredicates({
    int? categoryId,
    int? brandId,
    String? search,
    String stockFilter = 'all',
    String productType = 'all',
    bool featuredOnly = false,
  }) {
    final conditions = <String>['deleted_at IS NULL'];
    final args = <dynamic>[];

    if (categoryId != null) {
      conditions.add('category_id = ?');
      args.add(categoryId);
    }
    if (brandId != null) {
      conditions.add('brand_id = ?');
      args.add(brandId);
    }
    if (featuredOnly) {
      conditions.add('COALESCE(is_featured, 0) = 1');
    }
    if (productType != 'all' && productType.isNotEmpty) {
      conditions.add('type = ?');
      args.add(productType);
    }
    if (stockFilter == 'in_stock') {
      conditions.add('COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0');
    } else if (stockFilter == 'low' || stockFilter == 'low_stock') {
      conditions.add(
          '(COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0 AND stock_quantity <= alert_quantity)');
    } else if (stockFilter == 'out' || stockFilter == 'out_of_stock') {
      conditions
          .add('(COALESCE(manage_stock, 1) != 0 AND stock_quantity <= 0)');
    }
    final cleanSearch = search?.trim() ?? '';
    if (cleanSearch.isNotEmpty) {
      final q = '%$cleanSearch%';
      conditions.add(
        '(name LIKE ? OR sku LIKE ? OR barcode LIKE ? OR EXISTS (SELECT 1 FROM variations v WHERE v.product_id = products.id AND v.sub_sku LIKE ?))',
      );
      args.addAll([q, q, q, q]);
    }
    return (conditions: conditions, args: args);
  }

  /// Fetches a page of products using either keyset cursor ([cursorName] + [cursorId])
  /// for fast infinite scrolling or SQL OFFSET pagination for page bars.
  Future<PagedResult<Product>> getProductsPaged({
    int? categoryId,
    int? brandId,
    String? search,
    String stockFilter = 'all',
    String productType = 'all',
    bool featuredOnly = false,
    int page = 1,
    int pageSize = 25,
    String? cursorName,
    int? cursorId,
    bool includeTotalCount = true,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize < 1 ? 25 : pageSize;
    final baseFilter = _buildProductFilterPredicates(
      categoryId: categoryId,
      brandId: brandId,
      search: search,
      stockFilter: stockFilter,
      productType: productType,
      featuredOnly: featuredOnly,
    );

    final queryConditions = List<String>.from(baseFilter.conditions);
    final queryArgs = List<dynamic>.from(baseFilter.args);
    final useCursor = cursorName != null && cursorId != null;

    if (useCursor) {
      queryConditions.add(
        '(name COLLATE NOCASE > ? COLLATE NOCASE OR (name COLLATE NOCASE = ? COLLATE NOCASE AND id > ?))',
      );
      queryArgs.addAll([cursorName, cursorName, cursorId]);
    }

    final whereClause =
        queryConditions.isNotEmpty ? queryConditions.join(' AND ') : null;
    final rows = await db.query(
      'products',
      where: whereClause,
      whereArgs: queryArgs.isNotEmpty ? queryArgs : null,
      orderBy: 'name COLLATE NOCASE ASC, id ASC',
      limit: safePageSize + 1,
      offset: useCursor ? null : (safePage - 1) * safePageSize,
    );

    final hasMore = rows.length > safePageSize;
    final items =
        rows.take(safePageSize).map((e) => Product.fromMap(e)).toList();

    int totalCount = 0;
    if (includeTotalCount) {
      final baseWhere = baseFilter.conditions.isNotEmpty
          ? 'WHERE ${baseFilter.conditions.join(' AND ')}'
          : '';
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS total FROM products $baseWhere',
        baseFilter.args,
      );
      totalCount = (countRows.first['total'] as int?) ?? 0;
    }

    return PagedResult<Product>(
      items: items,
      totalCount: totalCount,
      currentPage: safePage,
      pageSize: safePageSize,
      nextCursorId: items.isNotEmpty ? items.last.id : cursorId,
      nextCursorSortValue: items.isNotEmpty ? items.last.name : cursorName,
      hasMore: hasMore,
    );
  }

  /// Fast single-pass aggregate metrics for the Products screen header cards.
  Future<Map<String, num>> getProductCatalogStats() async {
    final rows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_count,
        COALESCE(SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0 AND stock_quantity <= alert_quantity THEN 1 ELSE 0 END), 0) AS low_stock_count,
        COALESCE(SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity <= 0 THEN 1 ELSE 0 END), 0) AS out_of_stock_count,
        COALESCE(SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0 THEN stock_quantity * purchase_price ELSE 0.0 END), 0.0) AS stock_value,
        COALESCE(SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0 THEN stock_quantity ELSE 0.0 END), 0.0) AS total_units,
        COALESCE(SUM(CASE WHEN COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0 THEN stock_quantity * selling_price ELSE 0.0 END), 0.0) AS selling_value
      FROM products
      WHERE deleted_at IS NULL
    ''');
    final row = rows.first;
    return {
      'totalCount': (row['total_count'] as num?)?.toInt() ?? 0,
      'lowStockCount': (row['low_stock_count'] as num?)?.toInt() ?? 0,
      'outOfStockCount': (row['out_of_stock_count'] as num?)?.toInt() ?? 0,
      'stockValue': (row['stock_value'] as num?)?.toDouble() ?? 0.0,
      'totalUnits': (row['total_units'] as num?)?.toDouble() ?? 0.0,
      'sellingValue': (row['selling_value'] as num?)?.toDouble() ?? 0.0,
    };
  }

  /// Resolves a map of `productId -> imagePath` only for the requested product IDs.
  Future<Map<int, String>> getProductImagePathsByIds(
    Iterable<int> productIds,
  ) async {
    final ids = productIds.where((id) => id > 0).toSet().toList();
    if (ids.isEmpty) return const {};
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT id, image_path, image_color FROM products WHERE id IN ($placeholders)',
      ids,
    );
    final result = <int, String>{};
    for (final row in rows) {
      final id = row['id'] as int?;
      if (id == null) continue;
      final resolved = ProductImageService.resolveImagePath(
        imagePath: row['image_path'] as String?,
        imageColor: row['image_color'] as String?,
      );
      if (resolved != null) {
        result[id] = resolved;
      }
    }
    return result;
  }

  /// Looks up a product by SKU, barcode, or variation `sub_sku`, returning both
  /// the parent [Product] and the matched [ProductVariation] when scanned by sub-SKU.
  Future<(Product, ProductVariation?)?> getProductWithMatchedVariationByCode(
    String code,
  ) async {
    final clean = code.trim();
    if (clean.isEmpty) return null;

    final rows = await db.query(
      'products',
      where:
          'deleted_at IS NULL AND (sku = ? COLLATE NOCASE OR barcode = ? COLLATE NOCASE)',
      whereArgs: [clean, clean],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return (Product.fromMap(rows.first), null);
    }

    final varRows = await db.query(
      'variations',
      where: 'sub_sku = ? COLLATE NOCASE',
      whereArgs: [clean],
      limit: 1,
    );
    if (varRows.isNotEmpty) {
      final v = ProductVariation.fromMap(varRows.first);
      final prodRows = await db.query(
        'products',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [v.productId],
        limit: 1,
      );
      if (prodRows.isNotEmpty) {
        return (Product.fromMap(prodRows.first), v);
      }
    }
    return null;
  }

  Future<Product?> getProductByCode(String code) async {
    final clean = code.trim();
    final rows = await db.query('products',
        where:
            'deleted_at IS NULL AND (sku = ? COLLATE NOCASE OR barcode = ? COLLATE NOCASE)',
        whereArgs: [clean, clean],
        limit: 1);
    if (rows.isNotEmpty) return Product.fromMap(rows.first);

    // Variation Sub-SKU Lookup
    final varRows = await db.query('variations',
        where: 'sub_sku = ? COLLATE NOCASE', whereArgs: [clean], limit: 1);
    if (varRows.isNotEmpty) {
      final v = ProductVariation.fromMap(varRows.first);
      final prodRows = await db.query('products',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [v.productId],
          limit: 1);
      if (prodRows.isNotEmpty) {
        final p = Product.fromMap(prodRows.first);
        return p.copyWith(
          name: '${p.name} (${v.name})',
          sku: v.subSku,
          barcode: v.subSku,
          purchasePrice: v.purchasePrice,
          sellingPrice: v.sellingPrice,
          stockQuantity: v.stockQuantity,
        );
      }
    }
    return null;
  }

  Future<int> addProduct(
    Product product, {
    bool allowAutoSuffix = false,
  }) async {
    requirePermission('product.create', anyOf: const ['product.import']);
    String uniqueSku = product.sku.trim();
    if (uniqueSku.isEmpty) {
      uniqueSku = 'PRD-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    }
    final existingSku = await db.query('products',
        where: 'sku = ? COLLATE NOCASE AND deleted_at IS NULL',
        whereArgs: [uniqueSku],
        limit: 1);
    if (existingSku.isNotEmpty) {
      if (!allowAutoSuffix) {
        throw StateError('A product with SKU "$uniqueSku" already exists.');
      }
      uniqueSku = '$uniqueSku-${Random().nextInt(900) + 100}';
    }

    String uniqueBarcode = product.barcode.trim();
    if (uniqueBarcode.isEmpty) {
      uniqueBarcode = uniqueSku;
    }
    final existingBarcode = await db.query('products',
        where: 'barcode = ? COLLATE NOCASE AND deleted_at IS NULL',
        whereArgs: [uniqueBarcode],
        limit: 1);
    if (existingBarcode.isNotEmpty) {
      if (!allowAutoSuffix) {
        throw StateError(
            'A product with Barcode "$uniqueBarcode" already exists.');
      }
      uniqueBarcode = '$uniqueBarcode-${Random().nextInt(900) + 100}';
    }

    final pToSave = product.copyWith(sku: uniqueSku, barcode: uniqueBarcode);
    final id = await db.insert('products', pToSave.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort);
    final defaultLocId = await resolveDefaultLocationId(db);
    await db.rawInsert(
      'INSERT OR REPLACE INTO product_locations (product_id, location_id, qty_available, updated_at) VALUES (?, ?, ?, ?)',
      [
        id,
        defaultLocId,
        pToSave.stockQuantity,
        DateTime.now().toIso8601String(),
      ],
    );
    final pMap = pToSave.toMap()..['id'] = id;
    if (!DatabaseService.suppressSync) {
      try {
        await dbService.queueSyncItem(
          entityType: 'product',
          entityId: id.toString(),
          action: 'create',
          payload: pMap,
        );
        dbService.triggerAsyncMySqlSync();
      } catch (e, st) {
        AppLogger.warning('ProductRepository',
            'Sync queue non-fatal notice (addProduct)', e, st);
      }
    }
    await recordActivity(
      action: 'created',
      entityType: 'product',
      entityId: id,
      newValues: {
        'name': pToSave.name,
        'sku': pToSave.sku,
        'selling_price': pToSave.sellingPrice,
        'stock_quantity': pToSave.stockQuantity,
      },
    );
    return id;
  }

  Future<int> insertProduct(Product product) => addProduct(product);

  Future<Product?> getProduct(int id) => getProductById(id);

  Future<Product?> getProductById(int id) async {
    final rows = await db.query('products',
        where: 'id = ? AND deleted_at IS NULL', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final vars = await getProductVariations(id);
    return Product.fromMap(rows.first, variations: vars);
  }

  Future<int> updateProduct(Product product) async {
    requirePermission('product.edit');
    final oldRows = product.id != null
        ? await db.query('products',
            where: 'id = ?', whereArgs: [product.id], limit: 1)
        : const <Map<String, dynamic>>[];
    final res = await db.transaction((txn) async {
      await _assertNoProductCollision(txn, product);
      if (product.id != null && oldRows.isNotEmpty) {
        final oldStock =
            (oldRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
        final stockDiff = product.stockQuantity - oldStock;
        if (stockDiff.abs() > 0.0001) {
          final defaultLocId = await resolveDefaultLocationId(txn);
          await adjustLocationStock(
            txn,
            productId: product.id!,
            locationId: defaultLocId,
            delta: stockDiff,
          );
          if (!DatabaseService.suppressSync) {
            await txn.insert('stock_adjustments', {
              'ref_no':
                  'ADJ-EDIT-${product.id}-${DateTime.now().millisecondsSinceEpoch % 100000}',
              'location_id': defaultLocId,
              'location_name': 'Main Branch HQ',
              'adjustment_type': stockDiff > 0 ? 'increase' : 'normal',
              'total_amount': (stockDiff.abs() * product.purchasePrice),
              'recovered_amount': 0.0,
              'reason': 'Direct product catalog stock edit',
              'date': DateTime.now().toIso8601String(),
              'items_json': jsonEncode([
                {
                  'product_id': product.id,
                  'product_name': product.name,
                  'sku': product.sku,
                  'quantity': stockDiff.abs(),
                  'unit_price': product.purchasePrice,
                  'unit_cost': product.purchasePrice,
                  'direction': stockDiff > 0 ? 'in' : 'out',
                }
              ]),
            });
          }
        }
      }
      return await txn.update(
        'products',
        product.toMap(),
        where: 'id = ?',
        whereArgs: [product.id],
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    });
    if (!DatabaseService.suppressSync) {
      try {
        await dbService.queueSyncItem(
          entityType: 'product',
          entityId: (product.id ?? 0).toString(),
          action: 'update',
          payload: product.toMap(),
        );
        dbService.triggerAsyncMySqlSync();
      } catch (e, st) {
        AppLogger.warning('ProductRepository',
            'Sync queue non-fatal notice (updateProduct)', e, st);
      }
    }
    await recordActivity(
      action: 'updated',
      entityType: 'product',
      entityId: product.id,
      oldValues: oldRows.isNotEmpty
          ? {
              'name': oldRows.first['name'],
              'selling_price': oldRows.first['selling_price'],
              'stock_quantity': oldRows.first['stock_quantity'],
            }
          : null,
      newValues: {
        'name': product.name,
        'selling_price': product.sellingPrice,
        'stock_quantity': product.stockQuantity,
      },
    );
    return res;
  }

  /// Checks whether a product has any linked commercial or inventory transactions
  Future<Map<String, dynamic>> checkProductTransactionUsage(
      int productId) async {
    int salesCount = 0;
    int purchasesCount = 0;
    int otherCount = 0;

    final sRows = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM sale_items si JOIN sales s ON si.sale_id = s.id WHERE si.product_id = ? AND s.deleted_at IS NULL',
      [productId],
    );
    if (sRows.isNotEmpty) {
      salesCount = (sRows.first['cnt'] as num?)?.toInt() ?? 0;
    }

    // Purchases store lines in purchases.items_json (no purchase_items table exists)
    final pRows = await db.query(
      'purchases',
      columns: ['items_json'],
      where: 'deleted_at IS NULL AND items_json LIKE ?',
      whereArgs: ['%$productId%'],
    );
    for (final row in pRows) {
      try {
        final decoded = jsonDecode(row['items_json']?.toString() ?? '[]');
        if (decoded is List &&
            decoded.any((it) =>
                it is Map &&
                (it['product_id'] as num?)?.toInt() == productId)) {
          purchasesCount++;
        }
      } catch (_) {}
    }

    for (final sql in [
      'SELECT COUNT(*) as cnt FROM sale_return_items WHERE product_id = ?',
      'SELECT COUNT(*) as cnt FROM purchase_return_items WHERE product_id = ?',
    ]) {
      final rows = await db.rawQuery(sql, [productId]);
      if (rows.isNotEmpty) {
        otherCount += (rows.first['cnt'] as num?)?.toInt() ?? 0;
      }
    }

    // Block if used as a component inside another bundle product
    final bundleRows = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM product_bundles WHERE sub_product_id = ?',
      [productId],
    );
    if (bundleRows.isNotEmpty) {
      otherCount += (bundleRows.first['cnt'] as num?)?.toInt() ?? 0;
    }

    for (final table in ['stock_transfers', 'stock_adjustments']) {
      final whereClause = table == 'stock_adjustments'
          ? "items_json LIKE ? AND ref_no NOT LIKE 'ADJ-EDIT-%'"
          : 'items_json LIKE ?';
      final tRows = await db.query(
        table,
        columns: ['items_json'],
        where: whereClause,
        whereArgs: ['%$productId%'],
      );
      for (final row in tRows) {
        try {
          final decoded = jsonDecode(row['items_json']?.toString() ?? '[]');
          if (decoded is List &&
              decoded.any((it) =>
                  it is Map &&
                  (it['product_id'] as num?)?.toInt() == productId)) {
            otherCount++;
          }
        } catch (_) {}
      }
    }

    return {
      'hasTransactions': (salesCount + purchasesCount + otherCount) > 0,
      'salesCount': salesCount,
      'purchasesCount': purchasesCount,
      'otherCount': otherCount,
    };
  }

  Future<int> deleteProduct(int id,
      {bool force = false, String? reason}) async {
    requirePermission('product.delete');
    final oldRows = await db.query(
      'products',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (oldRows.isEmpty) return 0;

    if (!force) {
      final usage = await checkProductTransactionUsage(id);
      if (usage['hasTransactions'] == true) {
        throw StateError(
            'Cannot delete product ID $id because it has linked transactions (${usage['salesCount']} sales, ${usage['purchasesCount']} purchases).');
      }
      final manageStock = (oldRows.first['manage_stock'] as int? ?? 1) != 0;
      final stockQty =
          (oldRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      if (manageStock && stockQty > 0.0001) {
        final name = (oldRows.first['name'] as String?) ?? 'Product #$id';
        throw StateError(
          'Cannot delete "$name" while it still has on-hand stock (${stockQty % 1 == 0 ? stockQty.toInt() : stockQty.toStringAsFixed(2)}). '
          'Adjust or transfer stock to 0 first.',
        );
      }
    }

    final res = await db.transaction((txn) async {
      await txn.delete('product_locations',
          where: 'product_id = ?', whereArgs: [id]);
      await txn.delete('product_bundles',
          where: 'parent_product_id = ?', whereArgs: [id]);
      return await softDeleteRow(txn, 'products', id, reason: reason);
    });
    await recordActivity(
      action: 'deleted',
      entityType: 'product',
      entityId: id,
      oldValues: {
        'name': oldRows.first['name'],
        'sku': oldRows.first['sku'],
      },
    );
    return res;
  }

  Future<List<Product>> getLowStockProducts() async {
    final rows = await db.query('products',
        where:
            'deleted_at IS NULL AND COALESCE(manage_stock, 1) != 0 AND stock_quantity <= alert_quantity',
        orderBy: 'stock_quantity ASC');
    return rows.map((e) => Product.fromMap(e)).toList();
  }

  // Categories & Brands
  Future<List<Category>> getCategories() async {
    final rows = await db.query('categories', orderBy: 'name ASC');
    return rows.map((e) => Category.fromMap(e)).toList();
  }

  Future<int> addCategory(Category cat) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    return await db.insert('categories', cat.toMap());
  }

  Future<int> insertCategory(Category cat) => addCategory(cat);

  Future<int> updateCategory(Category cat) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    if (cat.id == null) return 0;
    return await db.update('categories', cat.toMap(),
        where: 'id = ?', whereArgs: [cat.id]);
  }

  Future<int> deleteCategory(int id) async {
    requirePermission('product.delete', anyOf: const ['product.edit']);
    return await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Brand>> getBrands() async {
    final rows = await db.query('brands', orderBy: 'name ASC');
    return rows.map((e) => Brand.fromMap(e)).toList();
  }

  Future<int> addBrand(Brand brand) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    return await db.insert('brands', brand.toMap());
  }

  Future<int> insertBrand(Brand brand) => addBrand(brand);

  Future<int> updateBrand(Brand brand) async {
    requirePermission('product.edit', anyOf: const ['product.create']);
    if (brand.id == null) return 0;
    return await db.update('brands', brand.toMap(),
        where: 'id = ?', whereArgs: [brand.id]);
  }

  Future<int> deleteBrand(int id) async {
    requirePermission('product.delete', anyOf: const ['product.edit']);
    return await db.delete('brands', where: 'id = ?', whereArgs: [id]);
  }

  /// Returns chronological stock movement ledger (Purchases, Sales, Returns, Adjustments, Transfers) for a product.
  Future<List<Map<String, dynamic>>> getProductStockHistory(
      int productId) async {
    final entries = <Map<String, dynamic>>[];

    try {
      final saleRows = await db.rawQuery('''
        SELECT si.quantity, COALESCE(si.bonus_quantity, 0) as bonus_quantity,
               si.unit_multiplier, si.unit_price, si.batch_number,
               s.invoice_no, s.customer_name, s.created_at, s.sale_status
        FROM sale_items si
        JOIN sales s ON s.id = si.sale_id
        WHERE si.product_id = ? AND s.deleted_at IS NULL AND s.sale_status = 'final'
        ORDER BY s.created_at DESC
        LIMIT 100
      ''', [productId]);
      for (final r in saleRows) {
        final q = (r['quantity'] as num?)?.toDouble() ?? 0.0;
        final bonus = (r['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
        final mult = (r['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
        entries.add({
          'type': 'Sale',
          'refNo': r['invoice_no'] ?? '',
          'party': r['customer_name'] ?? 'Walk-in Customer',
          'qtyChange': -((q + bonus) * mult),
          'unitPrice': (r['unit_price'] as num?)?.toDouble() ?? 0.0,
          'batch': r['batch_number'] ?? '',
          'date': r['created_at']?.toString() ?? '',
        });
      }
    } catch (_) {}

    try {
      final srRows = await db.rawQuery('''
        SELECT sri.quantity, sri.unit_multiplier, sri.unit_price, sri.batch_number,
               sr.ref_no, sr.customer_name, sr.date
        FROM sale_return_items sri
        JOIN sale_returns sr ON sr.id = sri.return_id
        WHERE sri.product_id = ?
          AND COALESCE(sri.is_damaged, 0) = 0
          AND COALESCE(sri.destination, 'active') != 'damaged'
        ORDER BY sr.date DESC
        LIMIT 50
      ''', [productId]);
      for (final r in srRows) {
        final q = (r['quantity'] as num?)?.toDouble() ?? 0.0;
        final mult = (r['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
        entries.add({
          'type': 'Sale Return',
          'refNo': r['ref_no'] ?? '',
          'party': r['customer_name'] ?? '',
          'qtyChange': q * mult,
          'unitPrice': (r['unit_price'] as num?)?.toDouble() ?? 0.0,
          'batch': r['batch_number'] ?? '',
          'date': r['date']?.toString() ?? '',
        });
      }
    } catch (_) {}

    try {
      final purchaseRows = await db.query(
        'purchases',
        where:
            "deleted_at IS NULL AND LOWER(COALESCE(status, '')) IN ('received', 'partial') AND COALESCE(is_purchase_order, 0) = 0 AND items_json LIKE ?",
        whereArgs: ['%$productId%'],
        orderBy: 'created_at DESC',
      );
      for (final p in purchaseRows) {
        final rawJson = p['items_json']?.toString() ?? '[]';
        final decoded = jsonDecode(rawJson);
        if (decoded is List) {
          for (final it in decoded) {
            if (it is Map && (it['product_id'] as num?)?.toInt() == productId) {
              final q = (it['quantity'] as num?)?.toDouble() ?? 0.0;
              final bonus = (it['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
              final mult = (it['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
              final safeMult = mult > 0 ? mult : 1.0;
              entries.add({
                'type': 'Purchase',
                'refNo': p['ref_no'] ?? '',
                'party': p['supplier_name'] ?? '',
                'qtyChange': (q + bonus) * safeMult,
                'unitPrice': (it['purchase_price'] as num?)?.toDouble() ??
                    (it['unit_cost'] as num?)?.toDouble() ??
                    0.0,
                'batch':
                    (it['batch_number'] ?? it['lot_number'] ?? '').toString(),
                'date': p['created_at']?.toString() ?? '',
              });
            }
          }
        }
      }
    } catch (_) {}

    try {
      final prRows = await db.rawQuery('''
        SELECT pri.quantity, COALESCE(pri.unit_multiplier, 1.0) as unit_multiplier,
               pri.unit_price, pri.batch_number,
               pr.ref_no, pr.supplier_name, pr.date
        FROM purchase_return_items pri
        JOIN purchase_returns pr ON pr.id = pri.return_id
        WHERE pri.product_id = ?
        ORDER BY pr.date DESC
        LIMIT 50
      ''', [productId]);
      for (final r in prRows) {
        final q = (r['quantity'] as num?)?.toDouble() ?? 0.0;
        final mult = (r['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
        final baseQ = q * (mult > 0 ? mult : 1.0);
        entries.add({
          'type': 'Purchase Return',
          'refNo': r['ref_no'] ?? '',
          'party': r['supplier_name'] ?? '',
          'qtyChange': -baseQ,
          'unitPrice': (r['unit_price'] as num?)?.toDouble() ?? 0.0,
          'batch': r['batch_number'] ?? '',
          'date': r['date']?.toString() ?? '',
        });
      }
    } catch (_) {}

    try {
      final adjRows = await db.query(
        'stock_adjustments',
        where: 'items_json LIKE ?',
        whereArgs: ['%$productId%'],
        orderBy: 'date DESC',
      );
      for (final a in adjRows) {
        final rawJson = a['items_json']?.toString() ?? '[]';
        final decoded = jsonDecode(rawJson);
        if (decoded is List) {
          final adjTypeRaw =
              (a['adjustment_type']?.toString() ?? 'normal').toLowerCase();
          final isIncrease =
              adjTypeRaw == 'increase' || adjTypeRaw == 'addition';
          for (final it in decoded) {
            if (it is Map && (it['product_id'] as num?)?.toInt() == productId) {
              final q = (it['quantity'] as num?)?.toDouble() ?? 0.0;
              final dir =
                  it['direction']?.toString() ?? (isIncrease ? 'in' : 'out');
              entries.add({
                'type':
                    'Stock Adjustment (${a['adjustment_type'] ?? 'normal'})',
                'refNo': a['ref_no'] ?? '',
                'party': a['location_name'] ?? '',
                'qtyChange': dir == 'in' ? q.abs() : -q.abs(),
                'unitPrice': (it['unit_cost'] as num?)?.toDouble() ?? 0.0,
                'batch': '',
                'date': a['date']?.toString() ?? '',
              });
            }
          }
        }
      }
    } catch (_) {}

    try {
      final trRows = await db.query(
        'stock_transfers',
        where: "status IN ('in_transit', 'completed') AND items_json LIKE ?",
        whereArgs: ['%$productId%'],
        orderBy: 'date DESC',
      );
      for (final t in trRows) {
        final rawJson = t['items_json']?.toString() ?? '[]';
        final decoded = jsonDecode(rawJson);
        final trStatus = (t['status']?.toString() ?? 'completed').toLowerCase();
        if (decoded is List) {
          for (final it in decoded) {
            if (it is Map && (it['product_id'] as num?)?.toInt() == productId) {
              final q = ((it['quantity'] as num?)?.toDouble() ?? 0.0).abs();
              final unitCost = (it['unit_price'] as num?)?.toDouble() ?? 0.0;
              entries.add({
                'type': 'Transfer Out (${t['from_location_name']})',
                'refNo': t['ref_no'] ?? '',
                'party': 'To ${t['to_location_name']} ($trStatus)',
                'qtyChange': -q,
                'unitPrice': unitCost,
                'batch': '',
                'date': t['date']?.toString() ?? '',
              });
              if (trStatus == 'completed') {
                entries.add({
                  'type': 'Transfer In (${t['to_location_name']})',
                  'refNo': t['ref_no'] ?? '',
                  'party': 'From ${t['from_location_name']}',
                  'qtyChange': q,
                  'unitPrice': unitCost,
                  'batch': '',
                  'date': t['date']?.toString() ?? '',
                });
              }
            }
          }
        }
      }
    } catch (_) {}

    entries.sort((a, b) =>
        (b['date']?.toString() ?? '').compareTo(a['date']?.toString() ?? ''));
    return entries;
  }

  /// Bulk updates selling and/or purchase prices by percentage or fixed amount.
  Future<int> bulkUpdateProductPrices({
    int? categoryId,
    int? brandId,
    required String mode, // 'percent' or 'fixed'
    required double sellingDelta,
    double purchaseDelta = 0.0,
    bool updatePurchasePrice = false,
  }) async {
    requirePermission('product.edit');
    if (updatePurchasePrice) {
      requirePermission('report.view_cost_price');
    }
    final whereParts = <String>['deleted_at IS NULL'];
    final whereArgs = <dynamic>[];
    if (categoryId != null) {
      whereParts.add('category_id = ?');
      whereArgs.add(categoryId);
    }
    if (brandId != null) {
      whereParts.add('brand_id = ?');
      whereArgs.add(brandId);
    }
    final whereClause = whereParts.join(' AND ');

    int updated = 0;
    final updatedProductIds = <int>[];
    await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        columns: ['id', 'purchase_price', 'selling_price'],
        where: whereClause,
        whereArgs: whereArgs.isEmpty ? null : whereArgs,
      );
      for (final r in rows) {
        final id = (r['id'] as num?)?.toInt();
        if (id == null) continue;
        final oldPurchase = (r['purchase_price'] as num?)?.toDouble() ?? 0.0;
        final oldSelling = (r['selling_price'] as num?)?.toDouble() ?? 0.0;

        double newPurchase = oldPurchase;
        if (updatePurchasePrice) {
          newPurchase = mode == 'percent'
              ? oldPurchase * (1 + purchaseDelta / 100.0)
              : oldPurchase + purchaseDelta;
          if (newPurchase < 0) newPurchase = 0.0;
        }

        double newSelling = mode == 'percent'
            ? oldSelling * (1 + sellingDelta / 100.0)
            : oldSelling + sellingDelta;
        if (newSelling < 0) newSelling = 0.0;

        await txn.update(
          'products',
          {
            'purchase_price': double.parse(newPurchase.toStringAsFixed(2)),
            'selling_price': double.parse(newSelling.toStringAsFixed(2)),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        updatedProductIds.add(id);

        // Also update child variations so variable products stay consistent
        final varRows = await txn.query(
          'variations',
          columns: ['id', 'purchase_price', 'selling_price'],
          where: 'product_id = ?',
          whereArgs: [id],
        );
        for (final vr in varRows) {
          final vId = (vr['id'] as num?)?.toInt();
          if (vId == null) continue;
          final vOldPurchase =
              (vr['purchase_price'] as num?)?.toDouble() ?? 0.0;
          final vOldSelling = (vr['selling_price'] as num?)?.toDouble() ?? 0.0;
          double vNewPurchase = vOldPurchase;
          if (updatePurchasePrice) {
            vNewPurchase = mode == 'percent'
                ? vOldPurchase * (1 + purchaseDelta / 100.0)
                : vOldPurchase + purchaseDelta;
            if (vNewPurchase < 0) vNewPurchase = 0.0;
          }
          double vNewSelling = mode == 'percent'
              ? vOldSelling * (1 + sellingDelta / 100.0)
              : vOldSelling + sellingDelta;
          if (vNewSelling < 0) vNewSelling = 0.0;
          await txn.update(
            'variations',
            {
              'purchase_price': double.parse(vNewPurchase.toStringAsFixed(2)),
              'selling_price': double.parse(vNewSelling.toStringAsFixed(2)),
            },
            where: 'id = ?',
            whereArgs: [vId],
          );
        }

        updated++;
      }
      await queueProductSnapshotsInTxn(txn, updatedProductIds);
    });
    if (updatedProductIds.isNotEmpty) {
      notifySyncAndRealtime(source: 'bulk_price_update');
    }

    await recordActivity(
      action: 'bulk_price_update',
      entityType: 'product',
      newValues: {
        'updatedCount': updated,
        'mode': mode,
        'sellingDelta': sellingDelta,
        'purchaseDelta': purchaseDelta,
        'categoryId': categoryId,
        'brandId': brandId,
      },
    );
    return updated;
  }
}
