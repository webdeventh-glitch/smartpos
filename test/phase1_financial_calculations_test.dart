import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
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
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase1_calc_');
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

  group('Phase 1.1: Returns, Tax-Inclusive Cart, Bundles & Loyalty', () {
    test(
        'SaleReturn bounds 100%-discounted sales to 0 and preserves exchange positive value',
        () {
      final freeSale = Sale(
        invoiceNo: 'INV-FREE-1',
        subtotal: 100.0,
        discount: 0.0,
        taxAmount: 0.0,
        totalAmount: 0.0,
        paidAmount: 0.0,
        saleStatus: 'final',
        createdAt: DateTime.now().toIso8601String(),
      );
      final freeItem = SaleItem(
        saleId: 1,
        productId: 1,
        productName: 'Promo Gift',
        sku: 'PROMO-1',
        unitPrice: 100.0,
        quantity: 1.0,
        subtotal: 100.0,
      );
      expect(
        SaleReturn.calculateLineRefundableUnitPrice(
            freeSale, freeItem, [freeItem]),
        equals(0.0),
      );

      final exchangeSale = Sale(
        invoiceNo: 'INV-EX-1',
        subtotal: -50.0,
        discount: 0.0,
        taxAmount: 0.0,
        totalAmount: -50.0,
        paidAmount: 0.0,
        saleStatus: 'final',
        createdAt: DateTime.now().toIso8601String(),
      );
      final boughtItem = SaleItem(
        saleId: 2,
        productId: 1,
        productName: 'New Shirt',
        sku: 'SHIRT-NEW',
        unitPrice: 150.0,
        quantity: 1.0,
        subtotal: 150.0,
      );
      final returnedItem = SaleItem(
        saleId: 2,
        productId: 2,
        productName: 'Old Shirt',
        sku: 'SHIRT-OLD',
        unitPrice: 200.0,
        quantity: -1.0,
        subtotal: -200.0,
      );
      expect(
        SaleReturn.calculateLineRefundableUnitPrice(
          exchangeSale,
          boughtItem,
          [boughtItem, returnedItem],
        ),
        closeTo(150.0, 0.01),
      );
    });

    test(
        'CartNotifier mixed inclusive/exclusive tax + loadFromSaved preserves selectedTaxRate',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      final incProd = Product(
        id: 1,
        name: 'Inclusive Soap',
        sku: 'SOAP-I',
        barcode: 'SOAP-I',
        purchasePrice: 80.0,
        sellingPrice: 115.0,
        stockQuantity: 50.0,
        taxInclusive: true,
      );
      final excProd = Product(
        id: 2,
        name: 'Exclusive Brush',
        sku: 'BRUSH-E',
        barcode: 'BRUSH-E',
        purchasePrice: 60.0,
        sellingPrice: 100.0,
        stockQuantity: 50.0,
        taxInclusive: false,
      );
      final gst = TaxRate(id: 5, name: 'GST', amount: 15.0);

      notifier.applyTaxRate(gst);
      notifier.addProduct(incProd, quantity: 1.0); // Rs 115 incl (tax 15)
      notifier.addProduct(excProd, quantity: 1.0); // Rs 100 excl (+15 tax)

      final mixedState = container.read(cartProvider);
      expect(mixedState.orderTax, closeTo(30.0, 0.01));
      expect(mixedState.exclusiveOrderTax, closeTo(15.0, 0.01));
      expect(mixedState.grandTotal, closeTo(230.0, 0.01));

      notifier.loadFromSaved(
        items: [CartItem(product: excProd, quantity: 1.0, unitPrice: 100.0)],
        selectedTaxRate: gst,
        availableTaxRates: [gst],
      );
      expect(container.read(cartProvider).selectedTaxRate?.id, equals(5));
      expect(container.read(cartProvider).orderTax, closeTo(15.0, 0.01));
      notifier.addProduct(excProd, quantity: 1.0);
      expect(container.read(cartProvider).orderTax, closeTo(30.0, 0.01));
    });

    test(
        'Cumulative loyalty points revocation across multiple partial returns + multi-unit remaining return qty',
        () async {
      final custId = await db.addContact(Contact(
        name: 'Loyalty Buyer',
        type: 'customer',
        phone: '03001112233',
        loyaltyPoints: 0.0,
      ));
      final pId = await db.addProduct(Product(
        name: 'Boxed Juice',
        sku: 'JUICE-12',
        barcode: 'JUICE-12',
        unit: 'Pc',
        purchasePrice: 40.0,
        sellingPrice: 100.0,
        stockQuantity: 100.0,
      ));
      final prod = (await db.getProductById(pId))!;

      // Sell 2 Packs of 5 (10 units * 100 = 1000) earning 10 points
      final sale = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-LOY-1',
          customerId: custId,
          customerName: 'Loyalty Buyer',
          subtotal: 1000.0,
          totalAmount: 1000.0,
          paidAmount: 1000.0,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          note: 'Loyalty Rewards: Earned +10 pts',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(
            product: prod,
            quantity: 2.0,
            unitPrice: 500.0,
            selectedUnitName: 'Pack',
            unitMultiplier: 5.0,
          ),
        ],
        pointsEarned: 10,
      );
      final saleItems = await db.getSaleItems(sale.id!);
      final lineId = saleItems.first.id!;

      // Partial return #1: Rs 450 (0.9 Pack = 4.5 base units) -> round(10 * 0.45) = 5 revoked
      await db.addSaleReturn(SaleReturn(
        returnNo: 'RET-LOY-1',
        saleId: sale.id,
        invoiceNo: sale.invoiceNo,
        customerId: custId,
        customerName: 'Loyalty Buyer',
        date: DateTime.now().toIso8601String(),
        totalAmount: 450.0,
        refundAmount: 450.0,
        paymentMethod: 'cash',
        items: [
          SaleReturnItem(
            returnId: 0,
            saleItemId: lineId,
            productId: pId,
            productName: prod.name,
            quantity: 0.9,
            unitMultiplier: 5.0,
            unitPrice: 500.0,
            subtotal: 450.0,
          ),
        ],
      ));

      final retMapAfter1 = await db.getReturnedQuantitiesBySaleItem(sale.id!);
      expect(retMapAfter1[lineId]! / saleItems.first.unitMultiplier,
          closeTo(0.9, 0.001));

      // Partial return #2: Rs 550 (1.1 Pack = 5.5 base units) -> cumulative 10 revoked total
      await db.addSaleReturn(SaleReturn(
        returnNo: 'RET-LOY-2',
        saleId: sale.id,
        invoiceNo: sale.invoiceNo,
        customerId: custId,
        customerName: 'Loyalty Buyer',
        date: DateTime.now().toIso8601String(),
        totalAmount: 550.0,
        refundAmount: 550.0,
        paymentMethod: 'cash',
        items: [
          SaleReturnItem(
            returnId: 0,
            saleItemId: lineId,
            productId: pId,
            productName: prod.name,
            quantity: 1.1,
            unitMultiplier: 5.0,
            unitPrice: 500.0,
            subtotal: 550.0,
          ),
        ],
      ));

      final custAfter = await db.getContactById(custId);
      expect(custAfter!.loyaltyPoints, equals(0.0));
    });

    test(
        'updateSale deducts bundle component batches & restores negative-exchange batches',
        () async {
      final compId = await db.addProduct(Product(
        name: 'Component Battery',
        sku: 'BAT-1',
        barcode: 'BAT-1',
        purchasePrice: 100.0,
        sellingPrice: 150.0,
        stockQuantity: 10.0,
        batchNumber: 'LOT-BAT',
      ));
      await db.db.insert('product_serials_batches', {
        'product_id': compId,
        'product_name': 'Component Battery',
        'sku': 'BAT-1',
        'batch_number': 'LOT-BAT',
        'status': 'in_stock',
        'location_id': 1,
        'purchase_price': 100.0,
        'quantity': 10.0,
        'created_at': DateTime.now().toIso8601String(),
      });

      final retProdId = await db.addProduct(Product(
        name: 'Exchange Charger',
        sku: 'CHG-1',
        barcode: 'CHG-1',
        purchasePrice: 50.0,
        sellingPrice: 80.0,
        stockQuantity: 4.0,
        batchNumber: 'LOT-CHG',
      ));
      await db.db.insert('product_serials_batches', {
        'product_id': retProdId,
        'product_name': 'Exchange Charger',
        'sku': 'CHG-1',
        'batch_number': 'LOT-CHG',
        'status': 'sold',
        'sale_id': 99,
        'location_id': 1,
        'purchase_price': 50.0,
        'quantity': 4.0,
        'created_at': DateTime.now().toIso8601String(),
      });

      final bundleId = await db.addProduct(Product(
        name: 'Solar Combo',
        sku: 'SOLAR-BND',
        barcode: 'SOLAR-BND',
        type: 'combo',
        manageStock: false,
        purchasePrice: 200.0,
        sellingPrice: 300.0,
        stockQuantity: 0.0,
      ));
      await db.db.insert('product_bundles', {
        'parent_product_id': bundleId,
        'sub_product_id': compId,
        'sub_product_name': 'Component Battery',
        'quantity': 2.0,
      });

      final bundleProd = (await db.getProductById(bundleId))!;
      final retProd = (await db.getProductById(retProdId))!;

      final draft = await db.createSale(
        sale: Sale(
          invoiceNo: 'DRF-BND-1',
          subtotal: 220.0,
          totalAmount: 220.0,
          paidAmount: 0.0,
          saleStatus: 'draft',
          paymentStatus: 'due',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(product: bundleProd, quantity: 1.0, unitPrice: 300.0),
          CartItem(
            product: retProd,
            quantity: -1.0,
            unitPrice: 80.0,
            batchNumber: 'LOT-CHG',
          ),
        ],
      );

      await db.updateSale(
        saleId: draft.id!,
        sale: Sale(
          invoiceNo: 'INV-BND-1',
          subtotal: 220.0,
          totalAmount: 220.0,
          paidAmount: 220.0,
          saleStatus: 'final',
          paymentStatus: 'paid',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [
          CartItem(product: bundleProd, quantity: 1.0, unitPrice: 300.0),
          CartItem(
            product: retProd,
            quantity: -1.0,
            unitPrice: 80.0,
            batchNumber: 'LOT-CHG',
          ),
        ],
      );

      final compBatch = (await db.db.query('product_serials_batches',
              where: 'product_id = ?', whereArgs: [compId]))
          .first;
      expect((compBatch['quantity'] as num).toDouble(), closeTo(8.0, 0.01));

      final retBatch = (await db.db.query('product_serials_batches',
              where: 'product_id = ?', whereArgs: [retProdId]))
          .first;
      expect(retBatch['status'], equals('in_stock'));
      expect((retBatch['quantity'] as num).toDouble(), closeTo(5.0, 0.01));
    });
  });

  group('Phase 1.2: Purchases, AVCO, Trial Balance, Reports & Cheques', () {
    test(
        'Partial purchase transitions revert cleanly & cash purchase return credits cash register',
        () async {
      await db.openRegister('Cashier 1', 1000.0);
      await db.db.rawUpdate(
        "UPDATE business_settings SET stock_accounting_method = 'AVCO'",
      );
      final pId = await db.addProduct(Product(
        name: 'Sugar Sack',
        sku: 'SUG-1',
        barcode: 'SUG-1',
        purchasePrice: 100.0,
        sellingPrice: 130.0,
        stockQuantity: 10.0,
      ));
      final supId = await db.addContact(Contact(
        name: 'Sugar Wholesaler',
        type: 'supplier',
      ));

      final poId = await db.createPurchase(
        purchase: Purchase(
          refNo: 'PUR-PART-1',
          supplierId: supId,
          supplierName: 'Sugar Wholesaler',
          createdAt: '2026-12-01 10:00:00',
          totalAmount: 2000.0,
          paidAmount: 0.0,
          status: 'partial',
          paymentStatus: 'due',
        ),
        items: [
          {
            'product_id': pId,
            'quantity': 10.0,
            'received_quantity': 4.0,
            'purchase_price': 200.0,
          }
        ],
      );
      expect(
          (await db.getProductById(pId))!.stockQuantity, closeTo(14.0, 0.01));

      // Revert partial -> ordered must remove the 4 received units & clear received_quantity
      await db.updatePurchaseStatus(poId, 'ordered');
      expect(
          (await db.getProductById(pId))!.stockQuantity, closeTo(10.0, 0.01));

      // Complete ordered -> received adds full 10 units
      await db.updatePurchaseStatus(poId, 'received');
      expect(
          (await db.getProductById(pId))!.stockQuantity, closeTo(20.0, 0.01));

      // Purchase Return with cash refund credits open cash register & reverts AVCO
      await db.addPurchaseReturn(PurchaseReturn(
        returnNo: 'PR-CASH-1',
        purchaseId: poId,
        purchaseRef: 'PUR-PART-1',
        supplierId: supId,
        supplierName: 'Sugar Wholesaler',
        date: '2026-12-02 10:00:00',
        totalAmount: 400.0,
        refundAmount: 400.0,
        refundMethod: 'cash',
        items: [
          PurchaseReturnItem(
            returnId: 0,
            productId: pId,
            productName: 'Sugar Sack',
            quantity: 2.0,
            unitPrice: 200.0,
            subtotal: 400.0,
          ),
        ],
      ));

      final reg = (await db.getActiveRegister())!;
      expect(reg.totalCashIn, closeTo(400.0, 0.01));
      expect(
          (await db.getProductById(pId))!.stockQuantity, closeTo(18.0, 0.01));
      // Reverted AVCO: (20*150 - 2*200)/18 = 2600/18 = 144.4444
      expect((await db.getProductById(pId))!.purchasePrice,
          closeTo(144.4444, 0.001));
    });

    test(
        'Trial Balance balances A=L+E with Output Tax, supplier_refund reconciles, and Annual Closing posts Retained Earnings',
        () async {
      final pId = await db.addProduct(Product(
        name: 'Taxed Phone',
        sku: 'PHN-1',
        barcode: 'PHN-1',
        purchasePrice: 500.0,
        sellingPrice: 1000.0,
        stockQuantity: 5.0,
      ));
      final prod = (await db.getProductById(pId))!;

      await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-TB-1',
          subtotal: 1000.0,
          taxAmount: 170.0,
          totalAmount: 1170.0,
          paidAmount: 1170.0,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: '2026-12-01 11:00:00',
        ),
        items: [
          CartItem(
            product: prod,
            quantity: 1.0,
            unitPrice: 1000.0,
            netTaxAmount: 170.0,
          ),
        ],
      );

      final tb = await db.getFinancialTrialBalance();
      expect(tb['netOutputTax'], closeTo(170.0, 0.01));
      expect(tb['totalLiabilities'], closeTo(170.0, 0.01));
      expect(
        tb['totalAssets'] as double,
        closeTo(
          (tb['totalLiabilities'] as double) + (tb['ownerEquity'] as double),
          0.01,
        ),
      );

      // supplier_refund in reconcilePaymentAccountsFromLedger
      final supId = await db.addContact(Contact(
        name: 'Refund Supplier',
        type: 'supplier',
        balance: -200.0,
      ));
      await db.addContactPayment(ContactPayment(
        contactId: supId,
        contactName: 'Refund Supplier',
        paymentType: 'receive',
        amount: 200.0,
        paymentMethod: 'cash',
        date: '2026-12-01',
        refNo: 'SR-ACC-1',
      ));
      final drifted = await db.reconcilePaymentAccountsFromLedger();
      expect(drifted, equals(0));

      // Annual closing creates Retained Earnings journal entry
      await db.closeFinancialYear(FinancialYear(
        yearTitle: 'FY 2025-2026',
        startDate: '2026-01-01',
        endDate: '2026-11-30',
        closingDate: '2026-11-30',
        totalSales: 1000.0,
        totalPurchases: 0.0,
        totalExpenses: 0.0,
        netProfit: 500.0,
        stockValuation: 2000.0,
        receivables: 0.0,
        payables: 0.0,
        closedBy: 'Auditor',
      ));
      final jvs = await db.getJournalVouchers();
      expect(
        jvs.any((v) =>
            v['creditAcc'] == 'Retained Earnings' &&
            (v['amount'] as num).toDouble() == 500.0),
        isTrue,
      );
    });

    test(
        'Reports scale top products by unitMultiplier, track multi-lot expiry & subtract purchase_returns',
        () async {
      final pId = await db.addProduct(Product(
        name: 'Pack Candy',
        sku: 'CND-1',
        barcode: 'CND-1',
        unit: 'Pc',
        purchasePrice: 10.0,
        sellingPrice: 20.0,
        stockQuantity: 100.0,
      ));
      final prod = (await db.getProductById(pId))!;
      await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-RPT-1',
          subtotal: 200.0,
          totalAmount: 200.0,
          paidAmount: 200.0,
          saleStatus: 'final',
          createdAt: '2026-12-01 12:00:00',
        ),
        items: [
          CartItem(
            product: prod,
            quantity: 2.0,
            unitPrice: 100.0,
            selectedUnitName: 'Box',
            unitMultiplier: 5.0,
          ),
        ],
      );

      final top = await db.getTopSellingProducts();
      expect(top.first['qty'], closeTo(10.0, 0.01));

      await db.db.insert('product_serials_batches', {
        'product_id': pId,
        'product_name': 'Pack Candy',
        'sku': 'CND-1',
        'batch_number': 'LOT-A',
        'expiry_date': '2027-01-15',
        'status': 'in_stock',
        'location_id': 1,
        'purchase_price': 10.0,
        'quantity': 15.0,
        'created_at': DateTime.now().toIso8601String(),
      });
      await db.db.insert('product_serials_batches', {
        'product_id': pId,
        'product_name': 'Pack Candy',
        'sku': 'CND-1',
        'batch_number': 'LOT-B',
        'expiry_date': '2027-03-20',
        'status': 'in_stock',
        'location_id': 1,
        'purchase_price': 10.0,
        'quantity': 25.0,
        'created_at': DateTime.now().toIso8601String(),
      });
      final expiryRows = await db.reportRepo.getStockExpiryReport();
      expect(expiryRows.where((r) => r['product_id'] == pId).length, equals(2));

      final purId = await db.createPurchase(
        purchase: Purchase(
          refNo: 'PUR-COMP-1',
          supplierName: 'Sweet Co',
          createdAt: '2026-12-01 09:00:00',
          totalAmount: 500.0,
          paidAmount: 500.0,
          status: 'received',
          paymentStatus: 'paid',
        ),
        items: [
          {'product_id': pId, 'quantity': 50.0, 'purchase_price': 10.0}
        ],
      );
      await db.addPurchaseReturn(PurchaseReturn(
        returnNo: 'PR-COMP-1',
        purchaseId: purId,
        purchaseRef: 'PUR-COMP-1',
        supplierName: 'Sweet Co',
        date: '2026-12-01 10:00:00',
        totalAmount: 100.0,
        refundAmount: 100.0,
        refundMethod: 'cash',
        items: [
          PurchaseReturnItem(
            returnId: 0,
            productId: pId,
            productName: 'Pack Candy',
            quantity: 10.0,
            unitPrice: 10.0,
            subtotal: 100.0,
          ),
        ],
      ));
      final comp = await db.getComprehensiveBusinessReport();
      expect(comp['totalPurchases'], closeTo(400.0, 0.01));
      expect(comp['totalPurchaseReturn'], closeTo(100.0, 0.01));
    });

    test(
        'Cheque bounce on ordered PO skips supplier payable, refund bounce/reactivate keeps balance consistent, Expense defaults paidAmount & logs account_transactions',
        () async {
      final expDue = Expense.fromMap({
        'category': 'Utilities',
        'amount': 250.0,
        'paid_amount': null,
        'payment_status': 'due',
        'ref_no': 'EXP-DUE-1',
        'date': '2026-12-01',
      });
      expect(expDue.paidAmount, equals(0.0));
      expect(expDue.paymentStatus, equals('due'));

      // Paid expense inserts account_transactions and deletePaymentTransaction clears expense.paid_amount
      final expId = await db.addExpense(Expense(
        category: 'Rent',
        amount: 300.0,
        paidAmount: 300.0,
        refNo: 'EXP-PAID-1',
        date: '2026-12-01',
        paymentMethod: 'cash',
      ));
      final atRows = await db.db.query('account_transactions',
          where: "sub_type = 'expense' AND transaction_id = ?",
          whereArgs: [expId]);
      expect(atRows.length, equals(1));
      final ptRow = (await db.db.query('payment_transactions',
              where: "transaction_type = 'expense' AND parent_id = ?",
              whereArgs: [expId]))
          .first;
      await db.deletePaymentTransaction(ptRow['id'] as int);
      final expAfterDel =
          (await db.db.query('expenses', where: 'id = ?', whereArgs: [expId]))
              .first;
      expect((expAfterDel['paid_amount'] as num).toDouble(), equals(0.0));
      expect(expAfterDel['payment_status'], equals('due'));

      // Ordered PO cheque bounce does NOT add payable to contacts.balance
      final supId = await db.addContact(Contact(
        name: 'PO Cheque Supplier',
        type: 'supplier',
        balance: 0.0,
      ));
      final pId = await db.addProduct(Product(
        name: 'Wire Roll',
        sku: 'WIRE-1',
        barcode: 'WIRE-1',
        purchasePrice: 100.0,
        sellingPrice: 140.0,
        stockQuantity: 10.0,
      ));
      final poId = await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-CHQ-ORD',
          supplierId: supId,
          supplierName: 'PO Cheque Supplier',
          createdAt: '2026-12-01 08:00:00',
          totalAmount: 1000.0,
          paidAmount: 1000.0,
          status: 'ordered',
          paymentStatus: 'paid',
          paymentMethod: 'cheque',
        ),
        items: [
          {'product_id': pId, 'quantity': 10.0, 'purchase_price': 100.0}
        ],
        chequeNumber: 'CHQ-PO-1',
      );
      final poChqTxn = (await db.db.query('payment_transactions',
              where: "transaction_type = 'purchase' AND parent_id = ?",
              whereArgs: [poId]))
          .first;
      await db.updateChequeStatus(
          transactionId: poChqTxn['id'] as int, newStatus: 'bounced');
      expect((await db.getContactById(supId))!.balance, equals(0.0));

      // Customer refund cheque bounce & reactivate preserves contacts.balance
      final custId = await db.addContact(Contact(
        name: 'Refund Customer',
        type: 'customer',
        balance: 0.0,
      ));
      await db.addContactPayment(ContactPayment(
        contactId: custId,
        contactName: 'Refund Customer',
        paymentType: 'pay',
        amount: 500.0,
        paymentMethod: 'cheque',
        date: '2026-12-01',
        refNo: 'REF-CUST-1',
        chequeNumber: 'CHQ-REF-1',
      ));
      expect((await db.getContactById(custId))!.balance, closeTo(500.0, 0.01));
      final refChqTxn = (await db.db.query('payment_transactions',
              where: "transaction_type = 'customer_refund' AND contact_id = ?",
              whereArgs: [custId]))
          .first;
      final chqId = refChqTxn['id'] as int;
      await db.updateChequeStatus(transactionId: chqId, newStatus: 'bounced');
      expect((await db.getContactById(custId))!.balance, closeTo(0.0, 0.01));
      await db.updateChequeStatus(transactionId: chqId, newStatus: 'cleared');
      expect((await db.getContactById(custId))!.balance, closeTo(500.0, 0.01));

      final clearedLedger = await db.db.query('account_transactions',
          where: 'transaction_payment_id = ?', whereArgs: [chqId]);
      expect(clearedLedger.length, equals(1));
      expect(clearedLedger.first['type'], equals('debit'));
    });
  });
}
