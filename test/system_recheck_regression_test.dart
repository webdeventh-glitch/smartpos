import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/screens/accounts/payment_accounts_screen.dart';
import 'package:desktop_starter/screens/finance/cheque_management_screen.dart';
import 'package:desktop_starter/screens/pos/my_daily_sales_dialog.dart';
import 'package:desktop_starter/screens/pos/pos_terminal_screen.dart';
import 'package:desktop_starter/screens/products/demand_list_editor_dialog.dart';
import 'package:desktop_starter/screens/products/print_labels_screen.dart';
import 'package:desktop_starter/screens/reports/reports_screen.dart';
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

  testWidgets(
      'Demand Sheet & Price List generate crisp monochrome B&W HTML and UniversalPrintPreviewDialog keeps rows horizontal without entity leaks',
      (tester) async {
    final settings = BusinessSettings(
      businessName: 'Balochistan Solar Agency',
      branchName: 'Main Branch HQ',
      currencySymbol: 'Rs',
      isConfigured: true,
    );
    final items = [
      Product(
        id: 1,
        name: 'Longi Himo10x 750Watt A Grade',
        sku: 'SOL-2175',
        barcode: 'SOL-2175',
        categoryName: 'Solar Panel',
        brandName: 'Longi',
        unit: 'Piece (Pc)',
        purchasePrice: 19000.0,
        sellingPrice: 21850.0,
        stockQuantity: 0.0,
        alertQuantity: 5.0,
      ),
    ];

    final demandHtml = PrintService.generateDemandReorderSheetHtml(
      products: items,
      settings: settings,
    );
    final priceHtml = PrintService.generatePriceListHtml(
      products: items,
      settings: settings,
    );

    // Monochrome B&W print styling checks (crisp light-gray headers, pure black text, no toner-heavy dark headers)
    expect(demandHtml, contains('th { background: #f3f4f6; color: #000;'));
    expect(demandHtml, isNot(contains('th { background: #0f172a')));
    expect(priceHtml, contains('th { background: #f3f4f6; color: #000;'));
    expect(priceHtml, isNot(contains('th { background: #1e293b')));
    expect(PrintService.grayscaleColorMatrix.length, equals(20));

    // Readable text fallback decodes &bull; and keeps each product row horizontal on one line
    final formatted =
        UniversalPrintPreviewDialog.formatHtmlAsReadableText(demandHtml);
    expect(formatted, isNot(contains('&bull;')));
    expect(formatted, contains('• Official Inventory Reorder Demand Sheet'));

    final lines = formatted.split('\n');
    final productRowLine = lines.firstWhere(
      (l) => l.contains('Longi Himo10x 750Watt A Grade'),
      orElse: () => '',
    );
    expect(productRowLine, contains('SOL-2175'));
    expect(productRowLine, contains('Solar Panel'));
    expect(productRowLine, contains('10 Piece (Pc)'));
    expect(productRowLine, contains('Rs 190,000.00'));

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    tester.view.physicalSize = const Size(1000, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UniversalPrintPreviewDialog(
            title: 'Stock Reorder & Demand Sheet',
            htmlContent: demandHtml,
            settings: settings,
            defaultPaperSize: 'a4',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stock Reorder & Demand Sheet'), findsOneWidget);
    expect(
        find.textContaining('Longi Himo10x 750Watt A Grade'), findsOneWidget);
    expect(find.textContaining('&bull;'), findsNothing);
    expect(errors, isEmpty);
  });

  testWidgets(
      'Single-cashier daily & date-range sales filter accurately, attribute cash expenses properly, and restricted cashiers can print own daily sales',
      (tester) async {
    final today = DateTime.now();
    final todayStr =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final yesterday = today.subtract(const Duration(days: 1));
    final yestStr =
        '${yesterday.year.toString().padLeft(4, '0')}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';

    late Map<String, dynamic> amjadToday;
    late Map<String, dynamic> amjadRange;

    await tester.runAsync(() async {
      // Seed finalized sales for Amjad (today & yesterday) and Bilal (today)
      await db.db.insert('sales', {
        'invoice_no': 'INV-AMJ-TODAY-1',
        'customer_name': 'Walk-in Customer',
        'user_name': 'Amjad',
        'total_amount': 5000.0,
        'paid_amount': 5000.0,
        'due_amount': 0.0,
        'payment_method': 'cash',
        'sale_status': 'final',
        'created_at': '$todayStr 10:15:00',
      });
      await db.db.insert('sales', {
        'invoice_no': 'INV-AMJ-TODAY-2',
        'customer_name': 'Tariq Traders',
        'user_name': 'amjad',
        'total_amount': 3000.0,
        'paid_amount': 1000.0,
        'due_amount': 2000.0,
        'payment_method': 'cash',
        'sale_status': 'final',
        'created_at': '$todayStr 14:20:00',
      });
      await db.db.insert('sales', {
        'invoice_no': 'INV-AMJ-YEST-1',
        'customer_name': 'Yesterday Buyer',
        'user_name': 'Amjad',
        'total_amount': 2500.0,
        'paid_amount': 2500.0,
        'due_amount': 0.0,
        'payment_method': 'card',
        'sale_status': 'final',
        'created_at': '$yestStr 16:00:00',
      });
      await db.db.insert('sales', {
        'invoice_no': 'INV-BIL-TODAY-1',
        'customer_name': 'Bilal Buyer',
        'user_name': 'Bilal',
        'total_amount': 9000.0,
        'paid_amount': 9000.0,
        'due_amount': 0.0,
        'payment_method': 'cash',
        'sale_status': 'final',
        'created_at': '$todayStr 11:00:00',
      });

      // Cash expense paid by Admin for Guard -> should NOT reduce Amjad's cash handover
      final guardExpId = await db.db.insert('expenses', {
        'ref_no': 'EXP-GUARD-1',
        'category': 'Salary',
        'amount': 800.0,
        'paid_amount': 800.0,
        'payment_method': 'cash',
        'expense_for_user': 'Guard',
        'date': '$todayStr 12:00:00',
      });
      await db.db.insert('payment_transactions', {
        'transaction_type': 'expense',
        'parent_id': guardExpId,
        'expense_id': guardExpId,
        'contact_name': 'Guard',
        'payment_method': 'cash',
        'amount': 800.0,
        'transaction_date': '$todayStr 12:00:00',
        'created_by': 'Admin',
        'created_at': '$todayStr 12:00:00',
      });

      // Cash expense paid by Amjad for Tea -> SHOULD reduce Amjad's net cash handover
      final amjExpId = await db.db.insert('expenses', {
        'ref_no': 'EXP-AMJ-1',
        'category': 'Refreshments',
        'amount': 200.0,
        'paid_amount': 200.0,
        'payment_method': 'cash',
        'expense_for_user': '',
        'date': '$todayStr 13:00:00',
      });
      await db.db.insert('payment_transactions', {
        'transaction_type': 'expense',
        'parent_id': amjExpId,
        'expense_id': amjExpId,
        'contact_name': 'Refreshments',
        'payment_method': 'cash',
        'amount': 200.0,
        'transaction_date': '$todayStr 13:00:00',
        'created_by': 'Amjad',
        'created_at': '$todayStr 13:00:00',
      });

      // 1. Single date + single cashier filter (merges 'Amjad' + 'amjad', excludes Bilal & yesterday)
      final todayDayStart = DateTime(today.year, today.month, today.day);
      final todayDayEnd =
          DateTime(today.year, today.month, today.day, 23, 59, 59);
      amjadToday = await db.getCashierDailyCollectionReport(
        startDate: todayDayStart,
        endDate: todayDayEnd,
        cashierName: 'Amjad',
      );

      // 2. Date range filter includes yesterday + today
      final yestStart =
          DateTime(yesterday.year, yesterday.month, yesterday.day);
      amjadRange = await db.getCashierDailyCollectionReport(
        startDate: yestStart,
        endDate: todayDayEnd,
        cashierName: 'Amjad',
      );
    });

    final summary = (amjadToday['summary'] as Map).cast<String, dynamic>();
    final invoices =
        (amjadToday['invoices'] as List).cast<Map<String, dynamic>>();
    expect(summary['invoiceCount'], equals(2));
    expect((summary['grossSales'] as num).toDouble(), closeTo(8000.0, 0.01));
    expect((summary['cashSales'] as num).toDouble(), closeTo(6000.0, 0.01));
    expect((summary['creditDue'] as num).toDouble(), closeTo(2000.0, 0.01));
    expect((summary['cashExpenses'] as num).toDouble(), closeTo(200.0, 0.01));
    expect(
        (summary['netCashHandover'] as num).toDouble(), closeTo(5800.0, 0.01));
    expect(invoices.map((e) => e['invoice_no']).toList(),
        containsAll(['INV-AMJ-TODAY-1', 'INV-AMJ-TODAY-2']));
    expect(invoices.any((e) => e['invoice_no'] == 'INV-BIL-TODAY-1'), isFalse);
    expect(invoices.any((e) => e['invoice_no'] == 'INV-AMJ-YEST-1'), isFalse);
    expect(((amjadRange['summary'] as Map)['invoiceCount']), equals(3));

    // 3. Printable B&W HTML includes itemized bills & excludes profit/cost terms
    final settings = BusinessSettings(
      businessName: 'Balochistan Solar Agency',
      branchName: 'Main Branch HQ',
      currencySymbol: 'Rs',
      isConfigured: true,
    );
    final a4Html = PrintService.generateCashierDailySalesHtml(
      reportData: amjadToday,
      settings: settings,
      period: todayStr,
      cashierLabel: 'Amjad',
      paperSize: 'a4',
    );
    final thermalHtml = PrintService.generateCashierDailySalesHtml(
      reportData: amjadToday,
      settings: settings,
      period: todayStr,
      cashierLabel: 'Amjad',
      paperSize: '80mm',
    );
    expect(a4Html, contains('INV-AMJ-TODAY-1'));
    expect(a4Html, contains('5,800.00'));
    expect(a4Html, isNot(contains('COGS')));
    expect(thermalHtml, contains('NET CASH IN HAND:'));

    // 4. Restricted Cashier (no report.view permission) opens ReportsScreen -> sees lock + My Daily Sales self-service
    final prevUser = AuthService.currentUser;
    addTearDown(() => AuthService.currentUserNotifier.value = prevUser);
    AuthService.currentUserNotifier.value = User(
      id: 99,
      name: 'Amjad',
      username: 'amjad',
      password: '',
      role: 'cashier',
      canAccessReports: false,
      canViewCostPrice: false,
    );

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: ReportsScreen(settings: settings),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Access Restricted'), findsOneWidget);
    expect(find.text('Print My Daily Sales (Own Counter)'), findsOneWidget);

    await tester.tap(find.text('Print My Daily Sales (Own Counter)'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 350));
    });
    await tester.pumpAndSettle();

    expect(find.byType(MyDailySalesDialog), findsOneWidget);
    expect(find.text('INV-AMJ-TODAY-1'), findsOneWidget);
    expect(find.text('INV-BIL-TODAY-1'), findsNothing);
    expect(find.text('Print My Daily Sales'), findsOneWidget);
    expect(errors, isEmpty);
  });

  testWidgets(
      'PrintLabelsScreen opens preview with matching thermal roll size, SVG HTML, preferPdfPreview, and non-overflowing roll & A4 PDF bytes',
      (tester) async {
    final settings = BusinessSettings(
      businessName: 'Balochistan Solar Agency',
      currencySymbol: 'Rs',
      isConfigured: true,
    );
    late Product prod;
    await tester.runAsync(() async {
      final prodId = await db.addProduct(
        Product(
          name: 'Longi Himo10x 750Watt A Grade',
          sku: 'PRD-8353',
          barcode: 'PRD-8353',
          purchasePrice: 19000.0,
          sellingPrice: 21850.0,
          stockQuantity: 10.0,
          expiryDate: '2028-12-31',
          batchNumber: 'B-99',
        ),
      );
      prod = Product(
        id: prodId,
        name: 'Longi Himo10x 750Watt A Grade',
        sku: 'PRD-8353',
        barcode: 'PRD-8353',
        purchasePrice: 19000.0,
        sellingPrice: 21850.0,
        stockQuantity: 10.0,
        expiryDate: '2028-12-31',
        batchNumber: 'B-99',
      );
    });

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: PrintLabelsScreen(
          settings: settings,
          initialProduct: prod,
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    final printBtn = find.widgetWithIcon(ElevatedButton, Icons.print_rounded);
    expect(printBtn, findsOneWidget);
    await tester.tap(printBtn);
    await tester.pumpAndSettle();

    final preview = tester.widget<UniversalPrintPreviewDialog>(
        find.byType(UniversalPrintPreviewDialog));
    expect(preview.defaultPaperSize, equals('58mm'));
    expect(preview.preferPdfPreview, isTrue);
    expect(preview.htmlGenerator, isNotNull);
    expect(preview.pdfGenerator, isNotNull);
    expect(find.text('Save HTML'), findsOneWidget);

    final rollHtml = preview.htmlGenerator!('58mm');
    expect(rollHtml, contains('<svg'));
    expect(rollHtml, contains('PRD-8353'));

    final a4Html = preview.htmlGenerator!('a4');
    expect(a4Html, contains('<div class="grid">'));

    final rollPdf = await tester.runAsync(() => preview.pdfGenerator!('58mm'));
    final a4Pdf = await tester.runAsync(() => preview.pdfGenerator!('a4'));
    expect(rollPdf, isNotNull);
    expect(rollPdf!.length, greaterThan(500));
    expect(a4Pdf, isNotNull);
    expect(a4Pdf!.length, greaterThan(500));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Demand Sheet shows only OUT OF STOCK when 0, shows exact count when low, and DemandListEditorDialog supports custom qty & optional supplier upcoming cost',
      (tester) async {
    final settings = BusinessSettings(
      businessName: 'Balochistan Solar Agency',
      branchName: 'Main Branch HQ',
      currencySymbol: 'Rs',
      isConfigured: true,
    );
    final outItem = Product(
      id: 101,
      name: 'Zero Stock Panel',
      sku: 'ZERO-1',
      barcode: 'ZERO-1',
      unit: 'Piece (Pc)',
      purchasePrice: 19000.0,
      sellingPrice: 21850.0,
      stockQuantity: 0.0,
      alertQuantity: 5.0,
    );
    final lowItem = Product(
      id: 102,
      name: 'Low Stock Inverter',
      sku: 'LOW-2',
      barcode: 'LOW-2',
      unit: 'Unit',
      purchasePrice: 45000.0,
      sellingPrice: 52000.0,
      stockQuantity: 3.0,
      alertQuantity: 5.0,
    );

    // 1. Direct HTML verification: out-of-stock shows only badge, low stock shows '3 Unit', TBD cost works
    final pendingCostHtml = PrintService.generateDemandReorderSheetHtml(
      products: [outItem, lowItem],
      settings: settings,
      demandQtyOverrides: {101: 25, 102: 12},
      upcomingCostOverrides: {101: null, 102: 44000.0},
      supplierName: 'Longi Distributor',
    );
    expect(pendingCostHtml, contains('OUT OF STOCK'));
    expect(pendingCostHtml, isNot(contains('>0 Piece (Pc)')));
    expect(pendingCostHtml, contains('3 Unit'));
    expect(pendingCostHtml, contains('25 Piece (Pc)'));
    expect(pendingCostHtml, contains('12 Unit'));
    expect(pendingCostHtml, contains('Supplier Quote'));
    expect(pendingCostHtml, contains('44,000.00'));
    expect(pendingCostHtml, contains('528,000.00'));
    expect(pendingCostHtml, contains('Longi Distributor'));

    // 2. Interactive DemandListEditorDialog: edits qty & upcoming unit cost cleanly
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: Scaffold(
          body: DemandListEditorDialog(
            settings: settings,
            initialProducts: [outItem, lowItem],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('OUT OF STOCK'), findsOneWidget);
    expect(find.text('3 Unit'), findsOneWidget);
    expect(find.textContaining('Pending Supplier Quote'), findsWidgets);

    // Preview with custom inputs opens UniversalPrintPreviewDialog cleanly
    await tester.tap(find.text('Preview & Print Demand Sheet'));
    await tester.pumpAndSettle();

    final preview = tester.widget<UniversalPrintPreviewDialog>(
        find.byType(UniversalPrintPreviewDialog));
    expect(preview.htmlContent, contains('Supplier Quote'));
    expect(preview.htmlContent, isNot(contains('>0 Piece (Pc)')));
    expect(tester.takeException(), isNull);
  });

  test(
      'purgeAllBusinessData clears account_transactions & resets payment_accounts balances, and reconcile/adjust repair ghost negative bank balances',
      () async {
    final prevUser = AuthService.currentUser;
    addTearDown(() => AuthService.currentUserNotifier.value = prevUser);
    AuthService.currentUserNotifier.value = User(
      id: 1,
      name: 'Super Admin',
      username: 'admin',
      password: '',
      role: 'admin',
      canAccessReports: true,
      canViewCostPrice: true,
    );

    // Simulate pre-existing account transactions & ghost negative balance + inflated cash drawer opening
    final accounts = await db.getPaymentAccounts();
    final cashAcc = accounts.firstWhere((a) => a.accountType == 'cash');
    final bankAcc = accounts.firstWhere((a) => a.accountType == 'bank');

    await db.db.update(
      'payment_accounts',
      {'opening_balance': 59387150.0, 'current_balance': 1774950.0},
      where: 'id = ?',
      whereArgs: [cashAcc.id],
    );
    await db.db.update(
      'payment_accounts',
      {'opening_balance': 0.0, 'current_balance': -3888000.0},
      where: 'id = ?',
      whereArgs: [bankAcc.id],
    );
    await db.db.insert('account_transactions', {
      'account_id': bankAcc.id,
      'type': 'debit',
      'sub_type': 'purchase_payment',
      'amount': 3888000.0,
      'operation_date': '2026-12-03',
      'note': 'Legacy purchase payment',
      'created_by': 'admin',
      'created_at': DateTime.now().toIso8601String(),
    });

    // 1. Reconcile from ledger heals mismatched balances back to opening + inflow - outflow
    final reconciledCount = await db.reconcilePaymentAccountsFromLedger();
    expect(reconciledCount, 2);

    final afterReconcile = await db.getPaymentAccounts();
    final bankAfterReconcile =
        afterReconcile.firstWhere((a) => a.id == bankAcc.id);
    final cashAfterReconcile =
        afterReconcile.firstWhere((a) => a.id == cashAcc.id);
    expect(bankAfterReconcile.currentBalance, 0.0);
    expect(cashAfterReconcile.currentBalance, 59387150.0);

    // 2. Manual balance adjustment resets opening & current cleanly
    await db.updatePaymentAccountBalances(
      accountId: cashAcc.id!,
      openingBalance: 0.0,
      currentBalance: 25000.0,
      note: 'Opening drawer cash correction',
    );
    final cashAfterAdjust =
        (await db.getPaymentAccounts()).firstWhere((a) => a.id == cashAcc.id);
    expect(cashAfterAdjust.openingBalance, 0.0);
    expect(cashAfterAdjust.currentBalance, 25000.0);

    // 3. purgeAllBusinessData clears account_transactions and resets all payment_accounts balances to 0
    await db.seederRepo.purgeAllBusinessData();
    final remainingAcctTxns = await db.db.query('account_transactions');
    expect(remainingAcctTxns, isEmpty);
    final accountsAfterPurge = await db.getPaymentAccounts();
    for (final a in accountsAfterPurge) {
      expect(a.openingBalance, 0.0);
      expect(a.currentBalance, 0.0);
    }
  });

  testWidgets(
      'PaymentAccountsScreen surfaces mismatch/negative warning banner, Reconcile from Ledger, and Adjust Balance dialog without overflow',
      (tester) async {
    final prevUser = AuthService.currentUser;
    addTearDown(() => AuthService.currentUserNotifier.value = prevUser);
    AuthService.currentUserNotifier.value = User(
      id: 1,
      name: 'Super Admin',
      username: 'admin',
      password: '',
      role: 'admin',
      canAccessReports: true,
      canViewCostPrice: true,
    );

    await tester.runAsync(() async {
      final accounts = await db.getPaymentAccounts();
      final bankAcc = accounts.firstWhere((a) => a.accountType == 'bank');
      await db.db.update(
        'payment_accounts',
        {'opening_balance': 0.0, 'current_balance': -3888000.0},
        where: 'id = ?',
        whereArgs: [bankAcc.id],
      );
    });

    final settings = BusinessSettings(
      businessName: 'Balochistan Solar Agency',
      branchName: 'Main Branch HQ',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);

    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.lightTheme,
          home: PaymentAccountsScreen(settings: settings),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pumpAndSettle();

      expect(find.textContaining('Ledger Mismatch'), findsOneWidget);
      expect(find.textContaining('Negative Balance:'), findsOneWidget);
      expect(find.text('Reconcile from Ledger'), findsOneWidget);
      expect(find.text('Actions'), findsAtLeastNWidgets(1));

      // Tap Reconcile from Ledger and verify ghost -3,888,000 heals back to 0.00
      await tester.tap(find.text('Reconcile from Ledger'));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
            find.textContaining('Ledger Mismatch').evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();

      expect(find.textContaining('Ledger Mismatch'), findsNothing);
      expect(find.textContaining('Negative Balance:'), findsNothing);

      // Open Actions menu on first account, pick Adjust, and click Save Balance
      final actionsBtn = find.text('Actions').first;
      await tester.ensureVisible(actionsBtn);
      await tester.pumpAndSettle();
      await tester.tap(actionsBtn);
      await tester.pumpAndSettle();
      final adjustItem = find.text('Adjust').last;
      await tester.tap(adjustItem);
      await tester.pumpAndSettle();
      expect(find.textContaining('Adjust Account Balance'), findsOneWidget);
      await tester.tap(find.text('Reset Both to 0.00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Balance'));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        if (find.textContaining('Adjust Account Balance').evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Adjust Account Balance'), findsNothing);
    } finally {
      FlutterError.onError = prevOnError;
    }

    expect(errors, isEmpty,
        reason:
            'PaymentAccountsScreen should have no layout/RenderFlex errors');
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
