import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/products/add_product_dialog.dart';
import 'package:desktop_starter/screens/products/components/product_secondary_units_section.dart';
import 'package:desktop_starter/screens/products/units_screen.dart';
import 'package:desktop_starter/screens/purchases/add_purchase_screen.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    addTearDown(() => BaseRepository.enforceAccountBalanceGuard = true);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Product-Wise Units & Hierarchical Secondary Units', () {
    late DatabaseService db;
    late String testDbPath;

    setUp(() async {
      testDbPath =
          '${Directory.systemTemp.path}/test_prod_units_${DateTime.now().microsecondsSinceEpoch}.db';
      db = await DatabaseService.initialize(customPath: testDbPath);
      AuthService.switchUser(
        User(
          id: 1,
          name: 'Admin',
          username: 'admin',
          password: 'x',
          role: 'Superadmin',
        ),
      );
    });

    tearDown(() async {
      AuthService.logout();
      try {
        final f = File(testDbPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    });

    test('1. Seeds exact 20 Base Units and 24 Secondary Units with roles',
        () async {
      final units = await db.getUnits();
      final baseUnits = units.where((u) => u.isBase).toList();
      final secondaryUnits = units.where((u) => u.isSecondary).toList();

      for (final preset in UnitCatalogPresets.baseUnits) {
        expect(
          baseUnits.any(
            (u) =>
                u.actualName == preset.actualName &&
                u.shortName == preset.shortName &&
                u.baseUnitMultiplier == 1.0,
          ),
          isTrue,
          reason: 'Missing base unit ${preset.displayLabel}',
        );
      }

      for (final preset in UnitCatalogPresets.secondaryUnits) {
        expect(
          secondaryUnits.any(
            (u) =>
                u.actualName == preset.actualName &&
                u.shortName == preset.shortName,
          ),
          isTrue,
          reason: 'Missing secondary unit ${preset.displayLabel}',
        );
      }
    });

    test(
        '2. Different products keep independent Pack counts (Biscuit 24 Pc vs Chocolate 36 Pc)',
        () async {
      final biscuit = Product(
        name: 'Marie Biscuit',
        sku: 'BISC-01',
        barcode: 'BISC-01',
        unit: 'Piece (Pc)',
        purchasePrice: 15.0,
        sellingPrice: 20.0,
        stockQuantity: 240.0,
        secondaryUnitsJson: ProductSecondaryUnit.encodeList(const [
          ProductSecondaryUnit(
            unitName: 'Pack',
            shortName: 'Pkt',
            quantityPerParent: 24,
          ),
        ]),
      );

      final chocolate = Product(
        name: 'Dairy Milk',
        sku: 'CHOC-01',
        barcode: 'CHOC-01',
        unit: 'Piece (Pc)',
        purchasePrice: 40.0,
        sellingPrice: 50.0,
        stockQuantity: 360.0,
        secondaryUnitsJson: ProductSecondaryUnit.encodeList(const [
          ProductSecondaryUnit(
            unitName: 'Pack',
            shortName: 'Pkt',
            quantityPerParent: 36,
          ),
        ]),
      );

      final biscId = await db.insertProduct(biscuit);
      final chocId = await db.insertProduct(chocolate);

      final loaded = await db.getProducts();
      final dbBisc = loaded.firstWhere((p) => p.id == biscId);
      final dbChoc = loaded.firstWhere((p) => p.id == chocId);

      final biscUnits = await db.getConversionUnitsForProduct(dbBisc);
      final chocUnits = await db.getConversionUnitsForProduct(dbChoc);

      expect(biscUnits.length, 2);
      expect(biscUnits[0].baseUnitMultiplier, 1.0);
      expect(biscUnits[1].shortName, 'Pkt');
      expect(biscUnits[1].baseUnitMultiplier, 24.0);

      expect(chocUnits.length, 2);
      expect(chocUnits[0].baseUnitMultiplier, 1.0);
      expect(chocUnits[1].shortName, 'Pkt');
      expect(chocUnits[1].baseUnitMultiplier, 36.0);
    });

    test(
        '3. Hierarchical secondary units (Solar Panel: 1 Pack = 36 Pc, 1 Container = 6 Pack = 216 Pc) work across Purchase & Sale',
        () async {
      const conversions = [
        ProductSecondaryUnit(
          unitName: 'Pack',
          shortName: 'Pkt',
          quantityPerParent: 36,
        ),
        ProductSecondaryUnit(
          unitName: 'Container',
          shortName: 'Cnt',
          quantityPerParent: 6,
          parentUnitName: 'Pack',
        ),
      ];

      expect(conversions[0].resolveBaseMultiplier(conversions), 36.0);
      expect(conversions[1].resolveBaseMultiplier(conversions), 216.0);

      final solarPanel = Product(
        name: 'Longi 585W Solar Panel',
        sku: 'SOLAR-585',
        barcode: 'SOLAR-585',
        unit: 'Piece (Pc)',
        purchasePrice: 20000.0,
        sellingPrice: 23000.0,
        stockQuantity: 0.0,
        secondaryUnit: 'Pack',
        packSize: 36.0,
        secondaryUnitsJson: ProductSecondaryUnit.encodeList(conversions),
      );
      final prodId = await db.insertProduct(solarPanel);
      final savedSolar =
          (await db.getProducts()).firstWhere((p) => p.id == prodId);

      final convUnits = await db.getConversionUnitsForProduct(savedSolar);
      expect(convUnits.length, 3);
      expect(convUnits[0].baseUnitMultiplier, 1.0);
      expect(convUnits[1].actualName, 'Pack (36 Pc)');
      expect(convUnits[1].baseUnitMultiplier, 36.0);
      expect(convUnits[2].actualName, 'Container (6 Pkt = 216 Pc)');
      expect(convUnits[2].baseUnitMultiplier, 216.0);

      // Purchase 1 Container (+216 Pc)
      await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-SOL-01',
          supplierName: 'Solar Importer',
          locationId: 1,
          totalAmount: 4320000.0,
          paidAmount: 4320000.0,
          status: 'received',
          paymentStatus: 'paid',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          {
            'product_id': prodId,
            'product_name': savedSolar.name,
            'sku': savedSolar.sku,
            'quantity': 1.0,
            'bonus_quantity': 0.0,
            'unit_multiplier': 216.0,
            'purchase_price': 4320000.0,
            'unit_cost_before_discount': 4320000.0,
            'discount_percent': 0.0,
            'net_unit_cost': 4320000.0,
            'line_total': 4320000.0,
            'profit_margin': 15.0,
            'selling_price': 23000.0,
          },
        ],
      );

      final afterBuy =
          (await db.getProducts()).firstWhere((p) => p.id == prodId);
      expect(afterBuy.stockQuantity, 216.0);
      expect(afterBuy.purchasePrice, 20000.0);

      // Sell 1 Pack (36 Pc) -> remaining stock = 180 Pc
      final cartItem = CartItem(
        product: afterBuy,
        quantity: 1.0,
        unitPrice: afterBuy.sellingPrice,
      );
      cartItem.changeUnit('Pack (36 Pc)', 36.0);

      await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-SOL-01',
          customerName: 'Walk-in Customer',
          subtotal: cartItem.subtotal,
          discount: 0.0,
          taxAmount: 0.0,
          taxRate: 0.0,
          shipping: 0.0,
          totalAmount: cartItem.subtotal,
          paidAmount: cartItem.subtotal,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [cartItem],
      );

      final afterSale =
          (await db.getProducts()).firstWhere((p) => p.id == prodId);
      expect(afterSale.stockQuantity, 180.0);
    });

    test('4. Cycle protection prevents infinite loop on invalid parent chain',
        () {
      const a = ProductSecondaryUnit(
        unitName: 'UnitA',
        shortName: 'A',
        quantityPerParent: 5,
        parentUnitName: 'UnitB',
      );
      const b = ProductSecondaryUnit(
        unitName: 'UnitB',
        shortName: 'B',
        quantityPerParent: 2,
        parentUnitName: 'UnitA',
      );
      expect(a.resolveBaseMultiplier([a, b]), 10.0);
    });

    testWidgets(
        '5. AddProductDialog and UnitsScreen render Base vs Secondary unit controls cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddProductDialog(onProductSaved: () {}),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('Secondary Units (Product-Wise Packaging & Hierarchy)'),
        findsOneWidget,
      );
      expect(find.text('Add Secondary Unit'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: UnitsScreen(settings: BusinessSettings()),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Base Units ('), findsOneWidget);
      expect(
        find.textContaining('Secondary Units — Product-Wise ('),
        findsOneWidget,
      );
    });

    testWidgets(
        '6. ProductSecondaryUnitsSection exposes Pack (Secondary) when creating Container = 6 Pack = 216 Pc',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      List<ProductSecondaryUnit> units = [
        const ProductSecondaryUnit(
          unitName: 'Pack',
          shortName: 'Pkt',
          quantityPerParent: 36,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ProductSecondaryUnitsSection(
                baseUnitLabel: 'Piece (Pc)',
                dbUnits: const [],
                secondaryUnits: units,
                onChanged: (next) => setState(() => units = next),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Add Secondary Unit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Switch to + Create New Unit and enter Container (Cnt) = 6 based on Pack
      await tester.tap(find.text('+ Create New Unit'));
      await tester.pump();

      await tester.enterText(
        find.widgetWithText(TextField, 'Unit Name (e.g. Container) *'),
        'Container',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Short Code *'),
        'Cnt',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Count / Quantity *'),
        '6',
      );
      await tester.pump();

      // Open Based On Unit dropdown and select Pack (Secondary)
      await tester.tap(find.text('Piece (Pc) (Base Unit)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Pack (Secondary)'), findsOneWidget);
      await tester.tap(find.text('Pack (Secondary)').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.text('Conversion: 1 Container (Cnt) = 6 Pkt (= 216 Pc total)'),
        findsOneWidget,
      );

      await tester.tap(find.text('Add Unit'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();

      expect(units.length, 2);
      expect(units[1].unitName, 'Container');
      expect(units[1].parentUnitName, 'Pack');
      expect(units[1].resolveBaseMultiplier(units), 216.0);
    });

    testWidgets(
        '7. AddPurchaseScreen allows selecting Container (6 Pkt = 216 Pc) and shows base stock total',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final conversions = [
        const ProductSecondaryUnit(
          unitName: 'Pack',
          shortName: 'Pkt',
          quantityPerParent: 36,
        ),
        const ProductSecondaryUnit(
          unitName: 'Container',
          shortName: 'Cnt',
          quantityPerParent: 6,
          parentUnitName: 'Pack',
        ),
      ];
      await tester.runAsync(() async {
        await db.insertProduct(
          Product(
            name: 'Longi Himox10 580watt A Grade',
            sku: 'PRD-2897',
            barcode: 'PRD-2897',
            unit: 'Piece (Pc)',
            purchasePrice: 18000.0,
            sellingPrice: 22500.0,
            stockQuantity: 0.0,
            secondaryUnitsJson: ProductSecondaryUnit.encodeList(conversions),
          ),
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: AddPurchaseScreen(
            settings: BusinessSettings(),
            onPurchaseSaved: () {},
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      final productSearch = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.hintText?.contains('Enter Product name / SKU') ??
                false),
      );
      expect(productSearch, findsOneWidget);
      await tester.enterText(productSearch, 'PRD-2897');
      await tester.pump();
      await tester.tap(find.text('Longi Himox10 580watt A Grade').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Longi Himox10 580watt A Grade'), findsOneWidget);
      expect(find.text('Unit'), findsOneWidget);

      // Select Container unit from below-field Unit selector
      await tester.tap(find.text('Piece (Pc)').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Container (6 Pkt = 216 Pc)'), findsOneWidget);
      await tester.tap(find.text('Container (6 Pkt = 216 Pc)').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Change Qty to 6 Containers -> 6 * 216 = 1296 Pc
      await tester.enterText(
        find.widgetWithText(TextFormField, '1').first,
        '6',
      );
      await tester.pump();

      expect(find.text('= 1,296 Pc'), findsOneWidget);
      expect(find.text('Rs 3,888,000.00'), findsOneWidget);
      expect(find.text('Rs 23,328,000.00'), findsWidgets);
    });

    test(
        '8. UnitCatalogPresets filters secondary unit options by base unit family and suggests conversions',
        () {
      final weightOptions = UnitCatalogPresets.compatibleSecondaryOptionsFor(
        'Gram (g)',
      );
      final weightNames = weightOptions.map((o) => o.actualName).toSet();
      expect(weightNames, contains('Kilogram'));
      expect(weightNames, contains('Metric Ton'));
      expect(weightNames, contains('Pack'));
      expect(weightNames, contains('Bag'));
      expect(weightNames, isNot(contains('Gram')));
      expect(weightNames, isNot(contains('Meter')));
      expect(weightNames, isNot(contains('Liter')));
      expect(weightNames, isNot(contains('Foot')));
      expect(weightNames, isNot(contains('Roll')));
      expect(weightNames, isNot(contains('Coil')));
      expect(weightNames, isNot(contains('Sheet')));

      expect(
        UnitCatalogPresets.suggestedMultiplier('Kilogram', 'Gram (g)'),
        1000.0,
      );
      expect(
        UnitCatalogPresets.suggestedMultiplier('Gram', 'Kilogram (Kg)'),
        0.001,
      );
      expect(
        UnitCatalogPresets.suggestedMultiplier('Liter', 'Milliliter (ml)'),
        1000.0,
      );
      expect(
        UnitCatalogPresets.suggestedMultiplier('Dozen', 'Piece (Pc)'),
        12.0,
      );
      expect(
        UnitCatalogPresets.suggestedMultiplier('Yard', 'Foot (ft)'),
        3.0,
      );

      final lengthOptions = UnitCatalogPresets.compatibleSecondaryOptionsFor(
        'Meter (m)',
      );
      final lengthNames = lengthOptions.map((o) => o.actualName).toSet();
      expect(lengthNames, contains('Foot'));
      expect(lengthNames, contains('Yard'));
      expect(lengthNames, contains('Roll'));
      expect(lengthNames, isNot(contains('Kilogram')));
      expect(lengthNames, isNot(contains('Gram')));
      expect(lengthNames, isNot(contains('Bag')));
    });

    testWidgets(
        '9. ProductSecondaryUnitsSection auto-suggests Kilogram (Kg) = 1000 g for Gram base product',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      List<ProductSecondaryUnit> units = [];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ProductSecondaryUnitsSection(
                baseUnitLabel: 'Gram (g)',
                dbUnits: const [],
                secondaryUnits: units,
                onChanged: (next) => setState(() => units = next),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Add Secondary Unit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.textContaining('Weight (g, Kg, MT)'),
        findsOneWidget,
      );
      expect(find.text('Kilogram (Kg) • Unit'), findsOneWidget);
      expect(find.text('Conversion: 1 Kilogram (Kg) = 1000 g'), findsOneWidget);

      await tester.tap(find.text('Add Unit'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();

      expect(units.length, 1);
      expect(units.first.unitName, 'Kilogram');
      expect(units.first.shortName, 'Kg');
      expect(units.first.resolveBaseMultiplier(units), 1000.0);
      expect(units.first.allowDecimal, isTrue);
    });
  });
}
