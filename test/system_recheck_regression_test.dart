import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/screens/finance/cheque_management_screen.dart';
import 'package:desktop_starter/screens/pos/pos_terminal_screen.dart';
import 'package:desktop_starter/screens/settings/settings_screen.dart';
import 'package:desktop_starter/screens/users/user_management_screen.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/localization_service.dart';
import 'package:desktop_starter/services/qulop_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/widgets/app_toast.dart';
import 'package:desktop_starter/widgets/smart_app_bar.dart';
import 'package:desktop_starter/widgets/universal_print_preview_dialog.dart';

void main() {
  late Directory tempDir;
  late DatabaseService db;

  setUpAll(() {
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() async {
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    AuthService.resetSecurityStateForTest();
    tempDir = Directory.systemTemp.createTempSync('smartpos_recheck_');
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    PosLocalization.setActiveSettings(null);
    await db.db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'PosLocalization.setActiveSettings during child initState does not throw markNeedsBuild during build',
      (tester) async {
    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    final settings = BusinessSettings(
      businessName: 'Build Safety Test',
      primaryLanguage: 'en',
    );
    final userNotifier = ValueNotifier<User?>(null);
    addTearDown(userNotifier.dispose);

    await tester.pumpWidget(
      ValueListenableBuilder<BusinessSettings?>(
        valueListenable: PosLocalization.settingsNotifier,
        builder: (context, active, _) {
          return MaterialApp(
            home: ValueListenableBuilder<User?>(
              valueListenable: userNotifier,
              builder: (context, user, _) {
                if (user == null) {
                  return const Scaffold(body: Text('Logged out'));
                }
                return _ChildCallingSetActiveSettings(settings: settings);
              },
            ),
          );
        },
      ),
    );

    userNotifier.value = User(
      id: 1,
      name: 'Admin',
      username: 'admin',
      password: '',
      role: 'Admin',
      canAccessSettings: true,
      canManageUsers: true,
    );
    await tester.pumpAndSettle();

    FlutterError.onError = prevOnError;
    expect(errors, isEmpty);
  });

  testWidgets(
      'ThemeService light and dark themes render horizontal SingleChildScrollView without Scrollbar ScrollPosition error',
      (tester) async {
    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    for (final theme in [ThemeService.lightTheme, ThemeService.darkTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: 2000, height: 100),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(errors, isEmpty);
  });

  testWidgets(
      'SettingsScreen enforces authorization and renders tabs without overflow at 1024x720',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    final settings = BusinessSettings(
      businessName: 'Settings QA Store',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    // 1. Cashier without settings permission sees Access Denied
    AuthService.currentUserNotifier.value = User(
      id: 2,
      name: 'Cashier',
      username: 'cashier1',
      password: '',
      role: 'Cashier',
      canAccessSettings: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: SettingsScreen(
          settings: settings,
          onSettingsUpdated: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Access Denied'), findsOneWidget);

    // 2. Admin can open SettingsScreen and switch tabs with zero errors
    AuthService.currentUserNotifier.value = User(
      id: 1,
      name: 'Admin',
      username: 'admin',
      password: '',
      role: 'Admin',
      canAccessSettings: true,
      canManageUsers: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: SettingsScreen(
          settings: settings,
          onSettingsUpdated: (_) {},
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    // Switch to Tax Rates tab if visible
    final taxTab = find.textContaining('Tax Rates');
    if (taxTab.evaluate().isNotEmpty) {
      await tester.ensureVisible(taxTab.first);
      await tester.tap(taxTab.first);
      await tester.pumpAndSettle();
    }

    FlutterError.onError = prevOnError;
    expect(errors, isEmpty);
  });

  testWidgets(
      'UserManagementScreen role permissions and ChequeManagementScreen render without ListTile/DecoratedBox errors',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    AuthService.currentUserNotifier.value = User(
      id: 1,
      name: 'Admin',
      username: 'admin',
      password: '',
      role: 'Admin',
      canAccessSettings: true,
      canManageUsers: true,
    );

    final settings = BusinessSettings(
      businessName: 'RBAC QA Store',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: UserManagementScreen(settings: settings),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    // Switch to Roles & Permissions tab and open Edit Role dialog
    final rolesTab = find.textContaining('Roles');
    if (rolesTab.evaluate().isNotEmpty) {
      await tester.tap(rolesTab.first);
      await tester.pumpAndSettle();
    }

    final editButtons = find.byIcon(Icons.edit_outlined);
    if (editButtons.evaluate().isNotEmpty) {
      await tester.tap(editButtons.first);
      await tester.pumpAndSettle();
    }

    // Also pump ChequeManagementScreen
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: ChequeManagementScreen(settings: settings),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    FlutterError.onError = prevOnError;
    expect(errors, isEmpty);
  });

  testWidgets(
      'AppToast.of renders notifications at top-right and closes when X is tapped',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  AppToast.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Cash Register opened with Rs 50000.00'),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                },
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    final msgFinder = find.text('Cash Register opened with Rs 50000.00');
    expect(msgFinder, findsOneWidget);

    final pos = tester.getTopRight(msgFinder);
    expect(pos.dx, greaterThan(800));
    expect(pos.dy, lessThan(120));

    final closeFinder = find.byIcon(Icons.close);
    expect(closeFinder, findsOneWidget);
    await tester.tap(closeFinder);
    await tester.pumpAndSettle();

    expect(msgFinder, findsNothing);
  });

  testWidgets(
      'PosTerminalScreen always selects Walk-in Customer by default even when other customers exist',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      await db.addContact(
        Contact(
          type: 'customer',
          name: 'Ijaz Ahmed',
          phone: '03475845483',
        ),
      );
    });

    final settings = BusinessSettings(
      businessName: 'Walk-in Default Test',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(settings: settings),
          ),
        ),
      ),
    );

    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      if (find.text('Walk-in Customer').evaluate().isNotEmpty) {
        break;
      }
    }

    expect(find.text('Walk-in Customer'), findsWidgets);
    expect(find.text('Ijaz Ahmed'), findsNothing);
  });

  testWidgets(
      'UniversalPrintPreviewDialog renders readable preview text when only htmlContent is provided (Demand Sheet)',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = BusinessSettings(
      businessName: 'Alhamdullilah Solar Agency',
      currencySymbol: 'Rs',
      isConfigured: true,
    );
    final html = PrintService.generateDemandReorderSheetHtml(
      settings: settings,
      products: [
        Product(
          name: 'Logni Himo10x A Grade 750W',
          sku: 'PRD-5763',
          barcode: 'PRD-2026',
          purchasePrice: 20000,
          sellingPrice: 22500,
          stockQuantity: 0,
          alertQuantity: 5,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UniversalPrintPreviewDialog(
            title: 'Stock Reorder & Demand Sheet',
            htmlContent: html,
            defaultPaperSize: 'a4',
            settings: settings,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Logni Himo10x A Grade 750W'), findsOneWidget);
    expect(find.textContaining('PRD-5763'), findsOneWidget);
  });

  testWidgets(
      'SmartAppBar inventory alerts dialog opens cleanly when low-stock and expiring items exist',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    await tester.runAsync(() async {
      final soon = DateTime.now().add(const Duration(days: 20));
      final expStr =
          '${soon.year}-${soon.month.toString().padLeft(2, '0')}-${soon.day.toString().padLeft(2, '0')}';
      await db.addProduct(
        Product(
          name: 'Low Stock Widget',
          sku: 'LS-100',
          barcode: 'LS-100',
          purchasePrice: 50,
          sellingPrice: 80,
          stockQuantity: 1,
          alertQuantity: 5,
        ),
      );
      await db.addProduct(
        Product(
          name: 'Expiring Tablet',
          sku: 'EXP-200',
          barcode: 'EXP-200',
          purchasePrice: 100,
          sellingPrice: 150,
          stockQuantity: 10,
          alertQuantity: 2,
          expiryDate: expStr,
        ),
      );
    });

    final settings = BusinessSettings(
      businessName: 'Alert Bell Test',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: SmartAppBar(
            onOpenPos: () {},
            onOpenRegisterDetails: () {},
            onToggleSidebar: () {},
            settings: settings,
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.notifications_active_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Low Stock Widget'), findsOneWidget);
    expect(find.text('Expiring Tablet'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(errors, isEmpty);
  });

  test(
      'settlePurchasePayment rejects zero-advance ordered PO and deletePurchase restores cleared cheque alongside cash',
      () async {
    final supId = await db.addContact(
      Contact(
        type: 'supplier',
        name: 'Solar Supplier',
        phone: '03001112233',
        balance: 0.0,
      ),
    );
    final bankId = await db.addPaymentAccount(
      PaymentAccount(
        name: 'HBL Business',
        accountNumber: '1234',
        accountType: 'bank',
        openingBalance: 10000.0,
        currentBalance: 10000.0,
      ),
    );
    final cashId = await db.addPaymentAccount(
      PaymentAccount(
        name: 'Petty Cash Safe',
        accountNumber: 'C-01',
        accountType: 'cash',
        openingBalance: 5000.0,
        currentBalance: 5000.0,
      ),
    );
    final prodId = await db.addProduct(
      Product(
        name: 'Solar Cable',
        sku: 'CAB-10',
        barcode: 'CAB-10',
        purchasePrice: 100,
        sellingPrice: 140,
        stockQuantity: 10,
      ),
    );

    final orderedId = await db.createPurchase(
      purchase: Purchase(
        refNo: 'PO-ADV-01',
        supplierId: supId,
        supplierName: 'Solar Supplier',
        totalAmount: 500.0,
        paidAmount: 0.0,
        status: 'ordered',
        paymentStatus: 'due',
        createdAt: '2026-12-03 08:00:00',
        purchaseDate: '2026-12-03 08:00:00',
        paymentMethod: 'cash',
      ),
      items: [
        {
          'product_id': prodId,
          'product_name': 'Solar Cable',
          'quantity': 5.0,
          'purchase_price': 100.0,
        }
      ],
    );

    // Must throw when supplier has zero advance balance
    await expectLater(
      () => db.settlePurchasePayment(
        purchaseId: orderedId,
        amountPaid: 500.0,
        paymentMethod: 'advance',
      ),
      throwsA(isA<StateError>()),
    );
    expect((await db.getContactById(supId))!.balance, closeTo(0.0, 0.01));

    // Create received purchase with 200 cash + 300 cleared cheque
    final purId = await db.createPurchase(
      purchase: Purchase(
        refNo: 'PUR-MIX-02',
        supplierId: supId,
        supplierName: 'Solar Supplier',
        totalAmount: 500.0,
        paidAmount: 200.0,
        status: 'received',
        paymentStatus: 'partial',
        createdAt: '2026-12-03 09:00:00',
        purchaseDate: '2026-12-03 09:00:00',
        paymentMethod: 'cash',
        paymentAccountId: cashId,
      ),
      items: [
        {
          'product_id': prodId,
          'product_name': 'Solar Cable',
          'quantity': 5.0,
          'purchase_price': 100.0,
        }
      ],
    );
    await db.settlePurchasePayment(
      purchaseId: purId,
      amountPaid: 300.0,
      paymentMethod: 'cheque',
      paymentAccountId: bankId,
      chequeNumber: 'CHQ-900',
      bankName: 'HBL Business',
    );
    final purTxns = await db.getPurchasePaymentTransactions(purId);
    final chqTxn = purTxns.firstWhere((t) => t.paymentMethod == 'cheque');
    await db.updateChequeStatus(
      transactionId: chqTxn.id!,
      newStatus: 'cleared',
    );

    expect(
        (await db.getPaymentAccounts())
            .firstWhere((a) => a.id == cashId)
            .currentBalance,
        closeTo(4800.0, 0.01));
    expect(
        (await db.getPaymentAccounts())
            .firstWhere((a) => a.id == bankId)
            .currentBalance,
        closeTo(9700.0, 0.01));

    await db.deletePurchase(purId);

    // Both cash AND cleared cheque balances must be restored
    expect(
        (await db.getPaymentAccounts())
            .firstWhere((a) => a.id == cashId)
            .currentBalance,
        closeTo(5000.0, 0.01));
    expect(
        (await db.getPaymentAccounts())
            .firstWhere((a) => a.id == bankId)
            .currentBalance,
        closeTo(10000.0, 0.01));
    expect((await db.getContactById(supId))!.balance, closeTo(0.0, 0.01));
  });

  test(
      'getContactLedger reconciles supplier debit_note purchase returns, refunds, and same-day endDate',
      () async {
    final supId = await db.addContact(
      Contact(
        type: 'supplier',
        name: 'Ledger Vendor',
        phone: '03009998877',
        balance: 0.0,
      ),
    );
    final prodId = await db.addProduct(
      Product(
        name: 'Breaker 32A',
        sku: 'BRK-32',
        barcode: 'BRK-32',
        purchasePrice: 200,
        sellingPrice: 280,
        stockQuantity: 10,
      ),
    );
    await db.addPaymentAccount(
      PaymentAccount(
        name: 'Bank Ops',
        accountNumber: '999',
        accountType: 'bank',
        openingBalance: 10000.0,
        currentBalance: 10000.0,
      ),
    );

    await db.createPurchase(
      purchase: Purchase(
        refNo: 'PUR-LED-1',
        supplierId: supId,
        supplierName: 'Ledger Vendor',
        totalAmount: 1000.0,
        paidAmount: 0.0,
        status: 'received',
        paymentStatus: 'due',
        createdAt: '2026-12-03T14:00:00',
        purchaseDate: '2026-12-03T14:00:00',
        paymentMethod: 'cash',
      ),
      items: [
        {
          'product_id': prodId,
          'product_name': 'Breaker 32A',
          'quantity': 5.0,
          'purchase_price': 200.0,
        }
      ],
    );

    await db.addPurchaseReturn(
      PurchaseReturn(
        returnNo: 'PRET-1',
        purchaseRef: 'PUR-LED-1',
        supplierId: supId,
        supplierName: 'Ledger Vendor',
        totalAmount: 400.0,
        refundAmount: 400.0,
        refundMethod: 'debit_note',
        date: '2026-12-03T15:30:00',
        items: [
          PurchaseReturnItem(
            returnId: 0,
            productId: prodId,
            productName: 'Breaker 32A',
            quantity: 2.0,
            unitPrice: 200.0,
            subtotal: 400.0,
          ),
        ],
      ),
    );

    // Date-only endDate at midnight must include afternoon entries on 2026-12-03
    final ledger = await db.getContactLedger(
      contactId: supId,
      contactType: 'supplier',
      endDate: DateTime(2026, 12, 3),
    );
    final entries = ledger['entries'] as List<LedgerEntry>;
    expect(entries.length, 2);
    expect((ledger['closingBalance'] as num).toDouble(), closeTo(600.0, 0.01));
    final sup = await db.getContactById(supId);
    expect(sup!.balance, closeTo(600.0, 0.01));
  });

  test(
      'CartNotifier clears sticky taxInclusive on disable and recalculates TaxGroup after loadFromSaved',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final prod = Product(
      id: 1,
      name: 'Panel 550W',
      sku: 'PNL-550',
      barcode: 'PNL-550',
      purchasePrice: 80,
      sellingPrice: 100,
      stockQuantity: 10,
    );
    final notifier = container.read(cartProvider.notifier);
    notifier.addProduct(prod, quantity: 1);
    notifier.setTaxInclusive(true);
    expect(container.read(cartProvider).items.first.taxInclusive, isTrue);

    notifier.setTaxInclusive(false);
    expect(container.read(cartProvider).items.first.taxInclusive, isFalse);

    final rate = TaxRate(id: 1, name: 'GST', amount: 17.0);
    const group = TaxGroup(id: 10, name: 'Standard GST', subTaxIds: [1]);
    notifier.loadFromSaved(
      items: [CartItem(product: prod, quantity: 1, unitPrice: 100)],
      selectedTaxGroup: group,
      availableTaxRates: [rate],
    );
    expect(container.read(cartProvider).orderTax, closeTo(17.0, 0.01));

    notifier.addProduct(prod, quantity: 1);
    expect(container.read(cartProvider).orderTax, closeTo(34.0, 0.01));
  });

  test(
      'QulopService hardware-bound key verifies against both primary HWID and secondary local MAC/HWID signatures',
      () async {
    final hwId = await QulopService.getHardwareId();
    final mac = await QulopService.getDeviceMacAddress();
    expect(hwId, startsWith('HWID-'));

    final hwBoundKey = QulopService.generateHardwareBoundKey(
      clientName: 'Hardware Test Client',
      hardwareId: hwId,
      tierCode: 'LFT',
    );
    final res1 = await QulopService.verifyQulopKey(hwBoundKey);
    expect(res1.isValid, isTrue);

    final macBoundKey = QulopService.generateHardwareBoundKey(
      clientName: 'MAC Fallback Client',
      hardwareId: mac,
      tierCode: 'YRL',
      expiryDate: DateTime.now().add(const Duration(days: 365)),
    );
    final res2 = await QulopService.verifyQulopKey(macBoundKey);
    expect(res2.isValid, isTrue);
  });

  test(
      'Ultimate POS parity: cash purchase succeeds even when Cash Drawer is 0 and Payment Account None leaves drawer untouched',
      () async {
    final supId = await db.addContact(
      Contact(
        type: 'supplier',
        name: 'Jinko Distributor',
        phone: '03007778899',
        balance: 0.0,
      ),
    );
    final prodId = await db.addProduct(
      Product(
        name: 'Solar Panel 610W',
        sku: 'SOL-610',
        barcode: 'SOL-610',
        purchasePrice: 20400,
        sellingPrice: 23000,
        stockQuantity: 0,
      ),
    );
    await db.openRegister('Cashier', 50000.0);

    final cashAccBefore = (await db.getPaymentAccounts())
        .firstWhere((a) => a.accountType == 'cash');
    expect(cashAccBefore.currentBalance, closeTo(50000.0, 0.01));

    // 1. Purchase with Payment Account = None (null): succeeds for Rs 1,224,000
    // without touching Cash Drawer (stays Rs 50,000) or Cash Register!
    final purNoneId = await db.createPurchase(
      purchase: Purchase(
        refNo: 'PO-NONE-1224',
        supplierId: supId,
        supplierName: 'Jinko Distributor',
        totalAmount: 1224000.0,
        paidAmount: 1224000.0,
        status: 'received',
        paymentStatus: 'paid',
        createdAt: '2026-12-03 08:30:00',
        purchaseDate: '2026-12-03 08:30:00',
        paymentMethod: 'cash',
        paymentAccountId: null,
      ),
      items: [
        {
          'product_id': prodId,
          'product_name': 'Solar Panel 610W',
          'quantity': 60.0,
          'purchase_price': 20400.0,
        }
      ],
    );
    expect(purNoneId, greaterThan(0));
    final cashAccAfterNone = (await db.getPaymentAccounts())
        .firstWhere((a) => a.id == cashAccBefore.id);
    expect(cashAccAfterNone.currentBalance, closeTo(50000.0, 0.01));
    expect((await db.getActiveRegister())!.totalCashInRegister,
        closeTo(50000.0, 0.01));

    // 2. Purchase explicitly linked to an account with Rs 0/50k ALSO succeeds
    // (does not throw Insufficient Balance) and records ledger debit cleanly.
    final purLinkedId = await db.createPurchase(
      purchase: Purchase(
        refNo: 'PO-OVERDRAFT-1',
        supplierId: supId,
        supplierName: 'Jinko Distributor',
        totalAmount: 1224000.0,
        paidAmount: 1224000.0,
        status: 'received',
        paymentStatus: 'paid',
        createdAt: '2026-12-03 08:35:00',
        purchaseDate: '2026-12-03 08:35:00',
        paymentMethod: 'cash',
        paymentAccountId: cashAccBefore.id,
      ),
      items: [
        {
          'product_id': prodId,
          'product_name': 'Solar Panel 610W',
          'quantity': 60.0,
          'purchase_price': 20400.0,
        }
      ],
    );
    expect(purLinkedId, greaterThan(0));
    final cashAccAfterLinked = (await db.getPaymentAccounts())
        .firstWhere((a) => a.id == cashAccBefore.id);
    expect(cashAccAfterLinked.currentBalance, closeTo(-1174000.0, 0.01));
  });
}

class _ChildCallingSetActiveSettings extends StatefulWidget {
  final BusinessSettings settings;
  const _ChildCallingSetActiveSettings({required this.settings});

  @override
  State<_ChildCallingSetActiveSettings> createState() =>
      _ChildCallingSetActiveSettingsState();
}

class _ChildCallingSetActiveSettingsState
    extends State<_ChildCallingSetActiveSettings> {
  @override
  void initState() {
    super.initState();
    PosLocalization.setActiveSettings(widget.settings);
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Text('Active'));
  }
}
