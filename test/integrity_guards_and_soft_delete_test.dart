import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;
  late DatabaseService db;

  setUpAll(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    addTearDown(() => BaseRepository.enforceAccountBalanceGuard = true);
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() async {
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    AuthService.resetSecurityStateForTest();
    tempDir = Directory.systemTemp.createTempSync('smartpos_guards_');
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    await db.db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Default Strict Guards & Soft-Delete Integrity (Schema v26)', () {
    test(
        'Purchase delete, status revert, and downward edit are blocked once stock is sold; unused purchase soft-deletes cleanly',
        () async {
      final prodId = await db.addProduct(
        Product(
          name: 'Solar Inverter 5kW',
          sku: 'INV-5K',
          barcode: 'INV-5K',
          purchasePrice: 100000,
          sellingPrice: 120000,
          stockQuantity: 0,
        ),
      );

      final items = [
        {
          'product_id': prodId,
          'product_name': 'Solar Inverter 5kW',
          'sku': 'INV-5K',
          'quantity': 10.0,
          'unit_multiplier': 1.0,
          'purchase_price': 100000.0,
          'selling_price': 120000.0,
          'line_total': 1000000.0,
        },
      ];
      final poId = await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-GUARD-01',
          supplierName: 'Solar Vendor',
          locationId: 1,
          locationName: 'Main Branch HQ',
          totalAmount: 1000000,
          paidAmount: 1000000,
          status: 'received',
          paymentStatus: 'paid',
          createdAt: DateTime.now().toIso8601String(),
          itemsJson: jsonEncode(items),
        ),
        items: items,
      );

      // Sell 3 units (stock becomes 7)
      final prodForSale = (await db.getProductById(prodId))!;
      await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-GUARD-01',
          customerName: 'Walk-in Customer',
          locationId: 1,
          subtotal: 360000,
          totalAmount: 360000,
          paidAmount: 360000,
          paymentMethod: 'cash',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(
            product: prodForSale,
            quantity: 3,
            unitPrice: 120000,
          ),
        ],
      );

      // 1. Delete must be blocked (would drive stock to -3)
      await expectLater(
        () => db.deletePurchase(poId),
        throwsA(isA<StateError>()),
      );

      // 2. Reverting status received -> pending must also be blocked
      await expectLater(
        () => db.updatePurchaseStatus(poId, 'pending'),
        throwsA(isA<StateError>()),
      );

      // 3. Reducing qty from 10 -> 2 (net reduction 8 > available 7) must be blocked
      final reducedItems = [
        {...items.first, 'quantity': 2.0, 'line_total': 200000.0},
      ];
      await expectLater(
        () => db.updatePurchase(
          purchase: Purchase(
            id: poId,
            refNo: 'PO-GUARD-01',
            supplierName: 'Solar Vendor',
            locationId: 1,
            locationName: 'Main Branch HQ',
            totalAmount: 200000,
            paidAmount: 200000,
            status: 'received',
            paymentStatus: 'paid',
            createdAt: DateTime.now().toIso8601String(),
            itemsJson: jsonEncode(reducedItems),
          ),
          items: reducedItems,
        ),
        throwsA(isA<StateError>()),
      );

      // Stock remains intact at 7
      final intactProd = await db.getProductById(prodId);
      expect(intactProd!.stockQuantity, closeTo(7.0, 0.001));

      // 4. An unused received purchase CAN be deleted -> soft-deleted & stock reversed
      final prod2Id = await db.addProduct(
        Product(
          name: 'Unused Cable Roll',
          sku: 'CBL-01',
          barcode: 'CBL-01',
          purchasePrice: 5000,
          sellingPrice: 6500,
          stockQuantity: 0,
        ),
      );
      final items2 = [
        {
          'product_id': prod2Id,
          'product_name': 'Unused Cable Roll',
          'sku': 'CBL-01',
          'quantity': 5.0,
          'unit_multiplier': 1.0,
          'purchase_price': 5000.0,
          'selling_price': 6500.0,
          'line_total': 25000.0,
        },
      ];
      final po2Id = await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-UNUSED-02',
          supplierName: 'Cable Co',
          locationId: 1,
          locationName: 'Main Branch HQ',
          totalAmount: 25000,
          paidAmount: 25000,
          status: 'received',
          paymentStatus: 'paid',
          createdAt: DateTime.now().toIso8601String(),
          itemsJson: jsonEncode(items2),
        ),
        items: items2,
      );

      final deleted = await db.deletePurchase(po2Id);
      expect(deleted, isTrue);

      // Reversed stock to 0, hidden from active purchases, preserved in DB with deleted_at
      expect((await db.getProductById(prod2Id))!.stockQuantity,
          closeTo(0.0, 0.001));
      final activePurchases = await db.getPurchases();
      expect(activePurchases.any((p) => p.id == po2Id), isFalse);
      final rawRows =
          await db.db.query('purchases', where: 'id = ?', whereArgs: [po2Id]);
      expect(rawRows.length, 1);
      expect(rawRows.first['deleted_at'], isNotNull);
    });

    test(
        'Sale delete blocks when linked to sale return or closed register, and soft-deletes otherwise',
        () async {
      final prodId = await db.addProduct(
        Product(
          name: 'Battery 200Ah',
          sku: 'BAT-200',
          barcode: 'BAT-200',
          purchasePrice: 30000,
          sellingPrice: 35000,
          stockQuantity: 20,
        ),
      );

      // Open register, make a sale, close register -> deleting sale must be blocked
      final batProd = (await db.getProductById(prodId))!;
      await db.openRegister('Cashier A', 10000);
      final reg = await db.getActiveRegister();
      final saleClosed = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-CLOSED-SHIFT',
          customerName: 'Walk-in Customer',
          locationId: 1,
          cashRegisterId: reg!.id,
          subtotal: 35000,
          totalAmount: 35000,
          paidAmount: 35000,
          paymentMethod: 'cash',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(
            product: batProd,
            quantity: 1,
            unitPrice: 35000,
          ),
        ],
      );
      final saleClosedId = saleClosed.id!;
      await db.closeRegister(reg.id!, 45000, 'Shift closed');

      await expectLater(
        () => db.deleteSale(saleClosedId),
        throwsA(isA<StateError>()),
      );

      // Open fresh shift, create sale + sale return -> deleting sale must be blocked
      await db.openRegister('Cashier B', 5000);
      final reg2 = await db.getActiveRegister();
      final saleReturned = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-WITH-RETURN',
          customerName: 'Walk-in Customer',
          locationId: 1,
          cashRegisterId: reg2!.id,
          subtotal: 70000,
          totalAmount: 70000,
          paidAmount: 70000,
          paymentMethod: 'cash',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(
            product: batProd,
            quantity: 2,
            unitPrice: 35000,
          ),
        ],
      );
      final saleReturnedId = saleReturned.id!;
      await db.addSaleReturn(
        SaleReturn(
          returnNo: 'SR-001',
          saleId: saleReturnedId,
          invoiceNo: 'INV-WITH-RETURN',
          customerName: 'Walk-in Customer',
          totalAmount: 35000,
          refundAmount: 35000,
          paymentMethod: 'cash',
          reason: 'Defective',
          date: DateTime.now().toIso8601String(),
          items: [
            SaleReturnItem(
              returnId: 0,
              productId: prodId,
              productName: 'Battery 200Ah',
              quantity: 1,
              unitPrice: 35000,
              subtotal: 35000,
            ),
          ],
        ),
      );
      await expectLater(
        () => db.deleteSale(saleReturnedId),
        throwsA(isA<StateError>()),
      );

      // Clean sale on open register -> soft-deletes, restores stock, excluded from reports
      final cleanSale = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-CLEAN-VOID',
          customerName: 'Walk-in Customer',
          locationId: 1,
          cashRegisterId: reg2.id,
          subtotal: 35000,
          totalAmount: 35000,
          paidAmount: 35000,
          paymentMethod: 'cash',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(
            product: batProd,
            quantity: 1,
            unitPrice: 35000,
          ),
        ],
      );
      final cleanSaleId = cleanSale.id!;
      await db.deleteSale(cleanSaleId);
      final activeSales = await db.getSales();
      expect(activeSales.any((s) => s.id == cleanSaleId), isFalse);
      final rawSale =
          await db.db.query('sales', where: 'id = ?', whereArgs: [cleanSaleId]);
      expect(rawSale.length, 1);
      expect(rawSale.first['deleted_at'], isNotNull);
    });

    test(
        'Expense, User, Contact, and Product guards & soft-delete work as expected',
        () async {
      // Expense on closed register blocked; open register soft-deletes
      await db.openRegister('Cashier', 5000);
      final reg = await db.getActiveRegister();
      final closedExpId = await db.addExpense(
        Expense(
          title: 'Tea & Snacks',
          category: 'Office',
          amount: 500,
          paidAmount: 500,
          paymentMethod: 'cash',
          date: DateTime.now().toIso8601String(),
          refNo: 'EXP-CLOSED-1',
        ),
      );
      await db.closeRegister(reg!.id!, 4500, 'Done');
      await expectLater(
        () => db.deleteExpense(closedExpId),
        throwsA(isA<StateError>()),
      );

      final openExpId = await db.addExpense(
        Expense(
          title: 'Courier',
          category: 'Logistics',
          amount: 300,
          paidAmount: 300,
          paymentMethod: 'cash',
          date: DateTime.now().toIso8601String(),
          refNo: 'EXP-OPEN-2',
        ),
      );
      await db.deleteExpense(openExpId);
      expect((await db.getExpenses()).any((e) => e.id == openExpId), isFalse);
      final rawExp = await db.db
          .query('expenses', where: 'id = ?', whereArgs: [openExpId]);
      expect(rawExp.first['deleted_at'], isNotNull);

      // User soft-delete preserves row and marks inactive
      final cashierId = await db.addUser(
        User(
          name: 'Test Cashier',
          username: 'cashier_softdel',
          password: 'Password@123',
          role: 'cashier',
          status: 'active',
        ),
      );
      await db.deleteUser(cashierId);
      expect((await db.getUsers()).any((u) => u.id == cashierId), isFalse);
      final rawUser =
          await db.db.query('users', where: 'id = ?', whereArgs: [cashierId]);
      expect(rawUser.first['deleted_at'], isNotNull);
      expect(rawUser.first['status'], 'inactive');

      // Contact guards (non-zero balance blocked; 0 balance soft-deletes)
      final debtorId = await db.addContact(
        Contact(
          type: 'customer',
          name: 'Debtor Ali',
          phone: '03001112233',
          openingBalance: 1500,
          balance: 1500,
        ),
      );
      await expectLater(
        () => db.deleteContact(debtorId),
        throwsA(isA<StateError>()),
      );

      final clearCustId = await db.addContact(
        Contact(
          type: 'customer',
          name: 'Clear Customer',
          phone: '03009998877',
          balance: 0,
        ),
      );
      await db.deleteContact(clearCustId);
      expect(
          (await db.getContacts(type: 'customer'))
              .any((c) => c.id == clearCustId),
          isFalse);
      final rawCust = await db.db
          .query('contacts', where: 'id = ?', whereArgs: [clearCustId]);
      expect(rawCust.first['deleted_at'], isNotNull);

      // Product guards (stock > 0 blocked; stock == 0 soft-deletes)
      final stockedProdId = await db.addProduct(
        Product(
          name: 'Stocked Panel',
          sku: 'STK-1',
          barcode: 'STK-1',
          purchasePrice: 1000,
          sellingPrice: 1200,
          stockQuantity: 5,
        ),
      );
      await expectLater(
        () => db.deleteProduct(stockedProdId),
        throwsA(isA<StateError>()),
      );

      final zeroProdId = await db.addProduct(
        Product(
          name: 'Empty Panel',
          sku: 'EMP-1',
          barcode: 'EMP-1',
          purchasePrice: 1000,
          sellingPrice: 1200,
          stockQuantity: 0,
        ),
      );
      await db.deleteProduct(zeroProdId);
      expect(await db.getProductById(zeroProdId), isNull);
      final rawProd = await db.db
          .query('products', where: 'id = ?', whereArgs: [zeroProdId]);
      expect(rawProd.first['deleted_at'], isNotNull);
    });
  });
}
