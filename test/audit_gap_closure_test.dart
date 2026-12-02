import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/qulop_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

import '../tool/qulop_vendor_keys.dart';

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
    BaseRepository.enforceStrictUnauthenticatedRbac = false;
    tempDir = Directory.systemTemp.createTempSync('smartpos_gap_closure_');
  });

  tearDown(() async {
    BaseRepository.enforceStrictUnauthenticatedRbac = false;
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

  void loginAdmin() {
    AuthService.switchUser(
      User(
        id: 1,
        name: 'Admin',
        username: 'admin',
        password: 'x',
        role: 'Superadmin',
      ),
    );
  }

  group('Audit Gap Closure Verification', () {
    test(
        'Strict unauthenticated RBAC fails closed for null user while runWithSystemServiceAuth permits LAN API writes',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}rbac_strict.db';
      final db = await DatabaseService.initialize(customPath: dbPath);

      BaseRepository.enforceStrictUnauthenticatedRbac = true;
      AuthService.logout();

      await expectLater(
        () => db.addRestaurantKotOrder({
          'kot_no': 'KOT-001',
          'table_name': 'Table 1',
          'order_type': 'Dine-In',
          'items': '1x Burger',
          'status': 'Cooking',
          'time': '12:00',
          'server_name': 'Waiter',
          'items_json': '[]',
          'created_at': '2026-11-29T12:00:00',
        }),
        throwsStateError,
      );

      final kotId = await BaseRepository.runWithSystemServiceAuth(
        () => db.addRestaurantKotOrder({
          'kot_no': 'KOT-002',
          'table_name': 'Table 2',
          'order_type': 'Dine-In',
          'items': '2x Biryani',
          'status': 'Cooking',
          'time': '12:05',
          'server_name': 'Waiter',
          'items_json': '[]',
          'created_at': '2026-11-29T12:05:00',
        }),
      );
      expect(kotId, greaterThan(0));
    });

    test(
        'Payment accounts sync across sales, settlements, expenses, and negative exchange bank refunds',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}accounts_sync.db';
      final db = await DatabaseService.initialize(customPath: dbPath);
      loginAdmin();

      // Isolate from pre-seeded demo payment accounts so bankId is deterministic
      await db.db.delete('payment_accounts');

      final cashAcc = PaymentAccount(
        name: 'Main Cash Till',
        accountNumber: 'CASH-01',
        accountType: 'cash',
        openingBalance: 1000.0,
        currentBalance: 1000.0,
      );
      final cashId = await db.addPaymentAccount(cashAcc);

      final bankAcc = PaymentAccount(
        name: 'Bank Account',
        accountNumber: 'PK-BANK-1',
        accountType: 'bank',
        openingBalance: 5000.0,
        currentBalance: 5000.0,
      );
      final bankId = await db.addPaymentAccount(bankAcc);

      final prodId = await db.addProduct(Product(
        name: 'Solar Inverter',
        sku: 'INV-5KW',
        barcode: 'INV-5KW',
        purchasePrice: 400.0,
        sellingPrice: 600.0,
        stockQuantity: 10.0,
      ));
      final product = (await db.getProductById(prodId))!;

      final custId = await db.addContact(Contact(
        type: 'customer',
        name: 'Bilal Traders',
        phone: '03001234567',
      ));

      // 1. Bank sale (500 paid of 600)
      final sale = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-ACC-1',
          customerId: custId,
          customerName: 'Bilal Traders',
          subtotal: 600.0,
          totalAmount: 600.0,
          paidAmount: 500.0,
          paymentMethod: 'bank_transfer',
          paymentStatus: 'partial',
          saleStatus: 'final',
          createdAt: '2026-11-20 10:00:00',
        ),
        items: [CartItem(product: product, quantity: 1.0, unitPrice: 600.0)],
        enforceStock: false,
      );

      final bankAfterSale =
          (await db.getPaymentAccounts()).firstWhere((a) => a.id == bankId);
      expect(bankAfterSale.currentBalance, closeTo(5500.0, 0.01));

      final salePts = await db.db.query(
        'payment_transactions',
        where: "transaction_type = 'sale' AND parent_id = ?",
        whereArgs: [sale.id],
      );
      expect(salePts.length, 1);
      expect(salePts.first['account_id'], bankId);

      // 2. Settle remaining 100 via bank_transfer
      await db.salesRepo.settleSalePayment(
        saleId: sale.id!,
        amountPaid: 100.0,
        paymentMethod: 'bank_transfer',
      );
      final bankAfterSettle =
          (await db.getPaymentAccounts()).firstWhere((a) => a.id == bankId);
      expect(bankAfterSettle.currentBalance, closeTo(5600.0, 0.01));

      // 3. Expense paid from bank with custom paidOn
      final expId = await db.addExpense(
        Expense(
          title: 'Internet Fiber',
          category: 'Utilities',
          amount: 200.0,
          paidAmount: 200.0,
          refNo: 'EXP-ACC-1',
          date: '2026-11-20 11:00:00',
          paymentMethod: 'bank_transfer',
        ),
        paidOn: '2026-11-21 09:30:00',
        accountName: 'Bank Account',
      );
      final bankAfterExp =
          (await db.getPaymentAccounts()).firstWhere((a) => a.id == bankId);
      expect(bankAfterExp.currentBalance, closeTo(5400.0, 0.01));

      final expPts = await db.db.query(
        'payment_transactions',
        where: 'expense_id = ?',
        whereArgs: [expId],
      );
      expect(expPts.length, 1);
      expect(expPts.first['account_id'], bankId);
      expect(expPts.first['transaction_date'], '2026-11-21 09:30:00');

      // 4. Deleting the expense restores the bank account balance
      await db.deleteExpense(expId);
      final bankAfterDel =
          (await db.getPaymentAccounts()).firstWhere((a) => a.id == bankId);
      expect(bankAfterDel.currentBalance, closeTo(5600.0, 0.01));

      // 5. Negative exchange cart refund via bank_transfer debits bank account
      await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-EXCH-1',
          customerId: custId,
          customerName: 'Bilal Traders',
          subtotal: -150.0,
          totalAmount: 0.0,
          paidAmount: 0.0,
          paymentMethod: 'bank_transfer',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: '2026-11-22 10:00:00',
        ),
        items: [CartItem(product: product, quantity: -1.0, unitPrice: 150.0)],
        enforceStock: false,
        netExchangeRefund: 150.0,
        exchangeRefundMethod: 'bank_transfer',
      );
      final bankAfterExch =
          (await db.getPaymentAccounts()).firstWhere((a) => a.id == bankId);
      expect(bankAfterExch.currentBalance, closeTo(5450.0, 0.01));
      expect(cashId, greaterThan(0));
    });

    test(
        'Fiscal lock date blocks backdated mutations across repos and partial purchases appear in supplier ledger',
        () async {
      final dbPath = '${tempDir.path}${Platform.pathSeparator}fiscal_lock.db';
      final db = await DatabaseService.initialize(customPath: dbPath);
      loginAdmin();

      final suppId = await db.addContact(Contact(
        type: 'supplier',
        name: 'Lahore Pharma Dist',
        phone: '03211234567',
      ));

      final prodId = await db.addProduct(Product(
        name: 'Paracetamol Box',
        sku: 'PARA-1',
        barcode: 'PARA-1',
        purchasePrice: 50.0,
        sellingPrice: 80.0,
        stockQuantity: 0.0,
        description: 'Pain relief 500mg pack',
        subCategory: 'Analgesics',
      ));

      // Verify description & subCategory persistence
      final fetchedProd = await db.getProductById(prodId);
      expect(fetchedProd, isNotNull);
      expect(fetchedProd!.description, 'Pain relief 500mg pack');
      expect(fetchedProd.subCategory, 'Analgesics');

      // Record a PARTIAL status purchase and verify supplier ledger includes it
      await db.createPurchase(
        purchase: Purchase(
          refNo: 'PO-PART-1',
          supplierId: suppId,
          supplierName: 'Lahore Pharma Dist',
          createdAt: '2026-02-15 10:00:00',
          totalAmount: 500.0,
          paidAmount: 200.0,
          status: 'partial',
          paymentStatus: 'partial',
        ),
        items: [
          {
            'product_id': prodId,
            'quantity': 10.0,
            'purchase_price': 50.0,
            'selling_price': 80.0,
          }
        ],
      );

      final ledger = await db.getContactLedger(
        contactId: suppId,
        contactType: 'supplier',
      );
      final entries = ledger['entries'] as List<dynamic>;
      expect(
        entries.any((e) =>
            (e is LedgerEntry ? e.refNo : (e as Map)['refNo']) == 'PO-PART-1'),
        isTrue,
      );

      // Close FY ending 2025-12-31 -> sets fiscal_lock_date = '2025-12-31'
      await db.accountingRepo.closeFinancialYear(
        FinancialYear(
          yearTitle: 'FY 2025',
          startDate: '2025-01-01',
          endDate: '2025-12-31',
          closingDate: '2026-01-02T00:00:00',
          totalSales: 1000.0,
          totalPurchases: 400.0,
          totalExpenses: 100.0,
          netProfit: 500.0,
          stockValuation: 200.0,
          receivables: 0.0,
          payables: 0.0,
          closedBy: 'Admin',
        ),
      );
      final updatedSettings = await db.getBusinessSettings();
      expect(updatedSettings.fiscalLockDate, '2025-12-31');

      // Backdated sale & expense on or before 2025-12-31 must fail!
      await expectLater(
        () => db.addExpense(
          Expense(
            category: 'Rent',
            amount: 100.0,
            refNo: 'EXP-LOCK-1',
            date: '2025-12-31 15:00:00',
          ),
        ),
        throwsStateError,
      );
      await expectLater(
        () => db.createSale(
          sale: Sale(
            invoiceNo: 'INV-LOCK-1',
            subtotal: 80.0,
            totalAmount: 80.0,
            paidAmount: 80.0,
            saleStatus: 'final',
            createdAt: '2025-12-15 10:00:00',
          ),
          items: [
            CartItem(product: fetchedProd, quantity: 1.0, unitPrice: 80.0)
          ],
          enforceStock: false,
        ),
        throwsStateError,
      );

      // Recurring expense generator creates missed occurrences automatically
      await db.addExpense(
        Expense(
          title: 'Monthly Shop Rent',
          category: 'Rent',
          amount: 1000.0,
          paidAmount: 0.0,
          paymentStatus: 'due',
          refNo: 'EXP-REC-BASE',
          date: '2026-01-05 09:00:00',
          isRecurring: true,
          recurringInterval: 1,
          recurringUnit: 'Months',
          recurringRepetitions: 2,
        ),
      );
      final generated = await db.processDueRecurringExpenses(
        asOfDate: DateTime(2026, 3, 10),
      );
      expect(generated, 2);

      // Register openRegister persists shift note
      await db.openRegister('Admin', 500.0, note: 'Morning Drawer Float');
      final activeReg = await db.getActiveRegister();
      expect(activeReg, isNotNull);
      expect(activeReg!.note, 'Morning Drawer Float');
    });

    test(
        'QulopService verifies asymmetric ECDSA P-256 vendor keys and rejects forged/upgraded TRL signatures',
        () async {
      final commercialKey = QulopService.generatePurchaseKey(
        macAddress: 'ANY',
        clientName: 'Signed Enterprise',
        tierCode: 'YRL',
        enabledFeatures: const ['pos', 'expenses'],
        ecdsaPrivateKeyDHex: kQulopVendorPrivateKeyHex,
      );
      expect(commercialKey, startsWith('QULOP-YRL-'));

      final verified = await QulopService.verifyQulopKey(commercialKey);
      expect(verified.isValid, isTrue);
      expect(verified.tier, QulopTier.yearly);
      expect(verified.isFullFeatured, isFalse);

      // Tampering payload must invalidate ECDSA signature
      final parts = commercialKey.split('-');
      expect(parts.length, 4);
      final forged =
          '${parts[0]}-${parts[1]}-${parts[2]}-${parts[3].substring(0, parts[3].length - 2)}AA';
      final forgedResult = await QulopService.verifyQulopKey(forged);
      expect(forgedResult.isValid, isFalse);

      // Full wildcard package marks isFullFeatured = true
      final fullKey = QulopService.generatePurchaseKey(
        macAddress: 'ANY',
        clientName: 'Full Enterprise',
        tierCode: 'LFT',
        enabledFeatures: const ['*'],
        ecdsaPrivateKeyDHex: kQulopVendorPrivateKeyHex,
      );
      final verifiedFull = await QulopService.verifyQulopKey(fullKey);
      expect(verifiedFull.isValid, isTrue);
      expect(verifiedFull.isFullFeatured, isTrue);

      // Self-issued trial cannot be renamed into YRL
      final trlKey = QulopService.generatePurchaseKey(
        macAddress: 'ANY',
        clientName: 'Trial Shop',
        tierCode: 'TRL',
      );
      final upgradedTrl = trlKey.replaceFirst('QULOP-TRL-', 'QULOP-YRL-');
      final upgradedRes = await QulopService.verifyQulopKey(upgradedTrl);
      expect(upgradedRes.isValid, isFalse);
    });
  });
}
