import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/screens/pos/pos_terminal_screen.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;
  DatabaseService? activeDb;

  setUpAll(() {
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() {
    AuthService.resetSecurityStateForTest();
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    tempDir = Directory.systemTemp.createTempSync('smartpos_bonus_token_');
    activeDb = null;
  });

  tearDown(() async {
    try {
      await activeDb?.db.close();
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  Future<DatabaseService> openFreshDb(String name) async {
    final dbPath = p.join(tempDir.path, name);
    await DatabaseService.closeOpenInstanceIfPathMatches(dbPath);
    final db = await DatabaseService.initialize(customPath: dbPath);
    activeDb = db;
    return db;
  }

  test('BusinessSettings defaults disable Send Token and enable Bonus System',
      () async {
    final db = await openFreshDb('defaults_v30.db');
    final settings = await db.getBusinessSettings();
    expect(settings.enableCounterTokenQueue, isFalse);
    expect(settings.enableBonusSystem, isTrue);
    expect(settings.enableVoiceSearch, isFalse);

    final prodId = await db.insertProduct(Product(
      name: 'Amoxicillin Strip',
      sku: 'BONUS-AMX-01',
      barcode: 'BONUS-AMX-01',
      purchasePrice: 50,
      sellingPrice: 80,
      stockQuantity: 100,
      bonusMinQty: 10,
      bonusQty: 2,
    ));
    final loaded = await db.getProductById(prodId);
    expect(loaded, isNotNull);
    expect(loaded!.bonusMinQty, 10.0);
    expect(loaded.bonusQty, 2.0);
    expect(loaded.calculateAutoBonus(9), 0.0);
    expect(loaded.calculateAutoBonus(10), 2.0);
    expect(loaded.calculateAutoBonus(25), 4.0);

    await db.updateBusinessSettings(
      settings.copyWith(enableBonusSystem: false, enableVoiceSearch: true),
    );
    final updated = await db.getBusinessSettings();
    expect(updated.enableBonusSystem, isFalse);
    expect(updated.enableCounterTokenQueue, isFalse);
    expect(updated.enableVoiceSearch, isTrue);
  });

  test(
      'CartNotifier auto-applies product bonus, supports manual override, and respects global toggle',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(cartProvider.notifier);

    final promoProduct = Product(
      id: 42,
      name: 'Tea Pack 500g',
      sku: 'TEA-500-BONUS',
      barcode: 'TEA-500-BONUS',
      purchasePrice: 100,
      sellingPrice: 200,
      stockQuantity: 100,
      bonusMinQty: 5,
      bonusQty: 1,
    );

    notifier.addProduct(promoProduct, quantity: 3);
    expect(container.read(cartProvider).items.single.bonusQuantity, 0.0);

    notifier.addProduct(promoProduct, quantity: 2);
    expect(container.read(cartProvider).items.single.quantity, 5.0);
    expect(container.read(cartProvider).items.single.bonusQuantity, 1.0);

    notifier.setQuantity(0, 12);
    expect(container.read(cartProvider).items.single.bonusQuantity, 2.0);

    // Manual override stays preserved on increment until reset
    notifier.updateLineItem(0, unitPrice: 200, bonusQuantity: 4);
    expect(
        container.read(cartProvider).items.single.manualBonusOverride, isTrue);
    expect(container.read(cartProvider).items.single.bonusQuantity, 4.0);

    notifier.incrementQuantity(0);
    expect(container.read(cartProvider).items.single.quantity, 13.0);
    expect(container.read(cartProvider).items.single.bonusQuantity, 4.0);

    // Reset back to product scheme
    notifier.updateLineItem(0, unitPrice: 200, manualBonusOverride: false);
    expect(
        container.read(cartProvider).items.single.manualBonusOverride, isFalse);
    expect(container.read(cartProvider).items.single.bonusQuantity, 2.0);

    // Turning OFF global Bonus System zeros bonus and disables future auto-bonus
    notifier.setBonusSystemEnabled(false);
    expect(container.read(cartProvider).items.single.bonusQuantity, 0.0);

    notifier.setQuantity(0, 15);
    expect(container.read(cartProvider).items.single.bonusQuantity, 0.0);

    // Turning ON re-evaluates bonus scheme for cart lines
    notifier.setBonusSystemEnabled(true);
    expect(container.read(cartProvider).items.single.bonusQuantity, 3.0);
  });

  testWidgets(
      'PosTerminalScreen hides Send Token by default and shows +Bonus badge when enableBonusSystem is true',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late DatabaseService db;
    final prod = Product(
      name: 'Bonus Biscuit Box',
      sku: 'BIS-01',
      barcode: '89600001',
      purchasePrice: 50,
      sellingPrice: 100,
      stockQuantity: 60,
      bonusMinQty: 2,
      bonusQty: 1,
    );
    await tester.runAsync(() async {
      db = await openFreshDb('pos_bonus_enabled_widget.db');
      await db.addProduct(prod);
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(
              settings: BusinessSettings(
                isConfigured: true,
                enableBonusSystem: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pump();

    expect(find.text('Send Token'), findsNothing);

    final container = ProviderScope.containerOf(
        tester.element(find.byType(PosTerminalScreen)));
    container.read(cartProvider.notifier).addProduct(prod, quantity: 2);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.text('+Bonus: 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
      'PosTerminalScreen hides Send Token and +Bonus badge when enableBonusSystem is false',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prod = Product(
      name: 'Bonus Biscuit Box',
      sku: 'BIS-02',
      barcode: '89600002',
      purchasePrice: 50,
      sellingPrice: 100,
      stockQuantity: 60,
      bonusMinQty: 2,
      bonusQty: 1,
    );
    await tester.runAsync(() async {
      final db = await openFreshDb('pos_bonus_disabled_widget.db');
      await db.addProduct(prod);
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(
              settings: BusinessSettings(
                isConfigured: true,
                enableBonusSystem: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pump();

    final container = ProviderScope.containerOf(
        tester.element(find.byType(PosTerminalScreen)));
    container.read(cartProvider.notifier).addProduct(prod, quantity: 2);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.text('Send Token'), findsNothing);
    expect(find.text('+Bonus: 1'), findsNothing);
    expect(find.text('+ Bonus'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
      'PosTerminalScreen supports ArrowUp/ArrowDown item selection and +/-/Delete qty controls plus Voice Search mic button',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final firstProd = Product(
      id: 101,
      name: 'Tea Pack',
      sku: 'NAV-TEA',
      barcode: 'NAV-TEA',
      purchasePrice: 100,
      sellingPrice: 150,
      stockQuantity: 50,
    );
    final secondProd = Product(
      id: 102,
      name: 'Sugar Pack',
      sku: 'NAV-SUGAR',
      barcode: 'NAV-SUGAR',
      purchasePrice: 80,
      sellingPrice: 120,
      stockQuantity: 50,
    );
    await tester.runAsync(() async {
      final db = await openFreshDb('pos_keyboard_nav_widget.db');
      await db.addProduct(firstProd);
      await db.addProduct(secondProd);
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(
              settings: BusinessSettings(
                isConfigured: true,
                autoFocusBarcodeSearch: true,
                enableVoiceSearch: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pump();

    // Voice search mic button should be visible when enableVoiceSearch is true
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
    // Drafts button and Customer F3 badge should be visible
    expect(find.text('Drafts'), findsOneWidget);
    expect(find.text('F3'), findsWidgets);

    // Ctrl+K opens Live Customer Search overlay directly
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Search customer by name or phone...'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
        tester.element(find.byType(PosTerminalScreen)));
    container.read(cartProvider.notifier).addProduct(firstProd, quantity: 1);
    container.read(cartProvider.notifier).addProduct(secondProd, quantity: 1);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();

    // Default target is last item (Sugar Pack); Numpad + increments it
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
    await tester.pump();
    expect(container.read(cartProvider).items[0].quantity, 1.0);
    expect(container.read(cartProvider).items[1].quantity, 2.0);

    // ArrowRight increments and ArrowLeft decrements
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(container.read(cartProvider).items[1].quantity, 3.0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(container.read(cartProvider).items[1].quantity, 2.0);

    // Minus decrements Sugar Pack back to 1
    await tester.sendKeyEvent(LogicalKeyboardKey.minus);
    await tester.pump();
    expect(container.read(cartProvider).items[1].quantity, 1.0);

    // ArrowUp selects first item (Tea Pack); + increments Tea Pack
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
    await tester.pump();
    expect(container.read(cartProvider).items[0].quantity, 2.0);
    expect(container.read(cartProvider).items[1].quantity, 1.0);

    // ArrowDown returns to second item (Sugar Pack); Delete removes it
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(container.read(cartProvider).items.length, 1);
    expect(container.read(cartProvider).items.single.product.sku, 'NAV-TEA');

    // F2 Cash opens Cash Sale Confirmation dialog instead of silent checkout
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pumpAndSettle();
    expect(find.text('Confirm Cash Sale'), findsOneWidget);
    expect(find.text('Confirm & Pay [Enter / F2]'), findsOneWidget);
    await tester.tap(find.text('Cancel [Esc]'));
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).items.length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  test(
      'PrintService embeds uploaded business logo into HTML bills, quotations, and demand sheets',
      () {
    final logoFile = File(p.join(tempDir.path, 'biz_logo.png'));
    logoFile.writeAsBytesSync(const <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, //
      0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, //
      0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, //
      0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, //
      0x42, 0x60, 0x82,
    ]);
    final settings = BusinessSettings(
      businessName: 'Al-Noor Mart',
      logoPath: logoFile.path,
      showLogoOnReceipt: true,
    );
    final sampleSale = Sale(
      invoiceNo: 'INV-LOGO-1',
      customerName: 'Walk-in',
      subtotal: 100,
      totalAmount: 100,
      paidAmount: 100,
      paymentMethod: 'cash',
      paymentStatus: 'paid',
      createdAt: '2026-12-04T09:00:00',
    );
    final demandHtml = PrintService.generateDemandReorderSheetHtml(
      products: [
        Product(
          name: 'Sugar 1kg',
          sku: 'SUG-1',
          barcode: 'SUG-1',
          purchasePrice: 120,
          sellingPrice: 140,
          stockQuantity: 1,
          alertQuantity: 5,
        ),
      ],
      settings: settings,
    );
    final saleHtml = PrintService.generateSaleInvoiceHtml(
      sale: sampleSale,
      settings: settings,
    );
    final a4SaleHtml = PrintService.generateSaleInvoiceHtml(
      sale: sampleSale,
      settings: settings,
      paperSizeOverride: 'a4',
    );
    final quoteHtml = PrintService.generateQuotationHtml(
      quotation: sampleSale,
      settings: settings,
    );

    expect(demandHtml, contains('data:image/png;base64,'));
    expect(saleHtml, contains('data:image/png;base64,'));
    expect(a4SaleHtml, contains('data:image/png;base64,'));
    expect(quoteHtml, contains('data:image/png;base64,'));
  });

  testWidgets(
      'Quick Add Product closes search overlay, validates fields live, selects unit, and adds saved product to cart',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late DatabaseService db;
    await tester.runAsync(() async {
      db = await openFreshDb('pos_quick_add_unit_overlay.db');
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(
              settings: BusinessSettings(
                isConfigured: true,
                autoFocusBarcodeSearch: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pump();

    // Enter unmatched search query so empty-result overlay appears
    final searchField = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.hintText?.contains('Scan barcode / search item') ??
              false),
    );
    await tester.enterText(searchField, 'sdfl');
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.text('No matching products found ("sdfl")'), findsOneWidget);
    expect(find.text('Create & Add "sdfl" to Products'), findsOneWidget);

    // Open Quick Add from the overlay action -> overlay must dismiss cleanly
    await tester.tap(find.text('Create & Add "sdfl" to Products'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();
    expect(find.text('Quick Add Product & Add to Bill'), findsOneWidget);
    expect(find.text('No matching products found ("sdfl")'), findsNothing);

    // Trigger submit with missing Selling Price -> inline error shows
    await tester.tap(find.text('Save & Add to Bill [Enter]'));
    await tester.pump();
    expect(find.text('Selling price is required'), findsOneWidget);

    // Select Unit -> Kilogram (Kg)
    await tester.tap(find.text('Piece (Pc)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kilogram (Kg)').last);
    await tester.pumpAndSettle();

    // Fill Selling Price, Initial Stock, and Qty for Bill inside the dialog
    final dialogFinder = find.byType(AlertDialog);
    final dialogFields =
        find.descendant(of: dialogFinder, matching: find.byType(TextField));
    // Index 0: Product Name, 1: Selling Price, 2: Purchase Cost, 3: Barcode/SKU, 4: Initial Stock, 5: Qty for Bill
    await tester.enterText(dialogFields.at(1), '240');
    await tester.enterText(dialogFields.at(4), '25');
    await tester.enterText(dialogFields.at(5), '2');
    await tester.pump();

    await tester.tap(find.text('Save & Add to Bill [Enter]'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();

    expect(find.text('Quick Add Product & Add to Bill'), findsNothing);

    final container = ProviderScope.containerOf(
        tester.element(find.byType(PosTerminalScreen)));
    final cartItems = container.read(cartProvider).items;
    expect(cartItems.length, 1);
    expect(cartItems.single.product.name, 'sdfl');
    expect(cartItems.single.product.unit, 'Kilogram (Kg)');
    expect(cartItems.single.quantity, 2.0);
    expect(cartItems.single.unitPrice, 240.0);

    late List<Product> savedProducts;
    await tester.runAsync(() async {
      savedProducts = await db.getProducts(search: 'sdfl');
    });
    expect(savedProducts.any((p) => p.name == 'sdfl' && p.stockQuantity == 25),
        isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets(
      'F3 focuses customer search, Esc focuses product search, Enter picks search match, and F2 confirms cash sale',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tea = Product(
      name: 'Tea Pack',
      sku: 'SKU-TEA-9',
      barcode: '99110011',
      purchasePrice: 100,
      sellingPrice: 150,
      stockQuantity: 40,
    );
    await tester.runAsync(() async {
      final db = await openFreshDb('pos_f2_f3_esc_focus.db');
      await db.addProduct(tea);
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(
              settings: BusinessSettings(
                isConfigured: true,
                autoFocusBarcodeSearch: true,
                confirmBeforeCashSale: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await tester.pump();

    final productFieldFinder = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.hintText?.contains('Scan barcode / search item') ??
              false),
    );
    final productFocusNode =
        tester.widget<TextField>(productFieldFinder).focusNode!;
    expect(productFocusNode.hasFocus, isTrue);

    // Hit F3 -> opens Customer Search AND shifts focus into customer search field
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pumpAndSettle();
    expect(find.text('Search customer by name or phone...'), findsOneWidget);
    expect(productFocusNode.hasFocus, isFalse);

    // Hit Escape -> closes Customer Search AND immediately focuses Product Search field
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Search customer by name or phone...'), findsNothing);
    expect(productFocusNode.hasFocus, isTrue);

    final container = ProviderScope.containerOf(
        tester.element(find.byType(PosTerminalScreen)));

    // Type partial name and press Enter without ArrowDown -> picks top match into cart
    await tester.enterText(productFieldFinder, 'Tea');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (container.read(cartProvider).items.isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(container.read(cartProvider).items.length, 1);
    expect(container.read(cartProvider).items.single.product.name, 'Tea Pack');

    // Hit F2 while Product Search has focus -> opens Confirm Cash Sale dialog
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pumpAndSettle();
    expect(find.text('Confirm Cash Sale'), findsOneWidget);
    expect(find.text('Confirm & Pay [Enter / F2]'), findsOneWidget);

    // Hit Escape to cancel Confirm Cash Sale -> returns focus cleanly to Product Search
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Confirm Cash Sale'), findsNothing);
    expect(productFocusNode.hasFocus, isTrue);

    // Hit F2 again -> opens Confirm Cash Sale, then F2 again confirms
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pumpAndSettle();
    expect(find.text('Confirm Cash Sale'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(find.text('Confirm Cash Sale'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });
}
