import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/pos/register_details_dialog.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/services/thermal_printer_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';
import 'package:desktop_starter/utils/currency_formatter.dart';
import 'package:desktop_starter/utils/input_validators.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Form Validation & Automatic Word Case (Title Case)', () {
    test('InputValidators.phone blocks short/incomplete numbers like 03143',
        () {
      expect(InputValidators.phone(''), isNull); // optional by default
      expect(InputValidators.phone('', required: true), isNotNull);
      expect(InputValidators.phone('0314'), isNotNull);
      expect(InputValidators.phone('03143'), isNotNull);
      expect(InputValidators.phone('123456789'), isNotNull);
      expect(InputValidators.phone('03001234567'), isNull);
      expect(InputValidators.phone('+92 300 1234567'), isNull);
      expect(InputValidators.phone('0300-1234567'), isNull);
      expect(InputValidators.phone('1234567890123456'), isNotNull); // > 15
    });

    test('InputValidators.toTitleCase formats names & titles cleanly', () {
      expect(InputValidators.toTitleCase('haji akbar'), 'Haji Akbar');
      expect(
        InputValidators.toTitleCase('al-madina medicos'),
        'Al-Madina Medicos',
      );
      expect(InputValidators.toTitleCase('vip wholesale'), 'Vip Wholesale');
      expect(InputValidators.toTitleCase('VIP wholesale'), 'VIP Wholesale');
      expect(
        InputValidators.toTitleCase('wireless mouse'),
        'Wireless Mouse',
      );
      // Urdu / Arabic script stays untouched
      expect(InputValidators.toTitleCase('حاجی اکبر'), 'حاجی اکبر');
    });

    test('InputValidators.titleCaseFormatter capitalizes words while typing',
        () {
      final formatter = InputValidators.titleCaseFormatter;
      const oldVal = TextEditingValue(text: 'haji a');
      const newVal = TextEditingValue(
        text: 'haji akbar',
        selection: TextSelection.collapsed(offset: 10),
      );
      final formatted = formatter.formatEditUpdate(oldVal, newVal);
      expect(formatted.text, 'Haji Akbar');
      expect(formatted.selection.baseOffset, 10);
    });

    test('InputValidators.personOrTitleName requires valid letters', () {
      expect(InputValidators.personOrTitleName(''), isNotNull);
      expect(InputValidators.personOrTitleName('A'), isNotNull);
      expect(InputValidators.personOrTitleName('12345'), isNotNull);
      expect(InputValidators.personOrTitleName('Haji Akbar'), isNull);
      expect(InputValidators.personOrTitleName('حاجی اکبر'), isNull);
    });
  });

  group('Thermal & Normal Printing Verification', () {
    Sale sampleSale({double taxAmount = 0.0}) => Sale(
          id: 1,
          invoiceNo: 'INV-2026-001',
          customerName: 'Haji Akbar',
          cashierName: 'Admin',
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          subtotal: 1000.0,
          discount: 50.0,
          taxAmount: taxAmount,
          totalAmount: 950.0 + taxAmount,
          paidAmount: 1000.0,
          createdAt: '2026-12-02 10:30:00',
          items: [
            SaleItem(
              saleId: 1,
              productId: 1,
              productName: 'Paracetamol 500mg',
              sku: 'MED-1001',
              quantity: 2,
              unitPrice: 500.0,
              subtotal: 1000.0,
            ),
          ],
        );

    test(
        '58mm & 80mm thermal HTML uses explicit mm height and respects enableTax',
        () {
      final settingsNoTax = BusinessSettings(
        businessName: 'Al-Madina Pharmacy',
        branchName: 'Main Branch',
        enableTax: false,
        taxNumber: 'NTN-99999',
        showTaxBreakdownOnReceipt: true,
      );
      final html58 = PrintService.generateSaleInvoiceHtml(
        sale: sampleSale(taxAmount: 50.0),
        settings: settingsNoTax,
        paperSizeOverride: '58mm',
      );
      expect(html58, contains('size: 58mm '));
      expect(html58, isNot(contains('58mm auto')));
      expect(html58, isNot(contains('NTN / GST:')));
      expect(html58, isNot(contains('Taxes / GST Total:')));

      final html80 = PrintService.generateSaleInvoiceHtml(
        sale: sampleSale(taxAmount: 50.0),
        settings: settingsNoTax.copyWith(enableTax: true),
        paperSizeOverride: '80mm',
      );
      expect(html80, contains('size: 80mm '));
      expect(html80, isNot(contains('80mm auto')));
      expect(html80, contains('NTN / GST:'));
      expect(html80, contains('Taxes / GST Total:'));
    });

    test('RTL direction is injected for Urdu receipts', () {
      final urduSettings = BusinessSettings(
        businessName: 'المدینہ سٹور',
        primaryLanguage: 'ur',
      );
      final rawHtml = PrintService.generateSaleInvoiceHtml(
        sale: sampleSale(),
        settings: urduSettings,
        paperSizeOverride: '80mm',
      );
      final rtlHtml = PrintService.applyRtlHtmlDirection(
        rawHtml,
        settings: urduSettings,
      );
      expect(rtlHtml, contains('dir="rtl"'));
      expect(rtlHtml, contains('direction:rtl'));
    });

    test('ThermalPrinterService builds valid 58mm & 80mm ESC/POS bytes',
        () async {
      final settings = BusinessSettings(
        businessName: 'Al-Madina Pharmacy',
        branchName: 'Main Branch',
        enableTax: false,
        taxNumber: 'NTN-99999',
      );
      final bytes58 = await ThermalPrinterService.buildSaleReceiptBytes(
        sale: sampleSale(taxAmount: 0.0),
        settings: settings,
        paperWidth: '58mm',
      );
      final bytes80 = await ThermalPrinterService.buildSaleReceiptBytes(
        sale: sampleSale(taxAmount: 0.0),
        settings: settings,
        paperWidth: '80mm',
      );
      expect(bytes58, isNotEmpty);
      expect(bytes80, isNotEmpty);
      final ascii80 =
          String.fromCharCodes(bytes80.where((b) => b >= 32 && b < 127));
      expect(ascii80, contains('INV-2026-001'));
      expect(ascii80, isNot(contains('NTN/Tax:')));
      expect(ascii80, isNot(contains('TAX INVOICE')));
    });

    test('resolveInvoiceHeading and A4 bill strip TAX when tax is disabled',
        () {
      final disabled = BusinessSettings(
        businessName: 'Al-Madina Pharmacy',
        enableTax: false,
        invoiceHeading: 'TAX INVOICE',
        taxNumber: 'NTN-99999',
        showTaxBreakdownOnReceipt: true,
      );
      expect(disabled.resolveInvoiceHeading(), 'INVOICE');
      expect(disabled.resolveInvoiceHeading('TAX INVOICE'), 'INVOICE');
      expect(disabled.resolveInvoiceHeading('SALES RECEIPT'), 'SALES RECEIPT');

      final a4Html = PrintService.generateA4AgencyInvoiceHtml(
        sale: sampleSale(taxAmount: 50.0),
        settings: disabled,
      );
      expect(a4Html, isNot(contains('TAX INVOICE')));
      expect(a4Html, isNot(contains('NTN/GST')));
      expect(a4Html, isNot(contains('RATE+GST')));
      expect(a4Html, isNot(contains('Tax Amount:')));
      expect(a4Html, isNot(contains('Tax: Exempt')));
    });

    test('CurrencyFormatter formats positive, negative, and large amounts', () {
      expect(
        CurrencyFormatter.exact(-4916150.0, currency: 'Rs'),
        '-Rs 4,916,150.00',
      );
      expect(
        CurrencyFormatter.exact(45889000.0, currency: 'Rs'),
        'Rs 45,889,000.00',
      );
      expect(
        CurrencyFormatter.exact(510350.0, currency: 'Rs '),
        'Rs 510,350.00',
      );
      expect(
        CurrencyFormatter.exact(1250.5, currency: '\$'),
        '\$1,250.50',
      );
      expect(CurrencyFormatter.count(12500), '12,500');
      expect(CurrencyFormatter.number(45889000.0), '45,889,000.00');
    });

    test(
        'CurrencyInputFormatter inserts commas live and parseAmount reads them',
        () {
      final fmt = InputValidators.currencyInputFormatter;
      final r1 = fmt.formatEditUpdate(
        const TextEditingValue(text: '500000'),
        const TextEditingValue(
          text: '5000000',
          selection: TextSelection.collapsed(offset: 7),
        ),
      );
      expect(r1.text, '5,000,000');
      expect(r1.selection.baseOffset, 9);
      expect(InputValidators.parseAmount(r1.text), 5000000.0);

      final r2 = fmt.formatEditUpdate(
        const TextEditingValue(text: '12,420,000'),
        const TextEditingValue(
          text: '12,420,000.50',
          selection: TextSelection.collapsed(offset: 13),
        ),
      );
      expect(r2.text, '12,420,000.50');
      expect(InputValidators.parseAmount(r2.text), 12420000.5);
      expect(InputValidators.formatEditableAmount(12420000.0), '12,420,000.00');
    });
  });

  group('Account Balance Guard & Cashier RBAC', () {
    test(
        'blocks paying 120,000 when Cash Drawer only has 90,000 and allows 50,000',
        () async {
      sqfliteFfiInit();
      WindowsCredentialStore.useInMemoryForTest = true;
      WindowsCredentialStore.clearTestStore();
      DatabaseEncryptionService.clearKeyCache();
      final tmp = Directory.systemTemp.createTempSync('smartpos_bal_guard_');
      final db = await DatabaseService.initialize(
        customPath: p.join(tmp.path, 'guard.db'),
      );
      try {
        final accounts = await db.getPaymentAccounts();
        final cashAcc = accounts.firstWhere(
          (a) => a.accountType.toLowerCase() == 'cash',
        );
        // Deposit 90,000 into Cash Drawer
        await db.depositToAccount(
          accountId: cashAcc.id!,
          amount: 90000.0,
          note: 'Opening Cash Capital',
        );

        // Attempting to pay 120,000 expense from 90,000 cash drawer MUST fail!
        await expectLater(
          db.addExpense(
            Expense(
              title: 'Generator Purchase',
              category: 'Equipment',
              amount: 120000.0,
              paidAmount: 120000.0,
              date: '2026-12-02 12:00:00',
              paymentMethod: 'cash',
              refNo: 'EXP-GUARD-1',
            ),
            accountName: cashAcc.name,
          ),
          throwsA(isA<StateError>()),
        );

        // Paying 50,000 succeeds and leaves exactly 40,000
        await db.addExpense(
          Expense(
            title: 'Shop Rent',
            category: 'Store Rent',
            amount: 50000.0,
            paidAmount: 50000.0,
            date: '2026-12-02 12:05:00',
            paymentMethod: 'cash',
            refNo: 'EXP-GUARD-2',
          ),
          accountName: cashAcc.name,
        );
        final updatedAccounts = await db.getPaymentAccounts();
        final updatedCash = updatedAccounts.firstWhere(
          (a) => a.id == cashAcc.id,
        );
        expect(updatedCash.currentBalance, closeTo(40000.0, 0.01));
      } finally {
        if (db.db.isOpen) await db.db.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    test('Cashier role hides reports, accounts, and cost prices', () {
      final cashierPerms =
          PermissionCatalog.defaultPermissionsForRole('cashier');
      expect(cashierPerms, isNot(contains('report.view')));
      expect(cashierPerms, isNot(contains('account.manage')));
      expect(cashierPerms, isNot(contains('accounting.view')));
      expect(cashierPerms, isNot(contains('purchase.view')));
      expect(cashierPerms, isNot(contains('product.view_cost')));
    });

    test(
        'Cash Register opening & Cash In sync with Main Store Cash Drawer and heal legacy negative balance',
        () async {
      sqfliteFfiInit();
      WindowsCredentialStore.useInMemoryForTest = true;
      WindowsCredentialStore.clearTestStore();
      DatabaseEncryptionService.clearKeyCache();
      final tmp =
          Directory.systemTemp.createTempSync('smartpos_reg_drawer_sync_');
      final db = await DatabaseService.initialize(
        customPath: p.join(tmp.path, 'reg_drawer.db'),
      );
      try {
        // Simulate legacy pre-guard negative balance (-59,337,150.00) on Main Store Cash Drawer
        final accounts = await db.getPaymentAccounts();
        final cashAcc = accounts.firstWhere(
          (a) => a.accountType.toLowerCase() == 'cash',
        );
        await db.db.update(
          'payment_accounts',
          {'opening_balance': 0.0, 'current_balance': -59337150.00},
          where: 'id = ?',
          whereArgs: [cashAcc.id],
        );

        // Open register with Rs 120,000 float and record Rs 8,000,000 Cash In -> Rs 8,120,000
        await db.openRegister('Tayyab Khan', 120000.0);
        final reg = (await db.getActiveRegister())!;
        await db.recordRegisterCashMovement(
          registerId: reg.id,
          type: 'cash_in',
          amount: 8000000.0,
          reason: 'Owner purchase capital',
          createdBy: 'Tayyab Khan',
        );

        final regAfterIn = (await db.getActiveRegister())!;
        expect(regAfterIn.totalCashInRegister, closeTo(8120000.0, 0.01));

        final syncedCash = (await db.getPaymentAccounts())
            .firstWhere((a) => a.id == cashAcc.id);
        expect(syncedCash.currentBalance, closeTo(8120000.0, 0.01));

        // Recording a Rs 2,808,000 cash purchase succeeds and keeps register & cash drawer synchronized
        final supId = await db.addContact(
          Contact(name: 'Solar Vendor', type: 'supplier', phone: '03001234567'),
        );
        final prodId = await db.addProduct(
          Product(
            name: '585W Bifacial Panel',
            sku: 'SOL-585',
            barcode: '8905850001',
            purchasePrice: 28080.0,
            sellingPrice: 31000.0,
            stockQuantity: 0,
          ),
        );
        await db.createPurchase(
          purchase: Purchase(
            refNo: 'PUR-SYNC-001',
            supplierId: supId,
            supplierName: 'Solar Vendor',
            totalAmount: 2808000.0,
            paidAmount: 2808000.0,
            status: 'received',
            paymentStatus: 'paid',
            createdAt: '2026-12-02 23:35:00',
            purchaseDate: '2026-12-02 23:35:00',
            paymentMethod: 'cash',
            paymentAccountId: cashAcc.id,
          ),
          items: [
            {
              'product_id': prodId,
              'product_name': '585W Bifacial Panel',
              'sku': 'SOL-585',
              'quantity': 100.0,
              'purchase_price': 28080.0,
              'selling_price': 31000.0,
            },
          ],
        );

        final regAfterPurchase = (await db.getActiveRegister())!;
        final cashAfterPurchase = (await db.getPaymentAccounts())
            .firstWhere((a) => a.id == cashAcc.id);
        // Ultimate POS separation: Purchase deducts ONLY from PaymentAccount + logs
        // account_transactions debit; Cash Register drawer remains untouched at 8,120,000!
        expect(regAfterPurchase.totalCashInRegister, closeTo(8120000.0, 0.01));
        expect(cashAfterPurchase.currentBalance, closeTo(5312000.0, 0.01));
        final accTxns = await db.getAccountTransactions(
          accountId: cashAcc.id,
          subType: 'purchase',
        );
        expect(accTxns.length, 1);
        expect(accTxns.first.type, 'debit');
        expect(accTxns.first.amount, closeTo(2808000.0, 0.01));
      } finally {
        if (db.db.isOpen) await db.db.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    test(
        'Ultimate POS Purchase Accounting: location default account, partial/due, advance, and edit/delete reversal',
        () async {
      sqfliteFfiInit();
      WindowsCredentialStore.useInMemoryForTest = true;
      WindowsCredentialStore.clearTestStore();
      DatabaseEncryptionService.clearKeyCache();
      final tmp = Directory.systemTemp.createTempSync('smartpos_upos_pur_');
      final db = await DatabaseService.initialize(
        customPath: p.join(tmp.path, 'upos_pur.db'),
      );
      try {
        // 1. Create custom wallet account & configure location default payment accounts
        final walletId = await db.addPaymentAccount(
          PaymentAccount(
            name: 'Purchase Bank Vault',
            accountNumber: 'PBV-01',
            accountType: 'bank',
            openingBalance: 500000.0,
            currentBalance: 500000.0,
          ),
        );
        final locs = await db.getBusinessLocations();
        final mainLoc = locs.first;
        await db.updateBusinessLocation(
          mainLoc.copyWith(
            defaultPaymentAccounts: {
              'bank_transfer': walletId,
            },
          ),
        );

        // Open POS Cash Register (must remain untouched at 10,000 across all purchases)
        await db.openRegister('Cashier 1', 10000.0);

        final supId = await db.addContact(
          Contact(
            name: 'Alpha Distributors',
            type: 'supplier',
            phone: '03009876543',
            balance: -15000.0, // Rs 15,000 pre-paid supplier advance
          ),
        );
        final prodId = await db.addProduct(
          Product(
            name: 'Inverter 6KW',
            sku: 'INV-6KW',
            barcode: '8906000001',
            purchasePrice: 100000.0,
            sellingPrice: 120000.0,
            stockQuantity: 0,
          ),
        );

        // 2. Purchase paid via Supplier Advance (does NOT debit Cash/Bank or create account_transactions)
        final advPurId = await db.createPurchase(
          purchase: Purchase(
            refNo: 'PUR-UPOS-ADV',
            supplierId: supId,
            supplierName: 'Alpha Distributors',
            locationId: mainLoc.id ?? 1,
            locationName: mainLoc.name,
            totalAmount: 15000.0,
            paidAmount: 15000.0,
            status: 'received',
            paymentStatus: 'paid',
            createdAt: '2026-12-03 06:55:00',
            purchaseDate: '2026-12-03 06:55:00',
            paymentMethod: 'advance',
          ),
          items: [
            {
              'product_id': prodId,
              'product_name': 'Inverter 6KW',
              'sku': 'INV-6KW',
              'quantity': 1.0,
              'purchase_price': 15000.0,
              'selling_price': 18000.0,
            },
          ],
        );
        expect((await db.getContactById(supId))!.balance, closeTo(0.0, 0.01));
        expect(
          (await db.getPaymentAccounts())
              .firstWhere((a) => a.id == walletId)
              .currentBalance,
          closeTo(500000.0, 0.01),
        );
        expect(
          await db.getAccountTransactions(
              accountId: walletId,
              subType: 'purchase',
              transactionId: advPurId),
          isEmpty,
        );
        // Deleting advance purchase restores supplier's -15,000 advance
        await db.deletePurchase(advPurId);
        expect(
          (await db.getContactById(supId))!.balance,
          closeTo(-15000.0, 0.01),
        );

        // 3. Partial Purchase using Location Default Account (omitting paymentAccountId)
        final purId = await db.createPurchase(
          purchase: Purchase(
            refNo: 'PUR-UPOS-1',
            supplierId: supId,
            supplierName: 'Alpha Distributors',
            locationId: mainLoc.id ?? 1,
            locationName: mainLoc.name,
            totalAmount: 100000.0,
            paidAmount: 40000.0,
            status: 'received',
            paymentStatus: 'partial',
            createdAt: '2026-12-03 07:00:00',
            purchaseDate: '2026-12-03 07:00:00',
            paymentMethod: 'bank_transfer',
          ),
          items: [
            {
              'product_id': prodId,
              'product_name': 'Inverter 6KW',
              'sku': 'INV-6KW',
              'quantity': 1.0,
              'purchase_price': 100000.0,
              'selling_price': 120000.0,
            },
          ],
        );

        // Wallet debited by 40,000 -> 460,000; POS Register untouched at 10,000
        final walletAfterPartial =
            (await db.getPaymentAccounts()).firstWhere((a) => a.id == walletId);
        expect(walletAfterPartial.currentBalance, closeTo(460000.0, 0.01));
        expect((await db.getActiveRegister())!.totalCashInRegister,
            closeTo(10000.0, 0.01));

        final ledger1 = await db.getAccountTransactions(
          accountId: walletId,
          subType: 'purchase',
          transactionId: purId,
        );
        expect(ledger1.length, 1);
        expect(ledger1.first.type, 'debit');
        expect(ledger1.first.amount, closeTo(40000.0, 0.01));

        // 4. Pay Rs 45,000 via bank_transfer -> wallet -> 415,000
        await db.settlePurchasePayment(
          purchaseId: purId,
          amountPaid: 45000.0,
          paymentMethod: 'bank_transfer',
          paymentAccountId: walletId,
        );
        final walletAfterFull =
            (await db.getPaymentAccounts()).firstWhere((a) => a.id == walletId);
        expect(walletAfterFull.currentBalance, closeTo(415000.0, 0.01));

        // 5. Edit installment (45,000 -> 25,000) restores 20,000 to wallet
        final payments = await db.getPurchasePaymentTransactions(purId);
        final lastPay = payments.firstWhere((pt) => pt.amount == 45000.0);
        await db.updatePurchasePayment(
          paymentTransactionId: lastPay.id!,
          amountPaid: 25000.0,
          paymentMethod: 'bank_transfer',
          paymentAccountId: walletId,
        );
        final walletAfterEditPay =
            (await db.getPaymentAccounts()).firstWhere((a) => a.id == walletId);
        expect(walletAfterEditPay.currentBalance, closeTo(435000.0, 0.01));

        // 6. Delete edited installment restores remaining 25,000 to wallet
        final paymentsAfterEdit =
            await db.getPurchasePaymentTransactions(purId);
        final editedPay =
            paymentsAfterEdit.firstWhere((pt) => pt.amount == 25000.0);
        await db.deletePurchasePayment(editedPay.id!);
        final walletAfterDelPay =
            (await db.getPaymentAccounts()).firstWhere((a) => a.id == walletId);
        expect(walletAfterDelPay.currentBalance, closeTo(460000.0, 0.01));

        // 7. Delete entire purchase restores initial 40,000 debit
        await db.deletePurchase(purId);
        final walletAfterDelPur =
            (await db.getPaymentAccounts()).firstWhere((a) => a.id == walletId);
        expect(walletAfterDelPur.currentBalance, closeTo(500000.0, 0.01));
        expect(
          await db.getAccountTransactions(
              accountId: walletId, subType: 'purchase', transactionId: purId),
          isEmpty,
        );
        final supAfterDel = await db.getContactById(supId);
        expect(supAfterDel!.balance, closeTo(-15000.0, 0.01));
        expect((await db.getActiveRegister())!.totalCashInRegister,
            closeTo(10000.0, 0.01));
      } finally {
        if (db.db.isOpen) await db.db.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    });

    testWidgets(
        'RegisterDetailsDialog Cash In shows inline validation and closes without controller disposal crash',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      sqfliteFfiInit();
      WindowsCredentialStore.useInMemoryForTest = true;
      WindowsCredentialStore.clearTestStore();
      DatabaseEncryptionService.clearKeyCache();
      final tmp =
          Directory.systemTemp.createTempSync('smartpos_reg_dlg_crash_');
      late DatabaseService db;
      await tester.runAsync(() async {
        db = await DatabaseService.initialize(
          customPath: p.join(tmp.path, 'reg_dlg.db'),
        );
        await db.openRegister('Tayyab Khan', 100000.0);
      });
      addTearDown(() async {
        if (db.db.isOpen) await db.db.close();
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.darkTheme,
          home: Scaffold(
            body: RegisterDetailsDialog(
              settings: BusinessSettings(
                businessName: 'Alhamdulillah Solar',
                currencySymbol: 'Rs',
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cash In (Float)'));
      await tester.pumpAndSettle();

      // Empty submit shows inline validation error
      await tester.tap(find.text('Record Cash In'));
      await tester.pump();
      expect(find.text('Amount must be greater than 0'), findsOneWidget);

      // Enter valid amount and submit -> dialog closes cleanly without controller-disposed crash
      final amtField = find.widgetWithText(TextField, 'Amount (Rs) *');
      await tester.enterText(amtField, '500000');
      await tester.pump();
      expect(find.text('Amount must be greater than 0'), findsNothing);

      await tester.runAsync(() async {
        await tester.tap(find.text('Record Cash In'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
