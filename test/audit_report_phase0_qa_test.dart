import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/core/money.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/backup_update_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/local_api_service.dart';
import 'package:desktop_starter/services/qulop_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    addTearDown(() => BaseRepository.enforceAccountBalanceGuard = true);
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() async {
    await AuthService.logout();
    AuthService.resetSecurityStateForTest();
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    DatabaseService.suppressSync = false;
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase0_qa_');
  });

  tearDown(() async {
    await LocalApiService.instance.stopServer();
    await AuthService.logout();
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

  Future<DatabaseService> openFreshDb(String fileName) async {
    final dbPath = p.join(tempDir.path, fileName);
    await DatabaseService.closeOpenInstanceIfPathMatches(dbPath);
    return DatabaseService.initialize(customPath: dbPath);
  }

  test(
      'QA-01, QA-03 & QA-15: Split payment change netting, negative exchange & installment penny precision',
      () async {
    final db = await openFreshDb('qa_billing.db');
    await db.openRegister('Cashier 1', 1000.0);

    final pId = await db.addProduct(Product(
      name: 'Item X',
      sku: 'ITM-X',
      barcode: '10001',
      purchasePrice: 500.0,
      sellingPrice: 1000.0,
      stockQuantity: 50.0,
    ));
    final prod = (await db.getProductById(pId))!;

    // QA-01: Negative tender rejected
    await expectLater(
      db.createSale(
        sale: Sale(
          invoiceNo: 'INV-NEG-SPLIT',
          customerName: 'Walk-in Customer',
          subtotal: 1000.0,
          totalAmount: 1000.0,
          paidAmount: 1000.0,
          paymentMethod: 'split',
          paymentStatus: 'paid',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [CartItem(product: prod, quantity: 1, unitPrice: 1000.0)],
        splitTenders: const [
          {'method': 'cash', 'amount': 1100.0},
          {'method': 'card', 'amount': -100.0},
        ],
      ),
      throwsStateError,
    );

    // QA-01: Cash 600 + Card 500 on 1,000 bill -> Cash netted to +500, Card +500
    final splitSale = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA01',
        customerName: 'Walk-in Customer',
        subtotal: 1000.0,
        totalAmount: 1000.0,
        paidAmount: 1000.0,
        paymentMethod: 'split',
        paymentStatus: 'paid',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [CartItem(product: prod, quantity: 1, unitPrice: 1000.0)],
      splitTenders: const [
        {'method': 'cash', 'amount': 600.0},
        {'method': 'card', 'amount': 500.0},
      ],
    );
    final regAfterSplit = (await db.getActiveRegister())!;
    expect(regAfterSplit.totalSalesCash, closeTo(500.0, 0.001));
    expect(regAfterSplit.totalSalesCard, closeTo(500.0, 0.001));
    final txSumRows = await db.db.rawQuery(
      'SELECT SUM(amount) as s FROM payment_transactions WHERE transaction_type = ? AND parent_id = ?',
      ['sale', splitSale.id],
    );
    expect((txSumRows.first['s'] as num).toDouble(), closeTo(1000.0, 0.001));

    // QA-03: Negative Exchange Cart (-300.00) via Credit Note reduces customer balance 500 -> 200
    final custId = await db.addContact(Contact(
      type: 'customer',
      name: 'Customer A',
      balance: 500.0,
      openingBalance: 500.0,
    ));
    await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-EXCH-CN',
        customerId: custId,
        customerName: 'Customer A',
        subtotal: -300.0,
        totalAmount: 0.0,
        paidAmount: 0.0,
        paymentMethod: 'credit_note',
        paymentStatus: 'paid',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [
        CartItem(product: prod, quantity: 1, unitPrice: 400.0),
        CartItem(product: prod, quantity: -1, unitPrice: 700.0),
      ],
      netExchangeRefund: 300.0,
      exchangeRefundMethod: 'credit_note',
    );
    expect((await db.getContactById(custId))!.balance, closeTo(200.0, 0.001));

    // QA-15: 100.00 invoice settled via 33.33 + 33.33 + 33.34 -> paid, due_amount = 0.00
    final instSale = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA15',
        customerId: custId,
        customerName: 'Customer A',
        subtotal: 100.0,
        totalAmount: 100.0,
        paidAmount: 0.0,
        paymentMethod: 'credit',
        paymentStatus: 'due',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [CartItem(product: prod, quantity: 1, unitPrice: 100.0)],
    );
    await db.salesRepo.settleSalePayment(
        saleId: instSale.id!, amountPaid: 33.33, paymentMethod: 'cash');
    await db.salesRepo.settleSalePayment(
        saleId: instSale.id!, amountPaid: 33.33, paymentMethod: 'cash');
    await db.salesRepo.settleSalePayment(
        saleId: instSale.id!, amountPaid: 33.34, paymentMethod: 'cash');
    final settledRow =
        (await db.db.query('sales', where: 'id = ?', whereArgs: [instSale.id]))
            .first;
    expect(settledRow['payment_status'], 'paid');
    expect(
        (settledRow['paid_amount'] as num).toDouble(), closeTo(100.0, 0.001));
    expect((settledRow['due_amount'] as num).toDouble(), closeTo(0.0, 0.001));
  });

  test(
      'QA-04, QA-05, QA-06, QA-09 & QA-10: Prorated return math, updateSale, multi-unit cart, SO->Invoice & customer transfer',
      () async {
    final db = await openFreshDb('qa_returns_conversions.db');
    final pId = await db.addProduct(Product(
      name: 'Widget Pro',
      sku: 'WDG-PRO',
      barcode: '20002',
      purchasePrice: 100.0,
      sellingPrice: 500.0,
      stockQuantity: 50.0,
    ));
    final prod = (await db.getProductById(pId))!;

    // QA-06: Multi-unit CartNotifier keeps Box (12x) and Pc (1x) as 2 separate lines
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cartNotifier = container.read(cartProvider.notifier);
    cartNotifier.addProduct(
      prod,
      customUnitPrice: 1200.0,
      selectedUnitName: 'Box',
      unitMultiplier: 12.0,
    );
    cartNotifier.addProduct(
      prod,
      customUnitPrice: 110.0,
      selectedUnitName: 'Pc',
      unitMultiplier: 1.0,
    );
    final cartState = container.read(cartProvider);
    expect(cartState.items.length, 2);
    expect(cartState.subtotal, closeTo(1310.0, 0.001));

    // QA-04: 2 x 500 = 1000, line disc 100 (900), order disc 90 (810), tax 81 -> 891.00; 1 unit refund = 445.50
    final discSale = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA04',
        customerName: 'Walk-in Customer',
        subtotal: 900.0,
        discount: 90.0,
        taxAmount: 81.0,
        taxRate: 10.0,
        totalAmount: 891.0,
        paidAmount: 891.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [
        CartItem(
          product: prod,
          quantity: 2,
          unitPrice: 500.0,
          discount: 100.0,
          discountType: 'fixed',
          discountValue: 100.0,
        ),
      ],
    );
    final saleItems = discSale.items ?? await db.getSaleItems(discSale.id!);
    final lineItem = saleItems.first;
    final unitRefund = SaleReturn.calculateLineRefundableUnitPrice(
      discSale,
      lineItem,
      saleItems,
    );
    expect(unitRefund, closeTo(445.50, 0.001));

    await db.addSaleReturn(SaleReturn(
      returnNo: 'RET-QA04-1',
      saleId: discSale.id!,
      invoiceNo: discSale.invoiceNo,
      customerName: discSale.customerName,
      date: DateTime.now().toIso8601String(),
      totalAmount: unitRefund,
      refundAmount: unitRefund,
      paymentMethod: 'cash',
      items: [
        SaleReturnItem(
          returnId: 0,
          saleItemId: lineItem.id,
          productId: pId,
          productName: prod.name,
          quantity: 1,
          unitPrice: unitRefund,
          subtotal: unitRefund,
        ),
      ],
    ));
    // Over-return of 2 units when only 1 remains must fail
    await expectLater(
      db.addSaleReturn(SaleReturn(
        returnNo: 'RET-QA04-OVER',
        saleId: discSale.id!,
        invoiceNo: discSale.invoiceNo,
        customerName: discSale.customerName,
        date: DateTime.now().toIso8601String(),
        totalAmount: unitRefund * 2,
        refundAmount: unitRefund * 2,
        paymentMethod: 'cash',
        items: [
          SaleReturnItem(
            returnId: 0,
            saleItemId: lineItem.id,
            productId: pId,
            productName: prod.name,
            quantity: 2,
            unitPrice: unitRefund,
            subtotal: unitRefund * 2,
          ),
        ],
      )),
      throwsStateError,
    );

    // QA-05: updateSale hydrates items and adjusts product_locations accurately
    final baseSale = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA05',
        customerName: 'Walk-in Customer',
        locationId: 1,
        subtotal: 1000.0,
        totalAmount: 1000.0,
        paidAmount: 1000.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [CartItem(product: prod, quantity: 2, unitPrice: 500.0)],
    );
    final stockBeforeEdit = (await db.getProductLocationStocks(pId))[1]!;
    final editedSale = await db.updateSale(
      saleId: baseSale.id!,
      sale: Sale(
        invoiceNo: 'INV-QA05',
        customerName: 'Walk-in Customer',
        locationId: 1,
        subtotal: 1500.0,
        totalAmount: 1500.0,
        paidAmount: 1500.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        createdAt: baseSale.createdAt,
      ),
      items: [CartItem(product: prod, quantity: 3, unitPrice: 500.0)],
    );
    expect(editedSale.items, isNotNull);
    expect(editedSale.items!.first.quantity, closeTo(3.0, 0.001));
    final stockAfterEdit = (await db.getProductLocationStocks(pId))[1]!;
    expect(stockBeforeEdit - stockAfterEdit, closeTo(1.0, 0.001));

    // QA-09: Sales Order -> Invoice preserves line discount (950), order tax 17% (161.50), shipping (100) => 1211.50
    final so = await db.createSale(
      sale: Sale(
        invoiceNo: 'SO-QA09',
        customerName: 'Walk-in Customer',
        locationId: 1,
        subtotal: 950.0,
        taxAmount: 161.50,
        taxRate: 17.0,
        shipping: 100.0,
        totalAmount: 1211.50,
        paidAmount: 0.0,
        paymentMethod: 'cash',
        paymentStatus: 'due',
        saleStatus: 'sales_order',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [
        CartItem(
          product: prod,
          quantity: 5,
          unitPrice: 200.0,
          discount: 50.0,
          discountType: 'fixed',
          discountValue: 50.0,
        ),
      ],
    );
    final converted = await db.salesRepo.convertSalesOrderToInvoice(
      orderId: so.id!,
      paymentMethod: 'cash',
      paidAmount: 1211.50,
    );
    expect(converted.subtotal, closeTo(950.0, 0.01));
    expect(converted.taxAmount, closeTo(161.50, 0.01));
    expect(converted.shipping, closeTo(100.0, 0.01));
    expect(converted.totalAmount, closeTo(1211.50, 0.01));

    // QA-10: transferSaleToCustomer deducts old customer A (600 -> 0) and credits B (100 -> 700)
    final custAId = await db
        .addContact(Contact(type: 'customer', name: 'Cust A', balance: 0.0));
    final custBId = await db
        .addContact(Contact(type: 'customer', name: 'Cust B', balance: 100.0));
    final creditSale = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA10',
        customerId: custAId,
        customerName: 'Cust A',
        subtotal: 600.0,
        totalAmount: 600.0,
        paidAmount: 0.0,
        paymentMethod: 'credit',
        paymentStatus: 'due',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [CartItem(product: prod, quantity: 1, unitPrice: 600.0)],
    );
    expect((await db.getContactById(custAId))!.balance, closeTo(600.0, 0.01));
    final custB = (await db.getContactById(custBId))!;
    await db.transferSaleToCustomer(saleId: creditSale.id!, contact: custB);
    expect((await db.getContactById(custAId))!.balance, closeTo(0.0, 0.01));
    expect((await db.getContactById(custBId))!.balance, closeTo(700.0, 0.01));
  });

  test(
      'QA-08, QA-11 & QA-12: Purchase edit/return, cheque lifecycle & contact ledger proof',
      () async {
    final db = await openFreshDb('qa_accounting.db');
    final today = DateTime.now().toIso8601String().substring(0, 10);

    // QA-08: Purchase create, edit, and credit_note return
    final suppId = await db.addContact(
        Contact(type: 'supplier', name: 'Supplier S', balance: 0.0));
    final itemAId = await db.addProduct(Product(
      name: 'Item A',
      sku: 'ITM-A',
      barcode: '30003',
      purchasePrice: 100.0,
      sellingPrice: 200.0,
      stockQuantity: 0.0,
    ));
    final pId = await db.createPurchase(
      purchase: Purchase(
        refNo: 'PO-QA08',
        supplierId: suppId,
        supplierName: 'Supplier S',
        locationId: 1,
        status: 'received',
        paymentStatus: 'partial',
        totalAmount: 1000.0,
        paidAmount: 300.0,
        createdAt: '${today}T09:00:00',
      ),
      items: [
        {
          'product_id': itemAId,
          'product_name': 'Item A',
          'sku': 'ITM-A',
          'quantity': 10.0,
          'unit_cost': 100.0,
          'subtotal': 1000.0,
        }
      ],
    );
    expect((await db.getContactById(suppId))!.balance, closeTo(700.0, 0.01));
    expect(
        (await db.getProductLocationStocks(itemAId))[1], closeTo(10.0, 0.01));

    await db.purchaseRepo.updatePurchase(
      purchase: Purchase(
        id: pId,
        refNo: 'PO-QA08',
        supplierId: suppId,
        supplierName: 'Supplier S',
        locationId: 1,
        status: 'received',
        paymentStatus: 'partial',
        totalAmount: 1200.0,
        paidAmount: 300.0,
        createdAt: '${today}T09:00:00',
      ),
      items: [
        {
          'product_id': itemAId,
          'product_name': 'Item A',
          'sku': 'ITM-A',
          'quantity': 12.0,
          'unit_cost': 100.0,
          'subtotal': 1200.0,
        }
      ],
    );
    expect((await db.getContactById(suppId))!.balance, closeTo(900.0, 0.01));
    expect(
        (await db.getProductLocationStocks(itemAId))[1], closeTo(12.0, 0.01));

    await db.addPurchaseReturn(PurchaseReturn(
      returnNo: 'PRET-QA08',
      purchaseId: pId,
      purchaseRef: 'PO-QA08',
      supplierId: suppId,
      supplierName: 'Supplier S',
      date: '${today}T10:00:00',
      totalAmount: 200.0,
      refundAmount: 200.0,
      refundMethod: 'credit_note',
      items: [
        PurchaseReturnItem(
          returnId: 0,
          productId: itemAId,
          productName: 'Item A',
          sku: 'ITM-A',
          quantity: 2.0,
          unitPrice: 100.0,
          subtotal: 200.0,
        ),
      ],
    ));
    expect((await db.getContactById(suppId))!.balance, closeTo(700.0, 0.01));
    expect(
        (await db.getProductLocationStocks(itemAId))[1], closeTo(10.0, 0.01));

    // QA-11: Bank account = 10,000; Customer cheque bounce restores customer balance; Supplier cheque clear debits bank to 7,500
    final bankId = await db.accountingRepo.addPaymentAccount(PaymentAccount(
      name: 'HBL Corporate',
      accountType: 'bank',
      openingBalance: 10000.0,
      currentBalance: 10000.0,
    ));
    final custCId = await db.addContact(
        Contact(type: 'customer', name: 'Customer C', balance: 1000.0));
    await db.recordContactPayment(
      contactId: custCId,
      amount: 1000.0,
      paymentMethod: 'cheque',
      transactionType: 'customer_payment',
      accountName: 'HBL Corporate',
      chequeNumber: 'CHQ-CUST-1',
      bankName: 'HBL',
      chequeDueDate: today,
    );
    final custChq = (await db.getCheques(search: 'CHQ-CUST-1')).first;
    await db.updateChequeStatus(
        transactionId: custChq.id!, newStatus: 'bounced');
    expect((await db.getContactById(custCId))!.balance, closeTo(1000.0, 0.01));

    final suppS2Id = await db.addContact(
        Contact(type: 'supplier', name: 'Supplier Chq', balance: 2500.0));
    await db.recordContactPayment(
      contactId: suppS2Id,
      amount: 2500.0,
      paymentMethod: 'cheque',
      transactionType: 'supplier_payment',
      accountName: 'HBL Corporate',
      chequeNumber: 'CHQ-SUPP-1',
      bankName: 'HBL',
      chequeDueDate: today,
    );
    final suppChq = (await db.getCheques(search: 'CHQ-SUPP-1')).first;
    await db.updateChequeStatus(
        transactionId: suppChq.id!, newStatus: 'cleared');
    final accounts = await db.accountingRepo.getPaymentAccounts();
    final bankAfter = accounts.firstWhere((a) => a.id == bankId);
    expect(bankAfter.currentBalance, closeTo(7500.0, 0.01));

    // QA-12: Contact Ledger matches contacts.balance (850.00)
    final custDId = await db.addContact(Contact(
      type: 'customer',
      name: 'Customer D',
      openingBalance: 500.0,
      balance: 500.0,
    ));
    final prodA = (await db.getProductById(itemAId))!;
    final saleD = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA12',
        customerId: custDId,
        customerName: 'Customer D',
        subtotal: 1000.0,
        totalAmount: 1000.0,
        paidAmount: 400.0,
        paymentMethod: 'cash',
        paymentStatus: 'partial',
        createdAt: '${today}T12:00:00',
      ),
      items: [CartItem(product: prodA, quantity: 1, unitPrice: 1000.0)],
    );
    // Draft sale excluded from ledger & balance
    await db.createSale(
      sale: Sale(
        invoiceNo: 'DRF-QA12',
        customerId: custDId,
        customerName: 'Customer D',
        subtotal: 9999.0,
        totalAmount: 9999.0,
        paidAmount: 0.0,
        paymentMethod: 'cash',
        paymentStatus: 'due',
        saleStatus: 'draft',
        createdAt: '${today}T12:10:00',
      ),
      items: [CartItem(product: prodA, quantity: 1, unitPrice: 9999.0)],
    );
    // Cash-refunded sale return nets to 0 on customer ledger
    await db.addSaleReturn(SaleReturn(
      returnNo: 'RET-QA12-CASH',
      saleId: saleD.id!,
      invoiceNo: saleD.invoiceNo,
      customerId: custDId,
      customerName: 'Customer D',
      date: '${today}T12:20:00',
      totalAmount: 200.0,
      refundAmount: 200.0,
      paymentMethod: 'cash',
      items: [
        SaleReturnItem(
          returnId: 0,
          productId: itemAId,
          productName: 'Item A',
          quantity: 0.2,
          unitPrice: 1000.0,
          subtotal: 200.0,
        ),
      ],
    ));
    await db.salesRepo.settleSalePayment(
      saleId: saleD.id!,
      amountPaid: 250.0,
      paymentMethod: 'cash',
    );
    final custDAfter = (await db.getContactById(custDId))!;
    expect(custDAfter.balance, closeTo(850.0, 0.01));
    final ledger = await db.getContactLedger(
      contactId: custDId,
      contactType: 'customer',
    );
    expect((ledger['closingBalance'] as num).toDouble(), closeTo(850.0, 0.01));
  });

  test(
      'QA-13: Ex-tax P&L report for Today..Today matches exact net sales, COGS, expenses & shrinkage',
      () async {
    final db = await openFreshDb('qa_pnl_exact.db');
    final now = DateTime.now();
    final today = now.toIso8601String().substring(0, 10);

    final itemPnlId = await db.addProduct(Product(
      name: 'P&L Item',
      sku: 'PNL-01',
      barcode: '40004',
      purchasePrice: 600.0,
      sellingPrice: 1000.0,
      stockQuantity: 20.0,
    ));
    final prodPnl = (await db.getProductById(itemPnlId))!;

    await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA13',
        customerName: 'Walk-in Customer',
        subtotal: 1000.0,
        taxAmount: 100.0,
        taxRate: 10.0,
        totalAmount: 1100.0,
        paidAmount: 1100.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        createdAt: '${today}T12:00:00',
      ),
      items: [CartItem(product: prodPnl, quantity: 1, unitPrice: 1000.0)],
    );

    await db.addExpense(Expense(
      refNo: 'EXP-QA13',
      title: 'Store Electricity',
      category: 'Utilities',
      amount: 150.0,
      paidAmount: 150.0,
      paymentStatus: 'paid',
      paymentMethod: 'cash',
      date: '${today}T13:00:00',
    ));
    await db.createStockAdjustment(StockAdjustment(
      refNo: 'ADJ-SHRINK-QA13',
      locationId: 1,
      locationName: 'Main Branch HQ',
      adjustmentType: 'normal',
      totalAmount: 50.0,
      recoveredAmount: 10.0,
      reason: 'Damaged unit',
      date: '${today}T14:00:00',
      itemsJson: jsonEncode([
        {
          'product_id': itemPnlId,
          'product_name': 'P&L Item',
          'sku': 'PNL-01',
          'quantity': 1.0,
          'unit_price': 50.0,
        }
      ]),
    ));
    final pnl = await db.getProfitAndLossReport(
      startDate: now,
      endDate: now,
    );
    expect((pnl['totalSales'] as num).toDouble(), closeTo(1000.0, 0.01));
    expect((pnl['cogs'] as num).toDouble(), closeTo(600.0, 0.01));
    expect((pnl['grossProfit'] as num).toDouble(), closeTo(400.0, 0.01));
    expect((pnl['totalExpenses'] as num).toDouble(), closeTo(150.0, 0.01));
    expect((pnl['stockAdjustmentLoss'] as num).toDouble(), closeTo(40.0, 0.01));
    expect((pnl['netProfit'] as num).toDouble(), closeTo(210.0, 0.01));
  });

  test(
      'QA-16c, QA-17 & QA-18: LAN waiter auth + KOT persistence, cross-PC passphrase backup/restore & license tier tamper block',
      () async {
    final dbPath = p.join(tempDir.path, 'qa_sync_backup.db');
    final db = await DatabaseService.initialize(customPath: dbPath);

    final settings = await db.getBusinessSettings();
    await db.updateBusinessSettings(
        settings.copyWith(syncApiKey: 'WaiterSecret#2026'));

    final started = await LocalApiService.instance.startServer(port: 0);
    expect(started, isTrue);
    final port = LocalApiService.instance.port;

    final client = HttpClient();
    try {
      // QA-16c: Unauthenticated POST /api/waiter/order -> 401 Unauthorized
      final unauthReq = await client
          .postUrl(Uri.parse('http://127.0.0.1:$port/api/waiter/order'));
      unauthReq.headers.contentType = ContentType.json;
      unauthReq.write(jsonEncode({
        'tableNo': 'Table 3',
        'items': [
          {'id': 1, 'name': 'Biryani', 'qty': 2, 'price': 450}
        ]
      }));
      final unauthRes = await unauthReq.close();
      expect(unauthRes.statusCode, HttpStatus.unauthorized);

      // Authenticated POST /api/waiter/order -> 201 Created + persisted in restaurant_kot_orders
      final authReq = await client
          .postUrl(Uri.parse('http://127.0.0.1:$port/api/waiter/order'));
      authReq.headers.contentType = ContentType.json;
      authReq.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer WaiterSecret#2026');
      authReq.write(jsonEncode({
        'tableNo': 'Table 3',
        'items': [
          {'id': 1, 'name': 'Biryani', 'qty': 2, 'price': 450}
        ]
      }));
      final authRes = await authReq.close();
      expect(authRes.statusCode, HttpStatus.created);
      final kots = await db.db.query('restaurant_kot_orders',
          where: 'table_name = ?', whereArgs: ['Table 3']);
      expect(kots, isNotEmpty);
    } finally {
      client.close();
      await LocalApiService.instance.stopServer();
    }

    // QA-17: Portable passphrase backup on PC A -> clean Credential Store on PC B -> validated restore + corrupt file rejection
    final prodId = await db.addProduct(Product(
      name: 'Portable Backup Item',
      sku: 'PORT-01',
      barcode: '99887766',
      purchasePrice: 50.0,
      sellingPrice: 95.0,
      stockQuantity: 18.0,
    ));
    AuthService.switchUser(User(
      id: 1,
      name: 'Owner',
      username: 'owner',
      password: 'x',
      role: 'superadmin',
    ));

    final backupDir = Directory(p.join(tempDir.path, 'portable_backups'));
    final portableBackup = await BackupUpdateService.instance.createBackup(
      targetDir: backupDir,
      dbPathOverride: dbPath,
      passphrase: 'Store#2026!',
    );
    expect(
      await DatabaseEncryptionService.isPortablePassphraseBackup(
          portableBackup),
      isTrue,
    );

    // Corrupt file restore must fail and leave live DB 100% intact
    final corruptFile = File(p.join(backupDir.path, 'corrupt.db'));
    await corruptFile.writeAsString('NOT_A_VALID_SQLITE_FILE_PAYLOAD_AT_ALL');
    final corruptOk = await BackupUpdateService.instance.restoreFromBackup(
      corruptFile.path,
      dbPathOverride: dbPath,
    );
    expect(corruptOk, isFalse);
    expect((await db.getProductById(prodId))?.name, 'Portable Backup Item');

    // Simulate clean PC B (wipe Credential Store & key cache) and restore into fresh path
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    final pcBDbPath = p.join(tempDir.path, 'pc_b_smart_pos.db');
    BusinessSettings? reloadedSettings;
    final restoredOk = await BackupUpdateService.instance.restoreFromBackup(
      portableBackup.path,
      dbPathOverride: pcBDbPath,
      passphrase: 'Store#2026!',
      onSettingsReloaded: (s) => reloadedSettings = s,
    );
    expect(restoredOk, isTrue);
    expect(reloadedSettings, isNotNull);
    expect(AuthService.isAuthenticated, isFalse);

    final pcBDb = await DatabaseService.initialize(customPath: pcBDbPath);
    expect((await pcBDb.getProductById(prodId))?.name, 'Portable Backup Item');
    expect((await pcBDb.getBusinessSettings()).syncApiKey, 'WaiterSecret#2026');
    await DatabaseService.closeOpenInstanceIfPathMatches(pcBDbPath);

    // QA-18(2): Modifying TRL -> LFT in signed license key fails signature validation
    final mac = await QulopService.getDeviceMacAddress();
    final trlKey = QulopService.generatePurchaseKey(
      macAddress: mac,
      clientName: 'Audit Store',
      tierCode: 'TRL',
    );
    final tamperedLftKey = trlKey.replaceFirst('QULOP-TRL-', 'QULOP-LFT-');
    final tamperedCheck = await QulopService.verifyQulopKey(tamperedLftKey);
    expect(tamperedCheck.isValid, isFalse);
  });

  test(
      'QA-02, QA-07 & QA-14: Odd-cent 50/50 split, multi-location stock transfer & shift-isolated cash register',
      () async {
    // QA-02: 50/50 Split Odd-Cent Rounding (100.01 -> Cash 50.01, Card 50.00, Total 100.01)
    final totalPaisa = Money.toPaisa(100.01);
    final halfPaisa = totalPaisa ~/ 2;
    final cashSplit = Money.fromPaisa(totalPaisa - halfPaisa);
    final cardSplit = Money.fromPaisa(halfPaisa);
    expect(cashSplit, closeTo(50.01, 0.001));
    expect(cardSplit, closeTo(50.00, 0.001));
    expect(Money.round2(cashSplit + cardSplit), closeTo(100.01, 0.001));

    // QA-07: Stock Transfer Multi-Location Integrity (Branch 1 has NO product_locations row yet)
    final db = await openFreshDb('qa07_qa14.db');
    final prodQId = await db.addProduct(Product(
      name: 'QA-07 Transfer Product',
      sku: 'QA07-SKU',
      barcode: 'QA07-SKU',
      purchasePrice: 50.0,
      sellingPrice: 100.0,
      stockQuantity: 100.0,
    ));
    // Simulate legacy product without product_locations row yet (QA-07)
    await db.db.delete(
      'product_locations',
      where: 'product_id = ?',
      whereArgs: [prodQId],
    );
    expect(await db.getProductLocationStocks(prodQId), isEmpty);

    final trfId = await db.createStockTransfer(StockTransfer(
      refNo: 'ST-QA07',
      fromLocationId: 1,
      fromLocationName: 'Branch 1',
      toLocationId: 2,
      toLocationName: 'Branch 2',
      status: 'pending',
      finalTotal: 2000.0,
      date: DateTime.now().toIso8601String(),
      itemsJson: jsonEncode([
        {
          'product_id': prodQId,
          'product_name': 'QA-07 Transfer Product',
          'sku': 'QA07-SKU',
          'quantity': 40.0,
          'unit_price': 50.0,
        }
      ]),
    ));
    expect(await db.updateStockTransferStatus(trfId, 'in_transit'), isTrue);
    expect(
        (await db.getProductById(prodQId))!.stockQuantity, closeTo(60.0, 0.01));
    var locStocks = await db.getProductLocationStocks(prodQId);
    expect(locStocks[1], closeTo(60.0, 0.01));

    expect(await db.updateStockTransferStatus(trfId, 'completed'), isTrue);
    expect((await db.getProductById(prodQId))!.stockQuantity,
        closeTo(100.0, 0.01));
    locStocks = await db.getProductLocationStocks(prodQId);
    expect(locStocks[1], closeTo(60.0, 0.01));
    expect(locStocks[2], closeTo(40.0, 0.01));

    // QA-14: Cash Register Shift Isolation (2 Shifts Same Day)
    await db.openRegister('Cashier Shift 1', 1000.0);
    final reg1 = (await db.getActiveRegister())!;
    await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA14-S1',
        subtotal: 500.0,
        totalAmount: 500.0,
        paidAmount: 500.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: const [],
    );
    final reg1BeforeClose = (await db.getActiveRegister())!;
    expect(reg1BeforeClose.totalCashInRegister, closeTo(1500.0, 0.01));
    await db.closeRegister(reg1.id!, 1500.0, 'Shift 1 closed');

    await db.openRegister('Cashier Shift 2', 1000.0);
    final s2Sale = await db.createSale(
      sale: Sale(
        invoiceNo: 'INV-QA14-S2',
        subtotal: 300.0,
        totalAmount: 300.0,
        paidAmount: 300.0,
        paymentMethod: 'cash',
        paymentStatus: 'paid',
        createdAt: DateTime.now().toIso8601String(),
      ),
      items: [
        CartItem(
          product: (await db.getProductById(prodQId))!,
          quantity: 3,
          unitPrice: 100.0,
        ),
      ],
    );
    await db.addSaleReturn(SaleReturn(
      returnNo: 'RET-QA14',
      saleId: s2Sale.id,
      invoiceNo: 'INV-QA14-S2',
      customerName: 'Walk-in Customer',
      date: DateTime.now().toIso8601String(),
      totalAmount: 100.0,
      refundAmount: 100.0,
      paymentMethod: 'cash',
      items: [
        SaleReturnItem(
          returnId: 0,
          productId: prodQId,
          productName: 'QA-07 Transfer Product',
          quantity: 1,
          unitPrice: 100.0,
          subtotal: 100.0,
        ),
      ],
    ));
    await db.addExpense(Expense(
      refNo: 'EXP-QA14',
      title: 'Shift 2 Petty Cash',
      category: 'Operations',
      amount: 50.0,
      paidAmount: 50.0,
      paymentStatus: 'paid',
      paymentMethod: 'cash',
      date: DateTime.now().toIso8601String(),
    ));

    final reg2Live = (await db.getActiveRegister())!;
    // Shift 2 Expected Cash = 1000 + 300 - 100 - 50 = 1150.00 (Shift 1's 500 excluded)
    expect(reg2Live.totalCashInRegister, closeTo(1150.0, 0.01));
  });
}
