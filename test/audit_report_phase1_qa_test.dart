import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/core/money.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/navigation/app_routes.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/fiscal_einvoice_service.dart';
import 'package:desktop_starter/services/pdf_export_service.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/services/thermal_printer_service.dart';
import 'package:desktop_starter/services/weight_scale_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';
import 'package:desktop_starter/utils/currency_formatter.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    addTearDown(() => BaseRepository.enforceAccountBalanceGuard = true);
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() {
    AuthService.resetSecurityStateForTest();
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase1_qa_');
  });

  tearDown(() async {
    AuthService.logout();
    try {
      final inst = DatabaseService.instanceOrNull;
      if (inst != null && inst.db.isOpen && inst.dbFilePath != null) {
        await DatabaseService.closeOpenInstanceIfPathMatches(inst.dbFilePath!);
      }
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 1 Step 7 — Unified RBAC & Money Precision', () {
    test(
        'RoutePermissions is fail-closed for null/inactive users and enforces role boundaries',
        () {
      final settings = BusinessSettings(
        businessType: 'universal',
        enabledModules: ModuleRegistry.allModules.join(','),
        isConfigured: true,
      );

      // Unauthenticated (null) must fail closed on every route.
      for (final route in AppRoute.values) {
        expect(
          RoutePermissions.canAccess(null, route, settings: settings),
          isFalse,
          reason: 'Null user must not access $route',
        );
      }

      final inactiveAdmin = User(
        id: 99,
        name: 'Suspended Admin',
        username: 'suspended',
        password: 'x',
        role: 'Superadmin',
        status: 'inactive',
      );
      expect(
        RoutePermissions.canAccess(
          inactiveAdmin,
          AppRoute.dashboard,
          settings: settings,
        ),
        isFalse,
      );

      final cashier = User(
        id: 2,
        name: 'Counter Cashier',
        username: 'cashier1',
        password: 'x',
        role: 'Cashier',
      );
      // Cashier can access POS & Sales, but is blocked from sensitive admin/ERP modules.
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.posTerminal,
            settings: settings),
        isTrue,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.salesList,
            settings: settings),
        isTrue,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.hrmEmployee,
            settings: settings),
        isFalse,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.accountingCrm,
            settings: settings),
        isFalse,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.paymentAccounts,
            settings: settings),
        isFalse,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.manufacturing,
            settings: settings),
        isFalse,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.wooCommerceSync,
            settings: settings),
        isFalse,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.annualClosing,
            settings: settings),
        isFalse,
      );
      expect(
        RoutePermissions.canAccess(cashier, AppRoute.settings,
            settings: settings),
        isFalse,
      );
      expect(RoutePermissions.canViewCostPrice(cashier), isFalse);
      expect(RoutePermissions.canViewProfit(cashier), isFalse);

      final manager = User(
        id: 3,
        name: 'Branch Manager',
        username: 'manager1',
        password: 'x',
        role: 'Manager',
        permissions: 'report.view,settings.manage,product.view',
      );
      expect(
        RoutePermissions.canAccess(manager, AppRoute.reports,
            settings: settings),
        isTrue,
      );
      expect(
        RoutePermissions.canAccess(manager, AppRoute.settings,
            settings: settings),
        isTrue,
      );

      final superadmin = User(
        id: 1,
        name: 'Owner',
        username: 'owner',
        password: 'x',
        role: 'Superadmin',
      );
      expect(RoutePermissions.canViewCostPrice(superadmin), isTrue);
      expect(RoutePermissions.canViewProfit(superadmin), isTrue);
    });

    test('Repository-level RBAC blocks unauthorized Cashier mutations',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}rbac_repo.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      final superadmin = User(
        id: 1,
        name: 'Superadmin',
        username: 'admin',
        password: 'x',
        role: 'Superadmin',
      );
      AuthService.switchUser(superadmin);

      await db.updateBusinessSettings(
        (await db.getBusinessSettings()).copyWith(isConfigured: true),
      );
      final prodId = await db.addProduct(
        Product(
          name: 'Protected Item',
          sku: 'RBAC-001',
          barcode: 'RBAC-001',
          purchasePrice: 50.0,
          sellingPrice: 80.0,
          stockQuantity: 0.0,
        ),
      );

      final cashier = User(
        id: 2,
        name: 'Cashier',
        username: 'cashier',
        password: 'x',
        role: 'Cashier',
      );
      AuthService.switchUser(cashier);

      await expectLater(
        () => db.deleteProduct(prodId),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.settingsRepo.saveAiSettings(AiSettings(isEnabled: true)),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.updateBusinessSettings(
          BusinessSettings(businessName: 'Tampered', isConfigured: true),
        ),
        throwsA(isA<StateError>()),
      );

      // Superadmin succeeds
      AuthService.switchUser(superadmin);
      await db.deleteProduct(prodId);
      expect(await db.getProductById(prodId), isNull);
    });

    test('Money minor-unit arithmetic eliminates IEEE-754 drift (QA-15)', () {
      // Classic IEEE-754 drift case: 3*0.10 + 7*0.29 + 1*0.67 = 3.0000000000000004 in raw doubles
      final p1 = Product(
        id: 1,
        name: 'Item A',
        sku: 'A',
        barcode: 'A',
        purchasePrice: 0.05,
        sellingPrice: 0.10,
        stockQuantity: 100,
      );
      final p2 = Product(
        id: 2,
        name: 'Item B',
        sku: 'B',
        barcode: 'B',
        purchasePrice: 0.15,
        sellingPrice: 0.29,
        stockQuantity: 100,
      );
      final p3 = Product(
        id: 3,
        name: 'Item C',
        sku: 'C',
        barcode: 'C',
        purchasePrice: 0.30,
        sellingPrice: 0.67,
        stockQuantity: 100,
      );

      final cartState = CartState(
        items: [
          CartItem(product: p1, quantity: 3, unitPrice: 0.10),
          CartItem(product: p2, quantity: 7, unitPrice: 0.29),
          CartItem(product: p3, quantity: 1, unitPrice: 0.67),
        ],
      );

      expect(Money.toPaisa(cartState.subtotal), 300);
      expect(cartState.grandTotal, 3.00);

      final sale = Sale(
        invoiceNo: 'QA15-001',
        createdAt: '2026-05-01 12:00:00',
        subtotal: cartState.subtotal,
        totalAmount: cartState.grandTotal,
        paidAmount: 3.00,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
      );
      expect(Money.toPaisa(sale.dueAmount), 0);
      expect(sale.dueAmount, 0.0);

      // Deterministic half-up rounding & odd-paisa split
      expect(Money.round2(1.005), 1.01);
      final halves = Money.splitHalf(10.01);
      expect(halves.$1, 5.01);
      expect(halves.$2, 5.00);
      expect(Money.round2(halves.$1 + halves.$2), 10.01);
    });
  });

  group('Phase 1 Step 8 — Unicode Printing, Fiscal TLV & Injection Hardening',
      () {
    test(
        'PdfExportService & ThermalPrinterService handle Urdu/Arabic text and shipping without data loss',
        () async {
      final settings = BusinessSettings(
        businessName: 'نور سپر مارکیٹ',
        branchName: 'مرکزی شاخ',
        address: 'مین بلیوارڈ کراچی',
        currencySymbol: 'Rs',
        primaryLanguage: 'ur',
      );
      final sale = Sale(
        id: 10,
        invoiceNo: 'INV-UR-01',
        customerName: 'احمد خان',
        createdAt: '2026-06-10 14:30:00',
        subtotal: 500.0,
        shipping: 75.0,
        totalAmount: 575.0,
        paidAmount: 575.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        items: [
          SaleItem(
            saleId: 10,
            productId: 1,
            productName: 'کشمیری چائے / شاي عربي',
            sku: 'TEA-01',
            quantity: 2,
            unitPrice: 250.0,
            subtotal: 500.0,
          ),
        ],
      );

      final pdfBytes = await PdfExportService.generateSalePdf(
        sale: sale,
        settings: settings,
      );
      expect(pdfBytes.length, greaterThan(500));
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');

      final escPosBytes = await ThermalPrinterService.buildSaleReceiptBytes(
        sale: sale,
        settings: settings,
        autoCut: false,
      );
      expect(escPosBytes, isNotEmpty);

      // Verify ESC/POS raster bit-image command GS v 0 (0x1D 0x76 0x30 0x00) was emitted for Urdu/Arabic lines.
      bool foundRasterCommand = false;
      for (int i = 0; i <= escPosBytes.length - 4; i++) {
        if (escPosBytes[i] == 0x1D &&
            escPosBytes[i + 1] == 0x76 &&
            escPosBytes[i + 2] == 0x30 &&
            escPosBytes[i + 3] == 0x00) {
          foundRasterCommand = true;
          break;
        }
      }
      expect(
        foundRasterCommand,
        isTrue,
        reason:
            'Expected ESC/POS GS v 0 raster graphics command for Urdu/Arabic receipt lines',
      );
    });

    test(
        'FiscalEInvoiceService truncates >255-byte UTF-8 seller names safely on codepoint boundaries',
        () {
      final longArabicSeller =
          'شركة التجارة الحديثة للمواد الغذائية والتموين ' * 8;
      expect(utf8.encode(longArabicSeller).length, greaterThan(400));

      final b64 = FiscalEInvoiceService.generateZatcaTlvBase64(
        sellerName: longArabicSeller,
        vatNumber: '310122393500003',
        timestamp: DateTime.utc(2026, 6, 15, 10, 30, 0),
        totalAmount: 1150.00,
        vatAmount: 150.00,
      );
      final raw = base64Decode(b64);
      expect(raw[0], 1); // Tag 1: Seller Name
      final tag1Len = raw[1];
      expect(tag1Len, lessThanOrEqualTo(255));
      expect(tag1Len, greaterThan(200));

      // Must decode cleanly as valid UTF-8 without truncated multi-byte trailing sequence
      final decodedSeller = utf8.decode(raw.sublist(2, 2 + tag1Len));
      expect(decodedSeller, isNotEmpty);
      expect(raw[2 + tag1Len], 2); // Tag 2 starts immediately after Tag 1 value
    });

    test(
        'WeightScaleService rejects COM port command injection & PrintService escapes HTML XSS',
        () {
      expect(WeightScaleService.isValidWindowsComPort('COM1'), isTrue);
      expect(WeightScaleService.isValidWindowsComPort('com24'), isTrue);
      expect(WeightScaleService.isValidWindowsComPort('COM0'), isFalse);
      expect(
        WeightScaleService.isValidWindowsComPort(
            "COM1'); Start-Process calc; #"),
        isFalse,
      );
      expect(
        () => WeightScaleService.instance.configure(
          port: "COM1'; Invoke-Expression 'whoami'",
        ),
        throwsArgumentError,
      );

      final xssSettings = BusinessSettings(
        businessName: 'Shop <script>alert("biz")</script>',
        receiptPaperSize: '80mm',
      );
      final xssSale = Sale(
        invoiceNo: 'INV-XSS',
        customerName: 'Eve <img src=x onerror=alert(1)>',
        createdAt: '2026-06-15 15:45:00',
        subtotal: 100,
        totalAmount: 100,
        paidAmount: 100,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        items: [
          SaleItem(
            saleId: 1,
            productId: 1,
            productName: 'Milk <script>evil()</script>',
            sku: 'M-1',
            quantity: 1,
            unitPrice: 100,
            subtotal: 100,
          ),
        ],
      );

      final html = PrintService.generateSaleInvoiceHtml(
        sale: xssSale,
        settings: xssSettings,
      );
      expect(html.contains('<script>alert("biz")</script>'), isFalse);
      expect(html.contains('<script>evil()</script>'), isFalse);
      expect(html.contains('<img src=x onerror=alert(1)>'), isFalse);
      expect(html.contains('&lt;script&gt;'), isTrue);
    });
  });

  group('Phase 1 Step 9 — Settings Wiring & AVCO Inventory Costing', () {
    test(
        'CurrencyFormatter & BusinessSettings honor precision, placement, date/time, and fiscal year',
        () {
      final omrSettings = BusinessSettings(
        currencySymbol: 'OMR',
        currencyPrecision: 3,
        currencyPlacement: 'after',
        dateFormat: 'yyyy-mm-dd',
        timeFormat: '24 Hour',
        financialYearStartMonth: 'July',
      );

      expect(
        CurrencyFormatter.exact(1234.5, currency: 'OMR', settings: omrSettings),
        '1,234.500 OMR',
      );
      expect(omrSettings.formatCurrency(98.2), '98.200 OMR');

      final sampleDt = DateTime(2026, 3, 15, 16, 5);
      expect(omrSettings.formatDate(sampleDt), '2026-03-15');
      expect(omrSettings.formatTime(sampleDt), '16:05');
      expect(omrSettings.formatDateTime(sampleDt), '2026-03-15 16:05');
      expect(
        omrSettings.fiscalYearStartDate(referenceDate: DateTime(2026, 3, 15)),
        DateTime(2025, 7, 1),
      );
      expect(
        omrSettings.fiscalYearStartDate(referenceDate: DateTime(2026, 8, 15)),
        DateTime(2026, 7, 1),
      );
    });

    test(
        'PurchaseRepository computes weighted-average cost when stockAccountingMethod is AVCO',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}avco_cost.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      AuthService.switchUser(User(
        id: 1,
        name: 'Admin',
        username: 'admin',
        password: 'x',
        role: 'Superadmin',
      ));

      final currentSettings = await db.getBusinessSettings();
      await db.updateBusinessSettings(
        currentSettings.copyWith(
          stockAccountingMethod: 'AVCO',
          invoicePrefix: 'CUSTOM-',
        ),
      );

      // Verify custom invoicePrefix fallback when invoice_schemes is cleared
      await db.db.delete('invoice_schemes');
      final customInv = await db.settingsRepo.generateNextInvoiceNumber();
      expect(customInv.startsWith('CUSTOM-'), isTrue);

      final prodId = await db.addProduct(
        Product(
          name: 'Basmati Rice 5kg',
          sku: 'RICE-AVCO',
          barcode: 'RICE-AVCO',
          purchasePrice: 100.0,
          sellingPrice: 250.0,
          stockQuantity: 10.0,
        ),
      );

      await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-AVCO-1',
          supplierName: 'Grain Mill',
          createdAt: '2026-06-01 10:00:00',
          totalAmount: 2000.0,
          paidAmount: 2000.0,
          status: 'received',
          paymentStatus: 'paid',
        ),
        items: [
          {
            'product_id': prodId,
            'quantity': 10.0,
            'purchase_price': 200.0,
            'selling_price': 260.0,
          },
        ],
      );

      final updatedProd = await db.getProductById(prodId);
      expect(updatedProd, isNotNull);
      expect(updatedProd!.stockQuantity, 20.0);
      // (10 * 100 + 10 * 200) / 20 = 150.00
      expect(updatedProd.purchasePrice, closeTo(150.0, 0.001));
    });
  });
}
