import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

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
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase7_');
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    if (db.db.isOpen) {
      await db.db.close();
    }
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Phase 7: Performance Optimizations & Dead Code Cleanup', () {
    test('getSaleReturns batch-loads items for multiple returns accurately',
        () async {
      final prodId = await db.productRepo.addProduct(Product(
        name: 'Test Milk',
        sku: 'MLK-1',
        barcode: 'MLK-1',
        purchasePrice: 100,
        sellingPrice: 150,
        stockQuantity: 20,
      ));
      final prod = (await db.productRepo.getProductById(prodId))!;

      final sale = await db.salesRepo.createSale(
        sale: Sale(
          invoiceNo: 'INV-P7-1',
          subtotal: 300,
          discount: 0,
          taxAmount: 0,
          totalAmount: 300,
          paidAmount: 300,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [CartItem(product: prod, quantity: 2, unitPrice: 150)],
      );

      await db.salesRepo.addSaleReturn(
        SaleReturn(
          saleId: sale.id!,
          invoiceNo: sale.invoiceNo,
          returnNo: 'SR-P7-001',
          customerName: 'Walk-in',
          totalAmount: 150,
          refundAmount: 150,
          paymentMethod: 'cash',
          reason: 'Damaged',
          date: DateTime.now().toIso8601String(),
          items: [
            SaleReturnItem(
              returnId: 0,
              productId: prodId,
              productName: prod.name,
              sku: prod.sku,
              quantity: 1,
              unitPrice: 150,
              subtotal: 150,
            ),
          ],
        ),
      );

      final returns = await db.salesRepo.getSaleReturns();
      expect(returns.length, 1);
      expect(returns.first.items.length, 1);
      expect(returns.first.items.first.productId, prodId);
    });

    test(
        'getDailySalesTrend filters by SQL date window and excludes soft-deleted sales',
        () async {
      final today = DateTime.now();
      final todayStr =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')} 12:00:00';

      await db.db.insert('sales', {
        'invoice_no': 'INV-TREND-OK',
        'customer_name': 'Walk-in',
        'total_amount': 500.0,
        'paid_amount': 500.0,
        'sale_status': 'final',
        'payment_status': 'paid',
        'payment_method': 'cash',
        'created_at': todayStr,
      });
      await db.db.insert('sales', {
        'invoice_no': 'INV-TREND-DEL',
        'customer_name': 'Walk-in',
        'total_amount': 900.0,
        'paid_amount': 900.0,
        'sale_status': 'final',
        'payment_status': 'paid',
        'payment_method': 'cash',
        'created_at': todayStr,
        'deleted_at': todayStr,
      });

      final trend = await db.reportRepo.getDailySalesTrend(days: 7);
      expect(trend.length, 7);
      final todayEntry = trend.last;
      expect(todayEntry['orderCount'], 1);
      expect(todayEntry['revenue'], 500.0);
    });

    test('Verified dead purchase dialog files have been removed', () {
      expect(
          File('lib/screens/purchases/add_purchase_dialog.dart').existsSync(),
          isFalse);
      expect(
          File('lib/screens/purchases/purchase_receipt_dialog.dart')
              .existsSync(),
          isFalse);
    });
  });
}
