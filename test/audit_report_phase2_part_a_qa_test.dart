import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
    DatabaseService.suppressSync = true;
  });

  setUp(() {
    AuthService.resetSecurityStateForTest();
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase2a_qa_');
    AuthService.switchUser(
      User(
        id: 1,
        name: 'Owner',
        username: 'owner',
        password: 'x',
        role: 'Superadmin',
      ),
    );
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

  group('Phase 2 Part A — High-Value Retail Features QA', () {
    test(
        '1. Immutable unit_cost_at_sale COGS snapshot isolates historical P&L and returns from later cost changes',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}cogs_snap.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      final prodId = await db.addProduct(
        Product(
          name: 'Solar Inverter 5kW',
          sku: 'INV-5KW',
          barcode: '890111222333',
          purchasePrice: 100.00,
          sellingPrice: 160.00,
          stockQuantity: 20.0,
        ),
      );
      final prod = (await db.getProductById(prodId))!;
      final todayStr = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());

      // Sell 5 units when cost = 100.00 -> historical COGS = 500.00
      final createdSale = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-COGS-01',
          subtotal: 800.00,
          totalAmount: 800.00,
          paidAmount: 800.00,
          createdAt: todayStr,
        ),
        items: [CartItem(product: prod, quantity: 5.0, unitPrice: 160.00)],
      );
      expect(createdSale.items, isNotNull);
      expect(createdSale.items!.first.unitCostAtSale, closeTo(100.00, 0.001));

      // Supplier raises purchase_price from 100.00 -> 250.00 AFTER the sale
      await db.updateProduct(prod.copyWith(purchasePrice: 250.00));

      // Historical P&L & Dashboard MUST still report COGS = 500.00 (NOT 1,250.00!)
      final pnlBeforeReturn = await db.reportRepo.getProfitAndLossReport(
        startDate: DateTime.now(),
        endDate: DateTime.now(),
      );
      expect(pnlBeforeReturn['cogs'], closeTo(500.00, 0.01));
      expect(pnlBeforeReturn['grossProfit'], closeTo(300.00, 0.01));

      final dash = await db.reportRepo.getDashboardMetrics(
        startDate: DateTime.now(),
        endDate: DateTime.now(),
        forceRefresh: true,
      );
      expect(dash['cogs'], closeTo(500.00, 0.01));

      // Return 2 units linked to original sale_item_id -> return COGS offset = 2 * 100 = 200.00 -> net COGS = 300.00
      final savedItems = await db.salesRepo.getSaleItems(createdSale.id!);
      await db.addSaleReturn(
        SaleReturn(
          returnNo: 'RET-COGS-01',
          saleId: createdSale.id!,
          invoiceNo: createdSale.invoiceNo,
          customerName: 'Walk-in Customer',
          totalAmount: 320.00,
          refundAmount: 320.00,
          paymentMethod: 'cash',
          date: todayStr,
          items: [
            SaleReturnItem(
              returnId: 0,
              saleItemId: savedItems.first.id,
              productId: prodId,
              productName: prod.name,
              sku: prod.sku,
              unitPrice: 160.00,
              quantity: 2.0,
              subtotal: 320.00,
            ),
          ],
        ),
      );

      final pnlAfterReturn = await db.reportRepo.getProfitAndLossReport(
        startDate: DateTime.now(),
        endDate: DateTime.now(),
      );
      expect(pnlAfterReturn['cogs'], closeTo(300.00, 0.01));
    });

    test(
        '2. Tax-inclusive pricing mode extracts GST/TaxGroup without double-charging grandTotal',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      final itemProd = Product(
        id: 10,
        name: 'Tax-Inclusive Tea Pack',
        sku: 'TEA-115',
        barcode: 'TEA-115',
        purchasePrice: 70.0,
        sellingPrice: 115.0,
        stockQuantity: 50.0,
        taxInclusive: true,
      );

      notifier.setTaxInclusive(true);
      notifier.applyTaxRate(TaxRate(id: 1, name: 'GST', amount: 15.0));
      notifier.addProduct(itemProd, quantity: 2.0); // Gross = 230.00

      final st = container.read(cartProvider);
      expect(st.isTaxInclusive, isTrue);
      expect(st.subtotal, closeTo(230.00, 0.01));
      // Extracted 15% inclusive tax on 230.00 = 230 * 15 / 115 = 30.00
      expect(st.orderTax, closeTo(30.00, 0.01));
      expect(st.taxableSubtotal, closeTo(200.00, 0.01));
      // Customer pays 230.00 (NOT 260.00!)
      expect(st.grandTotal, closeTo(230.00, 0.01));
      expect(st.items.first.netTaxAmount, closeTo(30.00, 0.01));
      expect(st.items.first.taxInclusive, isTrue);
    });

    test(
        '3. Cash Register Cash-In / Safe-Drop movements reconcile accurately on Z-Report',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}reg_moves.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      await db.openRegister('Shift Cashier', 1000.00);
      final openReg = (await db.getActiveRegister())!;

      // Top up +500 float & drop -300 to safe -> expected drawer cash = 1,200.00
      await db.recordRegisterCashMovement(
        registerId: openReg.id,
        type: 'cash_in',
        amount: 500.00,
        reason: 'Morning change float',
      );
      await db.recordRegisterCashMovement(
        registerId: openReg.id,
        type: 'cash_out',
        amount: 300.00,
        reason: 'Midday safe drop',
      );

      final updatedReg = (await db.getActiveRegister())!;
      expect(updatedReg.totalCashIn, closeTo(500.00, 0.01));
      expect(updatedReg.totalCashOut, closeTo(300.00, 0.01));
      expect(updatedReg.totalCashInRegister, closeTo(1200.00, 0.01));

      final movements = await db.getRegisterCashMovements(openReg.id!);
      expect(movements.length, 2);

      // Blind close with 1,180.00 physical cash -> -20.00 shortage
      await db.closeRegister(openReg.id!, 1180.00, 'Blind shift count');
      final report = await db.reportRepo.getRegisterReport(status: 'closed');
      final closedRow = report.firstWhere((r) => r['id'] == openReg.id);
      expect(closedRow['expected_cash'], closeTo(1200.00, 0.01));
      expect(closedRow['difference'], closeTo(-20.00, 0.01));
    });

    test(
        '4. Physical barcode cycle count posts atomic shrinkage & surplus adjustments',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}cycle_count.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      final idA = await db.addProduct(
        Product(
          name: 'Item A',
          sku: 'SKU-A',
          barcode: 'BC-A',
          purchasePrice: 100.00,
          sellingPrice: 150.00,
          stockQuantity: 50.0,
        ),
      );
      final idB = await db.addProduct(
        Product(
          name: 'Item B',
          sku: 'SKU-B',
          barcode: 'BC-B',
          purchasePrice: 200.00,
          sellingPrice: 300.00,
          stockQuantity: 10.0,
        ),
      );

      final res = await db.submitPhysicalStockCount(
        countedQuantities: {
          idA: 47.0, // -3 shrinkage = 300.00 loss
          idB: 14.0, // +4 surplus = 800.00 found stock
        },
        locationId: 1,
      );

      expect(res['adjustedCount'], 2);
      expect(res['shrinkageCount'], 1);
      expect(res['surplusCount'], 1);
      expect(res['shrinkageCost'], closeTo(300.00, 0.01));
      expect(res['surplusCost'], closeTo(800.00, 0.01));

      expect(
          (await db.getProductById(idA))!.stockQuantity, closeTo(47.0, 0.01));
      expect(
          (await db.getProductById(idB))!.stockQuantity, closeTo(14.0, 0.01));
      expect((await db.getProductLocationStocks(idA))[1], closeTo(47.0, 0.01));
      expect((await db.getProductLocationStocks(idB))[1], closeTo(14.0, 0.01));

      // P&L counts only shrinkage (300.00) as stock loss, NOT surplus!
      final pnl = await db.reportRepo.getProfitAndLossReport(
        startDate: DateTime.now(),
        endDate: DateTime.now(),
      );
      expect(pnl['netProfit'], closeTo(-300.00, 0.01));
    });

    test(
        '5. Selling Price Group matrix auto-prices POS cart items and multi-unit conversions',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}spg_matrix.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      final spgId = await db.productRepo.addSellingPriceGroup(
        SellingPriceGroup(
          name: 'Distributor Matrix',
          description: 'Special matrix rates',
        ),
      );
      final prodId = await db.addProduct(
        Product(
          name: 'LED Bulb 12W',
          sku: 'LED-12W',
          barcode: 'LED-12W',
          purchasePrice: 180.0,
          sellingPrice: 300.0,
          stockQuantity: 100.0,
        ),
      );
      await db.saveProductGroupPricesBatch(spgId, {prodId: 245.00});
      final matrix = await db.getProductPricesForGroup(spgId);
      expect(matrix[prodId], closeTo(245.00, 0.01));

      final prod = (await db.getProductById(prodId))!;
      final distGroup = CustomerGroup(
        id: 77,
        name: 'Distributors',
        priceCalculationType: 'selling_price_group',
        sellingPriceGroupId: spgId,
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(cartProvider.notifier);

      // Add at retail (300.00), then select distributor customer -> auto-reprices to 245.00
      notifier.addProduct(prod, quantity: 2.0);
      expect(container.read(cartProvider).items.first.unitPrice, 300.00);

      notifier.applyCustomerGroup(distGroup, sellingPriceGroupPrices: matrix);
      expect(container.read(cartProvider).items.first.unitPrice, 245.00);
      expect(container.read(cartProvider).grandTotal, closeTo(490.00, 0.01));

      // Switch to 12-pc Box -> 245.00 * 12 = 2,940.00
      notifier.changeItemUnit(0, 'Box', 12.0);
      expect(
        container.read(cartProvider).items.first.unitPrice,
        closeTo(2940.00, 0.01),
      );
    });

    test(
        '6. Khata FIFO 30/60/90+ day aging buckets & balance reconciliation heal drift to 0.00',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}khata_aging.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      final custId = await db.addContact(
        Contact(
          type: 'customer',
          name: 'Al-Madina Traders',
          phone: '03001112233',
          balance: 0.0,
        ),
      );
      final refDate = DateTime(2026, 11, 29, 12, 0, 0);
      String fmtDaysAgo(int d) => DateFormat('yyyy-MM-dd HH:mm:ss')
          .format(refDate.subtract(Duration(days: d)));

      // 4 credit invoices across all 4 aging buckets:
      // 100d: 1,000 | 75d: 800 | 45d: 600 | 10d: 500 -> Total billed = 2,900
      final invoices = [
        ('INV-A100', 100, 1000.0),
        ('INV-A075', 75, 800.0),
        ('INV-A045', 45, 600.0),
        ('INV-A010', 10, 500.0),
      ];
      for (final (invNo, daysAgo, amt) in invoices) {
        await db.createSale(
          sale: Sale(
            invoiceNo: invNo,
            customerId: custId,
            customerName: 'Al-Madina Traders',
            subtotal: amt,
            totalAmount: amt,
            paidAmount: 0.0,
            paymentMethod: 'credit',
            paymentStatus: 'due',
            createdAt: fmtDaysAgo(daysAgo),
          ),
          items: const [],
        );
      }

      // Lump-sum Khata payment of 1,200 -> FIFO clears 1,000 (100d) + 200 of 800 (75d)
      await db.recordContactPayment(
        contactId: custId,
        amount: 1200.00,
        paymentMethod: 'cash',
      );

      final aging = await db.getContactAgingBreakdown(
        contactId: custId,
        contactType: 'customer',
        asOfDate: refDate,
      );
      expect(aging['days90Plus'], closeTo(0.00, 0.01));
      expect(aging['days61To90'], closeTo(600.00, 0.01));
      expect(aging['days31To60'], closeTo(600.00, 0.01));
      expect(aging['current0To30'], closeTo(500.00, 0.01));
      expect(aging['totalOutstanding'], closeTo(1700.00, 0.01));

      // Simulate manual/legacy balance drift (9,999.00 vs true 1,700.00) and reconcile
      await db.db.update(
        'contacts',
        {'balance': 9999.00},
        where: 'id = ?',
        whereArgs: [custId],
      );
      final rec = await db.reconcileContactBalance(custId, applyFix: true);
      expect(rec['storedBalance'], closeTo(9999.00, 0.01));
      expect(rec['calculatedBalance'], closeTo(1700.00, 0.01));
      expect(rec['drift'], closeTo(-8299.00, 0.01));
      expect(rec['wasUpdated'], isTrue);
      expect(
          (await db.getContactById(custId))!.balance, closeTo(1700.00, 0.01));
    });
  });
}
