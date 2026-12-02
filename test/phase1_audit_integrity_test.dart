import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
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
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase1_');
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

  group('Phase 1.1: POS, Sales, Returns & Register Fixes', () {
    test('Tax-inclusive SaleReturn does NOT double-refund allocated tax', () {
      final sale = Sale(
        invoiceNo: 'INV-TAXINC-1',
        subtotal: 118.0,
        discount: 0.0,
        taxAmount: 18.0,
        totalAmount: 118.0,
        paidAmount: 118.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        saleStatus: 'final',
        createdAt: DateTime.now().toIso8601String(),
      );
      final incItem = SaleItem(
        saleId: 1,
        productId: 1,
        productName: 'Tax Inclusive Item',
        sku: 'TI-1',
        unitPrice: 118.0,
        quantity: 1.0,
        subtotal: 118.0,
        taxAmount: 18.0,
        taxInclusive: true,
      );
      final excItem = SaleItem(
        saleId: 1,
        productId: 2,
        productName: 'Tax Exclusive Item',
        sku: 'TE-1',
        unitPrice: 100.0,
        quantity: 1.0,
        subtotal: 100.0,
        taxAmount: 18.0,
        taxInclusive: false,
      );

      expect(
        SaleReturn.calculateLineRefundableUnitPrice(sale, incItem, [incItem]),
        closeTo(118.0, 0.001),
      );
      final excSale = Sale(
        invoiceNo: 'INV-TAXEXC-1',
        subtotal: 100.0,
        discount: 0.0,
        taxAmount: 18.0,
        totalAmount: 118.0,
        paidAmount: 118.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        saleStatus: 'final',
        createdAt: DateTime.now().toIso8601String(),
      );
      expect(
        SaleReturn.calculateLineRefundableUnitPrice(
            excSale, excItem, [excItem]),
        closeTo(118.0, 0.001),
      );
    });

    test(
        'CartNotifier handles +/- on negative return lines and preserves per-product taxInclusive',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(cartProvider.notifier);
      final prod = Product(
        id: 10,
        name: 'Inclusive Soap',
        sku: 'SOAP-1',
        barcode: 'SOAP-1',
        purchasePrice: 50,
        sellingPrice: 100,
        stockQuantity: 10,
        taxInclusive: true,
      );

      notifier.addProduct(prod, quantity: -1.0);
      expect(container.read(cartProvider).items.first.taxInclusive, isTrue);
      expect(container.read(cartProvider).items.first.quantity, -1.0);

      // '+' increases return magnitude (-1 -> -2)
      notifier.incrementQuantity(0);
      expect(container.read(cartProvider).items.first.quantity, -2.0);

      // Discrete unit ('Pc'): '-' decreases return magnitude (-2 -> -1 -> removed)
      notifier.decrementQuantity(0);
      expect(container.read(cartProvider).items.first.quantity, -1.0);
      notifier.decrementQuantity(0);
      expect(container.read(cartProvider).items, isEmpty);

      // Fractional unit ('kg'): '-' steps by 0.25 below 1 (-2 -> -1 -> -0.75 -> -0.5 -> -0.25 -> removed)
      final kgProd = Product(
        id: 11,
        name: 'Loose Flour',
        sku: 'FLR-1',
        barcode: 'FLR-1',
        unit: 'kg',
        purchasePrice: 80,
        sellingPrice: 120,
        stockQuantity: 20,
        taxInclusive: true,
      );
      notifier.addProduct(kgProd, quantity: -1.0);
      expect(container.read(cartProvider).items.first.taxInclusive, isTrue);
      notifier.incrementQuantity(0);
      expect(container.read(cartProvider).items.first.quantity, -2.0);
      notifier.decrementQuantity(0);
      expect(container.read(cartProvider).items.first.quantity, -1.0);
      notifier.decrementQuantity(0);
      expect(container.read(cartProvider).items.first.quantity,
          closeTo(-0.75, 0.001));
      notifier.decrementQuantity(0);
      notifier.decrementQuantity(0);
      notifier.decrementQuantity(0);
      expect(container.read(cartProvider).items, isEmpty);
    });

    test(
        'Aggregated stock check blocks split-line overselling and settleSalePayment clamps overpayment',
        () async {
      final prodId = await db.addProduct(
        Product(
          name: 'Cable Roll',
          sku: 'CBL-1',
          barcode: 'CBL-1',
          purchasePrice: 500,
          sellingPrice: 1000,
          stockQuantity: 5,
        ),
      );
      final prod = (await db.getProductById(prodId))!;

      // Two lines of qty 3 each = 6 total > 5 available -> must throw StateError
      await expectLater(
        () => db.createSale(
          sale: Sale(
            invoiceNo: 'INV-AGG-1',
            subtotal: 6000,
            totalAmount: 6000,
            paidAmount: 6000,
            paymentMethod: 'cash',
            paymentStatus: 'paid',
            saleStatus: 'final',
            createdAt: DateTime.now().toIso8601String(),
          ),
          items: [
            CartItem(
                product: prod, quantity: 3, unitPrice: 1000, batchNumber: 'B1'),
            CartItem(
                product: prod, quantity: 3, unitPrice: 1000, batchNumber: 'B2'),
          ],
          enforceStock: true,
        ),
        throwsStateError,
      );

      // Valid credit sale of qty 2 (total 2000, paid 500, due 1500)
      final custId = await db.addContact(
        Contact(name: 'Ali Trader', type: 'customer', balance: 0),
      );
      final created = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-SETTLE-1',
          customerId: custId,
          customerName: 'Ali Trader',
          subtotal: 2000,
          totalAmount: 2000,
          paidAmount: 500,
          paymentMethod: 'cash',
          paymentStatus: 'partial',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [CartItem(product: prod, quantity: 2, unitPrice: 1000)],
        enforceStock: true,
      );

      // Attempt to overpay 5000 on 1500 due -> must clamp to 1500
      await db.settleSalePayment(
        saleId: created.id!,
        amountPaid: 5000,
        paymentMethod: 'cash',
      );
      final settledRow =
          (await db.db.query('sales', where: 'id = ?', whereArgs: [created.id]))
              .first;
      expect(
          (settledRow['paid_amount'] as num).toDouble(), closeTo(2000.0, 0.01));
      expect((settledRow['due_amount'] as num).toDouble(), closeTo(0.0, 0.01));
      final custRow =
          (await db.db.query('contacts', where: 'id = ?', whereArgs: [custId]))
              .first;
      expect((custRow['balance'] as num).toDouble(), closeTo(0.0, 0.01));
    });
  });

  group('Phase 1.2: Purchases, AVCO, GRN & Inventory Valuation Fixes', () {
    test(
        'AVCO excludes free bonus qty from cost numerator and pending cheque purchase does not debit bank',
        () async {
      await db.db.rawUpdate(
        "UPDATE business_settings SET stock_accounting_method = 'AVCO'",
      );
      final bankId = await db.addPaymentAccount(
        PaymentAccount(
          name: 'HBL Current',
          accountNumber: '1234',
          accountType: 'bank',
          openingBalance: 100000,
          currentBalance: 100000,
        ),
      );
      final prodId = await db.addProduct(
        Product(
          name: 'Engine Oil 1L',
          sku: 'OIL-1L',
          barcode: 'OIL-1L',
          purchasePrice: 100,
          sellingPrice: 150,
          stockQuantity: 0,
        ),
      );

      // Buy 10 paid @ Rs 100 + 10 free bonus = 20 units for Rs 1000 -> diluted unit cost = Rs 50
      final items = [
        {
          'product_id': prodId,
          'product_name': 'Engine Oil 1L',
          'sku': 'OIL-1L',
          'quantity': 10.0,
          'bonus_quantity': 10.0,
          'unit_multiplier': 1.0,
          'purchase_price': 100.0,
          'selling_price': 150.0,
          'line_total': 1000.0,
        }
      ];
      await db.createPurchase(
        purchase: Purchase(
          refNo: 'PUR-AVCO-1',
          supplierName: 'Oil Co',
          totalAmount: 1000,
          paidAmount: 1000,
          status: 'received',
          paymentStatus: 'paid',
          paymentMethod: 'cheque',
          paymentAccountId: bankId,
          createdAt: DateTime.now().toIso8601String(),
          purchaseDate: DateTime.now().toIso8601String(),
          itemsJson: jsonEncode(items),
        ),
        items: items,
        chequeNumber: 'CHQ-991',
        bankName: 'HBL',
        chequeDueDate: '2026-12-31',
      );

      final updatedProd = (await db.getProductById(prodId))!;
      expect(updatedProd.stockQuantity, closeTo(20.0, 0.01));
      expect(updatedProd.purchasePrice, closeTo(50.0, 0.01));

      // Bank must NOT be debited while cheque is still pending
      final bankRow = (await db.db
              .query('payment_accounts', where: 'id = ?', whereArgs: [bankId]))
          .first;
      expect((bankRow['current_balance'] as num).toDouble(),
          closeTo(100000.0, 0.01));
    });

    test(
        'Stock valuation & catalog stats exclude manage_stock=0 and negative stock',
        () async {
      await db.addProduct(
        Product(
          name: 'Physical Item',
          sku: 'PHY-1',
          barcode: 'PHY-1',
          purchasePrice: 200,
          sellingPrice: 300,
          stockQuantity: 10,
          manageStock: true,
        ),
      );
      await db.addProduct(
        Product(
          name: 'Consultation Service',
          sku: 'SRV-1',
          barcode: 'SRV-1',
          purchasePrice: 500,
          sellingPrice: 1000,
          stockQuantity: 10,
          manageStock: false,
        ),
      );
      await db.addProduct(
        Product(
          name: 'Oversold Item',
          sku: 'NEG-1',
          barcode: 'NEG-1',
          purchasePrice: 100,
          sellingPrice: 150,
          stockQuantity: -5,
          manageStock: true,
        ),
      );

      final valReport = await db.getStockValuationReport();
      expect(valReport['totalQuantity'], closeTo(10.0, 0.01));
      expect(valReport['stockValueCost'], closeTo(2000.0, 0.01));
      expect(valReport['stockValueRetail'], closeTo(3000.0, 0.01));

      final stats = await db.getProductCatalogStats();
      expect(stats['totalUnits'], closeTo(10.0, 0.01));
      expect(stats['stockValue'], closeTo(2000.0, 0.01));
    });
  });

  group('Phase 1.3: Trial Balance, Expense Cheques, Refunds & Annual Closing',
      () {
    test(
        'Trial Balance does not double-count cash between register and cash account',
        () async {
      // Seed clean cash account & open register
      await db.db.delete('payment_accounts');
      await db.db.delete('cash_registers');
      await db.addPaymentAccount(
        PaymentAccount(
          name: 'Cash in Hand',
          accountNumber: 'CASH-1',
          accountType: 'cash',
          openingBalance: 10000,
          currentBalance: 10000,
        ),
      );
      await db.openRegister('Cashier', 10000);

      final tb = await db.getFinancialTrialBalance();
      // Must be 10000 (canonical cash account), NOT 20000 (double-counted)
      expect(tb['cashInHand'], closeTo(10000.0, 0.01));
    });

    test(
        'Expense cheque clearance deducts bank, bounce reverts expense paid_amount, and expense refund classifies as inflow',
        () async {
      await db.db.delete('payment_accounts');
      final bankId = await db.addPaymentAccount(
        PaymentAccount(
          name: 'Meezan Bank',
          accountNumber: 'MB-1',
          accountType: 'bank',
          openingBalance: 50000,
          currentBalance: 50000,
        ),
      );
      final expId = await db.addExpense(
        Expense(
          title: 'Office Rent',
          category: 'Store Rent',
          amount: 10000,
          paidAmount: 0,
          paymentStatus: 'due',
          refNo: 'EXP-CHQ-1',
          date: DateTime.now().toIso8601String(),
          paymentMethod: 'cheque',
        ),
      );
      // Mark expense paid by pending cheque
      await db.db.update(
        'expenses',
        {'paid_amount': 10000.0, 'payment_status': 'paid'},
        where: 'id = ?',
        whereArgs: [expId],
      );
      final txnId = await db.db.insert('payment_transactions', {
        'transaction_type': 'expense',
        'parent_id': expId,
        'expense_id': expId,
        'contact_name': 'Landlord',
        'payment_method': 'cheque',
        'amount': 10000.0,
        'account_id': bankId,
        'account_name': 'Meezan Bank',
        'transaction_date': DateTime.now().toIso8601String(),
        'ref_no': 'EXP-CHQ-1',
        'cheque_number': 'CHQ-EXP-1',
        'bank_name': 'Meezan Bank',
        'cheque_status': 'pending',
        'created_at': DateTime.now().toIso8601String(),
      });

      // Clear cheque -> must DEDUCT 10,000 from bank (50,000 -> 40,000)
      await db.updateChequeStatus(transactionId: txnId, newStatus: 'cleared');
      var bankBal = ((await db.db.query('payment_accounts',
                  where: 'id = ?', whereArgs: [bankId]))
              .first['current_balance'] as num)
          .toDouble();
      expect(bankBal, closeTo(40000.0, 0.01));

      // Bounce cheque -> must restore bank to 50,000 and revert expense to due
      await db.updateChequeStatus(transactionId: txnId, newStatus: 'bounced');
      bankBal = ((await db.db.query('payment_accounts',
                  where: 'id = ?', whereArgs: [bankId]))
              .first['current_balance'] as num)
          .toDouble();
      expect(bankBal, closeTo(50000.0, 0.01));
      final expRow =
          (await db.db.query('expenses', where: 'id = ?', whereArgs: [expId]))
              .first;
      expect((expRow['paid_amount'] as num).toDouble(), closeTo(0.0, 0.01));
      expect(expRow['payment_status'], 'due');

      // Expense refund logs 'expense_refund' and shows as inflow (debit) in Account Statement
      await db.addExpense(
        Expense(
          title: 'Rent Refund',
          category: 'Store Rent',
          amount: 2500,
          paidAmount: 2500,
          paymentStatus: 'paid',
          refNo: 'EXP-REF-1',
          date: DateTime.now().toIso8601String(),
          paymentMethod: 'bank_transfer',
          isRefund: true,
        ),
      );
      final stmt = await db.getPaymentAccountStatement(
        accountId: bankId,
        accountName: 'Meezan Bank',
      );
      final entries = stmt['entries'] as List<LedgerEntry>;
      final refundEntry = entries.firstWhere((e) => e.refNo == 'EXP-REF-1');
      expect(refundEntry.transactionType, 'expense_refund');
      expect(refundEntry.debit, closeTo(2500.0, 0.01));
      expect(refundEntry.credit, closeTo(0.0, 0.01));
    });

    test('Duplicate financial year closing is blocked', () async {
      final fy = FinancialYear(
        yearTitle: 'Fiscal Year 2026',
        startDate: '2026-01-01',
        endDate: '2026-12-31',
        closingDate: '2026-12-31 23:59:59',
        totalSales: 100000,
        totalPurchases: 50000,
        totalExpenses: 10000,
        netProfit: 40000,
        stockValuation: 20000,
        receivables: 5000,
        payables: 3000,
        closedBy: 'Admin',
        status: 'closed',
      );
      await db.closeFinancialYear(fy);
      await expectLater(() => db.closeFinancialYear(fy), throwsStateError);
    });

    test(
        'Modern POS FIFO locks exact batch COGS (19500 first, then blended 21833.33 across Batch 1 + Batch 2)',
        () async {
      await db.db.rawUpdate(
        "UPDATE business_settings SET stock_accounting_method = 'FIFO'",
      );
      final prodId = await db.addProduct(
        Product(
          name: 'Longi 750W Panel',
          sku: 'LNG-750',
          barcode: 'LNG-750',
          purchasePrice: 19500,
          sellingPrice: 25000,
          stockQuantity: 0,
        ),
      );

      // Batch 1: 2 units @ 19,500
      final batch1Items = [
        {
          'product_id': prodId,
          'product_name': 'Longi 750W Panel',
          'sku': 'LNG-750',
          'quantity': 2.0,
          'unit_multiplier': 1.0,
          'purchase_price': 19500.0,
          'selling_price': 25000.0,
          'batch_number': 'BATCH-OLD',
          'line_total': 39000.0,
        }
      ];
      await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-FIFO-1',
          supplierName: 'Longi PK',
          totalAmount: 39000,
          paidAmount: 39000,
          status: 'received',
          paymentStatus: 'paid',
          paymentMethod: 'cash',
          createdAt: DateTime.now().toIso8601String(),
          purchaseDate: DateTime.now().toIso8601String(),
          itemsJson: jsonEncode(batch1Items),
        ),
        items: batch1Items,
      );

      // Batch 2: 5 units @ 23,000, new market selling price 31,250
      final batch2Items = [
        {
          'product_id': prodId,
          'product_name': 'Longi 750W Panel',
          'sku': 'LNG-750',
          'quantity': 5.0,
          'unit_multiplier': 1.0,
          'purchase_price': 23000.0,
          'selling_price': 31250.0,
          'batch_number': 'BATCH-NEW',
          'line_total': 115000.0,
        }
      ];
      await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-FIFO-2',
          supplierName: 'Longi PK',
          totalAmount: 115000,
          paidAmount: 115000,
          status: 'received',
          paymentStatus: 'paid',
          paymentMethod: 'cash',
          createdAt: DateTime.now().toIso8601String(),
          purchaseDate: DateTime.now().toIso8601String(),
          itemsJson: jsonEncode(batch2Items),
        ),
        items: batch2Items,
      );

      final prod = (await db.getProductById(prodId))!;
      expect(prod.sellingPrice, closeTo(31250.0, 0.01));

      // Sale 1: qty 1 @ 31,250 -> must deduct from BATCH-OLD and lock COGS = 19,500
      final sale1 = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-FIFO-1',
          subtotal: 31250,
          totalAmount: 31250,
          paidAmount: 31250,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [CartItem(product: prod, quantity: 1, unitPrice: 31250)],
        enforceStock: true,
      );
      final s1Items = await db.getSaleItems(sale1.id!);
      expect(s1Items.first.unitCostAtSale, closeTo(19500.0, 0.01));

      // Sale 2: qty 3 @ 31,250 -> 1 remaining from BATCH-OLD (19,500) + 2 from BATCH-NEW (46,000)
      // Blended FIFO unit cost = (19500 + 46000) / 3 = 21833.33
      final sale2 = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-FIFO-2',
          subtotal: 93750,
          totalAmount: 93750,
          paidAmount: 93750,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [CartItem(product: prod, quantity: 3, unitPrice: 31250)],
        enforceStock: true,
      );
      final s2Items = await db.getSaleItems(sale2.id!);
      expect(s2Items.first.unitCostAtSale, closeTo(21833.33, 0.01));
    });
  });
}
