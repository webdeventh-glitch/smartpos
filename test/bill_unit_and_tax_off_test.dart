import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/pos/components/pos_summary_bar.dart';
import 'package:desktop_starter/screens/pos/receipt_dialog.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() {
    WindowsCredentialStore.clearTestStore();
    DatabaseService.suppressSync = true;
    tempDir = Directory.systemTemp.createTempSync('smartpos_bill_unit_tax_');
  });

  tearDown(() async {
    DatabaseService.suppressSync = false;
    final inst = DatabaseService.instanceOrNull;
    if (inst != null &&
        inst.db.isOpen &&
        inst.dbFilePath != null &&
        inst.dbFilePath!.startsWith(tempDir.path)) {
      await DatabaseService.closeOpenInstanceIfPathMatches(inst.dbFilePath!);
    }
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets(
      'ReceiptDialog A4 Agency shows item unit and hides tax when tax is off',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    late Sale sale;
    await tester.runAsync(() async {
      final dbPath = p.join(tempDir.path, 'bill_unit.db');
      final db = await DatabaseService.initialize(customPath: dbPath);

      final prodId = await db.addProduct(Product(
        name: 'Longi Himox10 580watt A Grade',
        sku: 'PRD-7173',
        barcode: 'PRD-7173',
        purchasePrice: 20000.0,
        sellingPrice: 22500.0,
        stockQuantity: 50.0,
        unit: 'Pc',
      ));
      final prod = (await db.getProductById(prodId))!;

      sale = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-1005',
          customerName: 'Ijaz Ahmed',
          subtotal: 90000.0,
          taxAmount: 0.0,
          totalAmount: 90000.0,
          paidAmount: 90000.0,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          createdAt: '2026-11-30 11:08:01',
        ),
        items: [
          CartItem(
            product: prod,
            quantity: 4,
            unitPrice: 22500.0,
            selectedUnitName: 'Pc',
          ),
        ],
      );
    });

    final settingsTaxOff = BusinessSettings(
      businessName: 'Alhamdulillah Solar Agency',
      branchName: 'Main Branch HQ',
      enableTax: false,
      defaultTaxRate: 0.0,
      showTaxBreakdownOnReceipt: false,
      posDefaultPrintFormat: 'a4 agency',
    );
    expect(settingsTaxOff.isTaxEnabled, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReceiptDialog(
            sale: sale,
            settings: settingsTaxOff,
            tenderedAmount: 90000.0,
            changeReturn: 0.0,
          ),
        ),
      ),
    );
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('4 Pc'), findsOneWidget);
    expect(find.text('RATE'), findsOneWidget);
    expect(find.text('RATE+GST'), findsNothing);
    expect(find.text('Tax: Exempt (0.00%)'), findsNothing);

    await tester.runAsync(() async {
      final inst = DatabaseService.instanceOrNull;
      if (inst?.dbFilePath != null) {
        await DatabaseService.closeOpenInstanceIfPathMatches(inst!.dbFilePath!);
      }
    });
  });

  testWidgets('PosSummaryBar hides ORDER TAX when tax is off in settings',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final settingsTaxOff = BusinessSettings(
      enableTax: false,
      defaultTaxRate: 0.0,
      showTaxBreakdownOnReceipt: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PosSummaryBar(
            settings: settingsTaxOff,
            totalQuantity: 4,
            subtotal: 90000.0,
            calculatedDiscount: 0.0,
            discountValue: 0.0,
            discountType: 'fixed',
            orderTax: 0.0,
            shippingCharge: 0.0,
            grandTotal: 90000.0,
            wordsLanguage: 'en',
            isSmallScreen: false,
            isDark: false,
            cardBg: Colors.white,
            borderColor: Colors.grey.shade300,
            textPrimary: Colors.black,
            textSecondary: Colors.grey,
            onEditDiscount: () {},
            onEditTax: () {},
            onEditShipping: () {},
            onCancel: () {},
            onParkSale: () {},
            onDraftQuote: () {},
            onQuickCredit: () {},
            onQuickCard: () {},
            onMultiplePay: () {},
            onQuickCash: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('ORDER TAX'), findsNothing);
    expect(find.text('SHIPPING'), findsOneWidget);
  });
}
