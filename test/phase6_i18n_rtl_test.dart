import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/dashboard/dashboard_screen.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/localization_service.dart';
import 'package:desktop_starter/services/pdf_export_service.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/services/urdu_font_service.dart';
import 'package:desktop_starter/widgets/stat_card.dart';

void main() {
  tearDown(() {
    PosLocalization.setActiveSettings(null);
  });

  group('Phase 6: i18n, RTL HTML Print & Urdu/Arabic Font Fallback', () {
    test(
        'ThemeService configures Urdu/Arabic fontFamilyFallback in Light and Dark themes',
        () {
      expect(
        ThemeService.lightTheme.textTheme.bodyMedium?.fontFamilyFallback,
        contains('NotoNaskhArabic'),
      );
      expect(
        ThemeService.darkTheme.textTheme.bodyMedium?.fontFamilyFallback,
        contains('NotoNaskhArabic'),
      );
    });

    test(
        'PrintService.applyRtlHtmlDirection injects dir="rtl" and RTL CSS for Urdu/Arabic',
        () {
      const baseHtml =
          '<!DOCTYPE html><html><head></head><body>Hi</body></html>';
      final urSettings = BusinessSettings(primaryLanguage: 'ur');
      final enSettings = BusinessSettings(primaryLanguage: 'en');

      final rtlOut =
          PrintService.applyRtlHtmlDirection(baseHtml, settings: urSettings);
      expect(rtlOut, contains('dir="rtl"'));
      expect(rtlOut, contains('lang="ur"'));
      expect(rtlOut, contains('data-smartpos-rtl="1"'));

      final ltrOut =
          PrintService.applyRtlHtmlDirection(baseHtml, settings: enSettings);
      expect(ltrOut, isNot(contains('dir="rtl"')));
    });

    test('Urdu and Arabic dictionaries translate new validation & branch keys',
        () {
      final ur = BusinessSettings(primaryLanguage: 'ur');
      final ar = BusinessSettings(primaryLanguage: 'ar');

      expect(
        PosLocalization.tr('Assigned Branch', settings: ur),
        'مقررہ برانچ',
      );
      expect(
        PosLocalization.tr('Cheque number is required', settings: ar),
        'رقم الشيك مطلوب',
      );
    });

    testWidgets('StatCard renders cleanly in RTL Urdu layout without overflow',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.lightTheme,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SizedBox(
                width: 260,
                height: 100,
                child: StatCard(
                  title: 'آج کی فروخت',
                  value: 'Rs 45,250',
                  subtitle: '12 بل',
                  icon: Icons.point_of_sale,
                  accentColor: Color(0xFF4F46E5),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test(
        'UrduFontService scales Jameel Noori slightly larger than Noto Nastaliq and applies custom uiFontScale',
        () {
      final nastaliqUrdu = BusinessSettings(
        primaryLanguage: 'ur',
        urduFontFamily: UrduFontService.fontNotoNastaliq,
      );
      final jameelNooriUrdu = BusinessSettings(
        primaryLanguage: 'ur',
        urduFontFamily: UrduFontService.fontJameelNoori,
      );
      final naskhUrdu = BusinessSettings(
        primaryLanguage: 'ur',
        urduFontFamily: UrduFontService.fontNotoNaskh,
      );

      expect(UrduFontService.uiTextScaleFactor(nastaliqUrdu), 0.86);
      expect(UrduFontService.uiTextScaleFactor(naskhUrdu), 1.0);
      expect(UrduFontService.uiTextScaleFactor(jameelNooriUrdu),
          greaterThan(UrduFontService.uiTextScaleFactor(nastaliqUrdu)));
      expect(UrduFontService.uiTextScaleFactor(jameelNooriUrdu), 1.06);

      final customLarge = jameelNooriUrdu.copyWith(uiFontScale: 1.2);
      expect(UrduFontService.uiTextScaleFactor(customLarge),
          closeTo(1.06 * 1.2, 0.0001));

      final roundTripped = BusinessSettings.fromMap(customLarge.toMap());
      expect(roundTripped.uiFontScale, 1.2);

      final nastaliqStyle =
          UrduFontService.urduTextStyle(nastaliqUrdu, fontSize: 16);
      final jameelStyle =
          UrduFontService.urduTextStyle(jameelNooriUrdu, fontSize: 16);
      final naskhStyle = UrduFontService.urduTextStyle(naskhUrdu, fontSize: 16);
      expect(nastaliqStyle?.fontSize, lessThan(16));
      expect(jameelStyle?.fontSize, greaterThan(nastaliqStyle!.fontSize!));
      expect(naskhStyle?.fontSize, 16);
    });

    test('Newly fixed Urdu UI strings resolve properly without English leaks',
        () {
      final urSettings = BusinessSettings(primaryLanguage: 'ur');
      for (final key in const [
        'Stock',
        'Secondary',
        'Base',
        'Yes',
        'No',
        'Main Category',
        'My Favorites',
        'File',
        'Insert',
        'Format',
        'Table',
        'Help',
        'Enter product description, key highlights, specifications...',
        'No products added to purchase invoice yet',
        'Total Line Items',
        'Net Goods Total',
        'One-Time Custom Item',
        'Add Custom Item',
        'Sell uncataloged walk-in item, loose weight, cut or service directly',
        'Quantity (Whole #) *',
        'Quantity (Decimals OK) *',
        'Quick Qty',
        'Measurement Unit',
        'UI Font Size',
        'Reset',
        'Customer Name *',
        'Mobile Phone',
        'Email Address',
        'Credit Limit',
        'Opening Balance (Khata)',
        'Address / Location',
        'Customer Group / Pricing Tier',
        'Save & Select',
      ]) {
        final translated = PosLocalization.tr(key, settings: urSettings);
        expect(translated, isNot(key),
            reason: 'Expected Urdu translation for "$key"');
      }
      expect(
        PosLocalization.tr('Save & Select', settings: urSettings),
        isNot(contains('&')),
      );

      expect(
        PosLocalization.trParams('{count} Categories', {'count': '6'},
            settings: urSettings),
        contains('6'),
      );
      expect(
        PosLocalization.trParams(
            'Create & Add "{query}" to Products', {'query': 'سولر'},
            settings: urSettings),
        contains('سولر'),
      );
    });

    testWidgets(
        'DashboardScreen hides all monetary amounts and shows operational stock/count metrics for privacy',
        (tester) async {
      sqfliteFfiInit();
      await tester.runAsync(() async {
        final db =
            await DatabaseService.initialize(customPath: inMemoryDatabasePath);
        final prodId = await db.addProduct(
          Product(
            name: 'Solar Cable',
            sku: 'SOL-C1',
            barcode: '88001122',
            purchasePrice: 500,
            sellingPrice: 900,
            stockQuantity: 12,
            alertQuantity: 5,
          ),
        );
        final prod = (await db.getProducts()).firstWhere((p) => p.id == prodId);
        await db.createSale(
          sale: Sale(
            invoiceNo: 'INV-PRIV-1',
            customerName: 'Secret Client',
            subtotal: 1800,
            totalAmount: 1800,
            paidAmount: 1800,
            paymentMethod: 'cash',
            paymentStatus: 'paid',
            saleStatus: 'final',
            createdAt: DateTime.now().toIso8601String(),
          ),
          items: [CartItem(product: prod, unitPrice: 900, quantity: 2)],
        );
      });

      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(
              settings: BusinessSettings(
                businessName: 'Privacy Test Store',
                currencySymbol: 'Rs',
              ),
              onNavigateToPos: () {},
              onNavigateToRoute: (_) {},
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      });
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Privacy Test Store'), findsWidgets);
      expect(find.text('Top Selling Products'), findsNothing);
      expect(find.text('Recent Transactions'), findsNothing);
      expect(find.textContaining('Rs '), findsNothing);
      expect(find.text('Total Stock Quantity'), findsOneWidget);
      expect(find.text('Low Stock Products'), findsOneWidget);
      expect(find.text('Total Products'), findsOneWidget);
      expect(find.text('Completed Bills'), findsOneWidget);
      expect(
        find.textContaining('Inventory Reorder & Low Stock Alerts'),
        findsOneWidget,
      );
    });

    test(
        'PrintService HTML templates translate labels & Cashier/Walk-in in Urdu mode',
        () {
      final settings = BusinessSettings(
        businessName: 'Balochistan Solar Agency',
        branchName: 'Main Branch HQ',
        phone: '03457869584',
        primaryLanguage: 'ur',
      );
      PosLocalization.setActiveSettings(settings);

      final sale = Sale(
        id: 1,
        invoiceNo: 'INV-1025',
        customerId: 1,
        customerName: 'Walk-in Customer',
        subtotal: 19900,
        totalAmount: 19900,
        paidAmount: 19900,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        saleStatus: 'final',
        createdAt: '2026-12-05T13:29:58',
        userName: 'Cashier',
        items: [
          SaleItem(
            saleId: 1,
            productId: 1,
            productName: 'Longi Hi-MO 6 575W Mono PERC',
            sku: 'SOL-575',
            unitPrice: 19900,
            quantity: 1,
            subtotal: 19900,
          ),
        ],
      );

      final a4Html = PrintService.generateA4AgencyInvoiceHtml(
        sale: sale,
        settings: settings,
      );
      expect(a4Html, contains('ٹیکس انوائس'));
      expect(a4Html, contains('انوائس نمبر'));
      expect(a4Html, contains('پارٹی کوڈ'));
      expect(a4Html, contains('پارٹی نام'));
      expect(a4Html, contains('کیشیئر / سیلز مین'));
      expect(a4Html, contains('کیشیئر'));
      expect(a4Html, contains('ریٹ + ٹیکس'));
      expect(a4Html, contains('فون نمبر'));
      expect(a4Html, contains('مجاز دستخط'));
      expect(a4Html, contains('آپ کی خریداری کا شکریہ'));
      expect(a4Html, isNot(contains('font-style: italic')));
      expect(a4Html, isNot(contains('>INVOICE NO<')));
      expect(a4Html, isNot(contains('>PARTY NAME<')));
      expect(a4Html, isNot(contains('>Cashier<')));
      expect(a4Html, isNot(contains('TAX INVOICE')));

      final quoteSale = Sale(
        id: 2,
        invoiceNo: 'QT-101',
        customerId: 1,
        customerName: 'Walk-in Customer',
        subtotal: 19900,
        totalAmount: 19900,
        paidAmount: 0,
        paymentMethod: 'cash',
        paymentStatus: 'due',
        saleStatus: 'quotation',
        createdAt: '2026-12-05T13:29:58',
        userName: 'Cashier',
        items: sale.items,
      );
      final quoteHtml = PrintService.generateQuotationHtml(
        quotation: quoteSale,
        settings: settings,
      );
      expect(quoteHtml, contains('قیمت نامہ / کوٹیشن'));
      expect(quoteHtml, contains('ممکنہ گاہک / پارٹی کی تفصیلات'));
      expect(quoteHtml, contains('مجاز دستخط'));

      final priceListHtml = PrintService.generatePriceListHtml(
        products: const [],
        settings: settings,
      );
      expect(priceListHtml, contains('ریٹ لسٹ'));
      expect(priceListHtml, contains('پروڈکٹ کا نام'));

      final reportHtml = PrintService.generateReportHtml(
        reportData: const {'totalSales': 19900, 'netProfit': 5000},
        settings: settings,
      );
      expect(reportHtml, contains('ایگزیکٹو مالیاتی اسٹیٹمنٹ'));
      expect(reportHtml, contains('مجموعی منافع'));
    });

    test('PdfExportService generates valid PDF bytes in Urdu mode', () async {
      final settings = BusinessSettings(
        businessName: 'Smart POS Store',
        primaryLanguage: 'ur',
      );
      PosLocalization.setActiveSettings(settings);

      final sale = Sale(
        id: 2,
        invoiceNo: 'INV-2026',
        customerId: 1,
        customerName: 'Walk-in Customer',
        subtotal: 500,
        totalAmount: 500,
        paidAmount: 500,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        saleStatus: 'final',
        createdAt: '2026-12-05T13:30:00',
        userName: 'Cashier',
        items: [
          SaleItem(
            saleId: 2,
            productId: 1,
            productName: 'Solar Cable',
            sku: 'CBL-1',
            unitPrice: 500,
            quantity: 1,
            subtotal: 500,
          ),
        ],
      );

      final salePdf = await PdfExportService.generateSalePdf(
        sale: sale,
        settings: settings,
      );
      expect(salePdf, isNotEmpty);
      expect(String.fromCharCodes(salePdf.take(4)), equals('%PDF'));

      final purchase = Purchase(
        id: 1,
        refNo: 'PO-100',
        supplierName: 'Test Supplier',
        totalAmount: 1000,
        paidAmount: 1000,
        paymentStatus: 'paid',
        status: 'received',
        createdAt: '2026-12-05T13:30:00',
        itemsJson: jsonEncode([
          const PurchaseItem(
            productId: 1,
            productName: 'Solar Cable',
            sku: 'CBL-1',
            purchasePrice: 100,
            quantity: 10,
          ).toMap(),
        ]),
      );

      final purchasePdf = await PdfExportService.generatePurchasePdf(
        purchase: purchase,
        settings: settings,
      );
      expect(purchasePdf, isNotEmpty);
      expect(String.fromCharCodes(purchasePdf.take(4)), equals('%PDF'));
    });
  });
}
