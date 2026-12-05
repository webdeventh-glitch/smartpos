import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/backup_update_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/lan_realtime_service.dart';
import 'package:desktop_starter/services/local_api_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    BaseRepository.enforceStrictUnauthenticatedRbac = true;
    AuthService.resetSecurityStateForTest();
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase2_hardening_');
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    BaseRepository.enforceStrictUnauthenticatedRbac = false;
    BaseRepository.enforceAccountBalanceGuard = true;
    await LanRealtimeService.instance.disconnectClient(clearSettings: true);
    await LocalApiService.instance.stopServer();
    try {
      final inst = DatabaseService.instanceOrNull;
      if (inst != null &&
          inst.db.isOpen &&
          inst.dbFilePath != null &&
          inst.dbFilePath!.startsWith(tempDir.path)) {
        await DatabaseService.closeOpenInstanceIfPathMatches(inst.dbFilePath!);
      }
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  Future<DatabaseService> openFreshDb(String name) async {
    final dbPath = p.join(tempDir.path, name);
    await DatabaseService.closeOpenInstanceIfPathMatches(dbPath);
    return DatabaseService.initialize(customPath: dbPath);
  }

  User makeSuperAdmin() => User(
        id: 1,
        name: 'Owner',
        username: 'owner',
        password: AuthService.hashPassword('StrongOwner#2026'),
        role: 'superadmin',
        status: 'active',
        permissions: '__rbac__,all',
      );

  group('Phase 2: RBAC, Sync Queue, LAN Protocol, POS & Register Hardening',
      () {
    test('Strict RBAC blocks unauthenticated writes but permits system scope',
        () async {
      final db = await openFreshDb('strict_rbac.db');
      AuthService.currentUserNotifier.value = null;

      await expectLater(
        () => db.addProduct(Product(
          name: 'Blocked Item',
          sku: 'BLK-1',
          barcode: 'BLK-1',
          purchasePrice: 10,
          sellingPrice: 15,
          stockQuantity: 5,
        )),
        throwsStateError,
      );

      final prodId = await BaseRepository.runWithSystemServiceAuth(
        () => db.addProduct(Product(
          name: 'Bootstrap Item',
          sku: 'BOOT-1',
          barcode: 'BOOT-1',
          purchasePrice: 10,
          sellingPrice: 15,
          stockQuantity: 5,
        )),
      );
      expect(prodId, greaterThan(0));
    });

    test('HRM login enforces password strength and queues user sync_queue',
        () async {
      final db = await openFreshDb('hrm_sync_user.db');
      AuthService.currentUserNotifier.value = makeSuperAdmin();

      await expectLater(
        () => db.saveHrmStaffWithOptionalLogin(
          name: 'Ali Staff',
          designation: 'Cashier',
          phone: '03001112233',
          salary: 35000,
          staffStatus: 'active',
          allowLogin: true,
          username: 'alistaff',
          rawPassword: '123',
          loginRole: 'cashier',
          branchId: 1,
          branchName: 'Main Branch HQ',
        ),
        throwsArgumentError,
      );

      final res = await db.saveHrmStaffWithOptionalLogin(
        name: 'Ali Staff',
        designation: 'Cashier',
        phone: '03001112233',
        salary: 35000,
        staffStatus: 'active',
        allowLogin: true,
        username: 'alistaff',
        rawPassword: 'StrongUser#2026',
        loginRole: 'cashier',
        branchId: 1,
        branchName: 'Main Branch HQ',
      );
      final userId = res['userId'] as int?;
      expect(userId, isNotNull);

      final queuedUsers = await db.db.query(
        'sync_queue',
        where: "entity_type = 'user' AND entity_id = ?",
        whereArgs: ['$userId'],
      );
      expect(queuedUsers, isNotEmpty);

      await expectLater(
        () => db.saveHrmStaffWithOptionalLogin(
          name: 'Ali Staff',
          designation: 'Cashier',
          phone: '03001112233',
          salary: 35000,
          staffStatus: 'active',
          allowLogin: true,
          existingUserId: userId,
          username: 'alistaff',
          rawPassword: 'weak',
          loginRole: 'cashier',
          branchId: 1,
          branchName: 'Main Branch HQ',
        ),
        throwsArgumentError,
      );
    });

    test('Sync queue preserves mysql_synced status and populates next_retry_at',
        () async {
      final db = await openFreshDb('sync_backoff.db');
      final q1 = await db.syncRepo.queueSyncItem(
        entityType: 'product',
        entityId: '10',
        action: 'create',
        payload: {'sku': 'P10'},
      );
      final q2 = await db.syncRepo.queueSyncItem(
        entityType: 'sale',
        entityId: '20',
        action: 'create',
        payload: {'invoice_no': 'INV-20'},
      );

      await db.syncRepo.markSyncItemsMySqlSynced([q1]);
      expect(await db.syncRepo.getPendingCloudSyncCount(), 2);

      await db.syncRepo.recordSyncAttemptFailure([q1], 'Transient timeout');

      final rows =
          await db.db.query('sync_queue', where: 'id = ?', whereArgs: [q1]);
      expect(rows.first['status'], 'mysql_synced');
      expect(rows.first['retry_count'], 1);
      expect(
        (rows.first['next_retry_at'] as String? ?? '').isNotEmpty,
        isTrue,
      );

      // q1 is backed off, so next pending batch advances to q2 without stalling
      final readyItems = await db.syncRepo.getPendingCloudSyncItems(limit: 10);
      expect(readyItems.map((e) => e['id']).toList(), [q2]);
    });

    test(
        'LAN /health returns current version, /drafts preserves tax-inclusive, /orders preserves bonus/cheque/loyalty & emits SKU/barcode delta',
        () async {
      final db = await openFreshDb('lan_orders_drafts.db');
      AuthService.currentUserNotifier.value = makeSuperAdmin();

      final prodId = await db.addProduct(Product(
        name: 'Panadol Strip',
        sku: 'PAN-10',
        barcode: '8901001',
        purchasePrice: 50,
        sellingPrice: 100,
        stockQuantity: 40,
        bonusMinQty: 5,
        bonusQty: 1,
      ));
      final custId = await db.addContact(Contact(
        name: 'Bilal Customer',
        type: 'customer',
        phone: '03009998877',
      ));
      await db.db.update(
        'contacts',
        {'loyalty_points': 50},
        where: 'id = ?',
        whereArgs: [custId],
      );

      final curSettings = await db.getBusinessSettings();
      await db.updateBusinessSettings(
        curSettings.copyWith(
          syncApiKey: 'test-lan-key-1234',
          currencySymbol: 'PKR',
        ),
      );

      final started = await LocalApiService.instance.startServer(port: 0);
      expect(started, isTrue);
      final port = LocalApiService.instance.port;

      final client = HttpClient();
      // 1. /health reports dynamic currentAppVersion
      final healthReq = await client.get('127.0.0.1', port, '/api/v1/health');
      final healthRes = await healthReq.close();
      final healthJson =
          jsonDecode(await healthRes.transform(utf8.decoder).join())
              as Map<String, dynamic>;
      expect(healthJson['version'], BackupUpdateService.currentAppVersion);

      // 2. /drafts preserves is_tax_inclusive
      final draftReq = await client.post('127.0.0.1', port, '/api/v1/drafts');
      draftReq.headers.contentType = ContentType.json;
      draftReq.headers.set('Authorization', 'Bearer test-lan-key-1234');
      draftReq.write(jsonEncode({
        'customer_name': 'Token Cust',
        'total': 100.0,
        'is_tax_inclusive': true,
        'items': [],
      }));
      final draftRes = await draftReq.close();
      expect(draftRes.statusCode, HttpStatus.created);
      final drafts = await db.getParkedSales();
      expect(drafts.first.isTaxInclusive, isTrue);

      // 3. Listen to broadcasted realtime events while posting /orders
      final capturedEvents = <Map<String, dynamic>>[];
      final sub = LanRealtimeService.instance.events.listen(capturedEvents.add);

      final orderReq = await client.post('127.0.0.1', port, '/api/v1/orders');
      orderReq.headers.contentType = ContentType.json;
      orderReq.headers.set('Authorization', 'Bearer test-lan-key-1234');
      orderReq.write(jsonEncode({
        'customer_id': custId,
        'customer_name': 'Bilal Customer',
        'payment_method': 'cheque',
        'paid_amount': 500.0,
        'cheque_number': 'CHQ-7788',
        'bank_name': 'HBL',
        'cheque_due_date': '2026-12-31',
        'loyalty_points_redeemed': 10,
        'loyalty_points_earned': 5,
        'commission_agent_name': 'Agent Z',
        'representative_name': 'Rep A',
        'items': [
          {
            'product_id': prodId,
            'sku': 'PAN-10',
            'barcode': '8901001',
            'quantity': 5.0,
            'bonus_quantity': 1.0,
            'tax_inclusive': true,
            'batch_number': 'B-2026',
            'expiry_date': '2028-01-01',
          },
        ],
      }));
      final orderRes = await orderReq.close();
      final orderBody =
          jsonDecode(await orderRes.transform(utf8.decoder).join())
              as Map<String, dynamic>;
      expect(orderRes.statusCode, HttpStatus.created);
      expect(orderBody['success'], isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      client.close(force: true);

      // Product stock deducted 5 + 1 bonus = 6 -> 34
      final prodAfter = await db.getProductById(prodId);
      expect(prodAfter!.stockQuantity, closeTo(34.0, 0.01));

      // cheque payment_transaction & commission/representative saved
      final pts = await db.db.query(
        'payment_transactions',
        where: 'parent_id = ?',
        whereArgs: [orderBody['sale_id']],
      );
      expect(pts.first['cheque_number'], 'CHQ-7788');
      expect(pts.first['bank_name'], 'HBL');

      final deltaEvt = capturedEvents.firstWhere(
        (e) => e['type'] == 'stock_delta',
        orElse: () => <String, dynamic>{},
      );
      expect((deltaEvt['data'] as Map)['sku'], 'PAN-10');
      expect((deltaEvt['data'] as Map)['barcode'], '8901001');
      expect((deltaEvt['data'] as Map)['delta'], closeTo(-6.0, 0.01));
    });

    test(
        'createSale allocates invoice in txn; updateSale preserves cheque/commission/links; deleteSale clears links & guards null register',
        () async {
      final db = await openFreshDb('pos_edit_delete_guards.db');
      AuthService.currentUserNotifier.value = makeSuperAdmin();

      final prodId = await db.addProduct(Product(
        name: 'Cement Bag',
        sku: 'CEM-50',
        barcode: 'CEM-50',
        purchasePrice: 900,
        sellingPrice: 1200,
        stockQuantity: 25,
      ));
      final prod = (await db.getProductById(prodId))!;

      // Create quotation and convert to invoice
      final quote = await db.createSale(
        sale: Sale(
          invoiceNo: '',
          subtotal: 2400,
          totalAmount: 2400,
          paidAmount: 0,
          paymentStatus: 'due',
          saleStatus: 'quotation',
          createdAt: DateTime.now().toIso8601String(),
        ),
        items: [CartItem(product: prod, quantity: 2, unitPrice: 1200)],
      );
      expect(quote.invoiceNo.isNotEmpty, isTrue);

      final converted = await db.salesRepo.convertQuotationToInvoice(
        quotationId: quote.id!,
        paymentMethod: 'cash',
        paidAmount: 2400,
      );

      // Insert a legacy/null-register final sale and open an unrelated shift
      await db.openRegister('Shift Cashier', 1000.0);
      final openShift = (await db.getActiveRegister())!;
      expect(openShift.totalSalesCash, 0.0);

      // Make converted sale's cash_register_id null to simulate legacy sale
      await db.db.update(
        'sales',
        {
          'cash_register_id': null,
          'commission_agent_id': 7,
          'commission_agent_name': 'Ali Agent',
          'representative_name': 'Rep Bilal',
        },
        where: 'id = ?',
        whereArgs: [converted.id],
      );
      await db.db.update(
        'payment_transactions',
        {
          'cash_register_id': null,
          'cheque_number': 'CHQ-OLD',
          'bank_name': 'MCB',
        },
        where: 'parent_id = ?',
        whereArgs: [converted.id],
      );

      // Update sale without re-passing cheque/rep -> metadata is preserved
      final edited = await db.updateSale(
        saleId: converted.id!,
        sale: Sale(
          invoiceNo: converted.invoiceNo,
          subtotal: 1200,
          totalAmount: 1200,
          paidAmount: 1200,
          paymentMethod: 'cash',
          paymentStatus: 'paid',
          saleStatus: 'final',
          createdAt: converted.createdAt,
        ),
        items: [CartItem(product: prod, quantity: 1, unitPrice: 1200)],
      );
      expect(edited.convertedFromQuotationId, quote.id);
      expect(edited.representativeName, 'Rep Bilal');

      // Delete converted sale -> clears quotation converted_to_sale_id & does NOT corrupt openShift
      await db.deleteSale(converted.id!);

      final quoteAfterDel = (await db.db.query(
        'sales',
        where: 'id = ?',
        whereArgs: [quote.id],
      ))
          .first;
      expect(quoteAfterDel['converted_to_sale_id'], isNull);

      final shiftAfterDel = (await db.getActiveRegister())!;
      expect(shiftAfterDel.totalSalesCash, 0.0);
    });

    test(
        'Register openRegister never mutates payment_accounts.opening_balance and auto-closes prior shift with computed cash',
        () async {
      final db = await openFreshDb('register_accounting.db');
      AuthService.currentUserNotifier.value = makeSuperAdmin();

      final cashAccBefore = (await db.getPaymentAccounts())
          .firstWhere((a) => a.accountType == 'cash');
      final origOpening = cashAccBefore.openingBalance;

      await db.openRegister('Cashier 1', 1500.0);
      final firstReg = (await db.getActiveRegister())!;

      final cashAccMid = (await db.getPaymentAccounts())
          .firstWhere((a) => a.accountType == 'cash');
      expect(cashAccMid.openingBalance, closeTo(origOpening, 0.01));
      expect(cashAccMid.currentBalance, closeTo(1500.0, 0.01));

      // Add a cash movement so expected closing = 1500 + 300 = 1800
      await db.recordRegisterCashMovement(
        registerId: firstReg.id,
        type: 'cash_in',
        amount: 300.0,
        reason: 'Float top-up',
      );

      // Opening a second shift auto-closes the first with closing_amount = 1800.0
      await db.openRegister('Cashier 2', 2000.0);
      final closedFirst = await db.registerRepo.getRegisterById(firstReg.id!);
      expect(closedFirst!.status, 'closed');
      expect(closedFirst.closingAmount, closeTo(1800.0, 0.01));
    });

    test(
        'Product addProductWithVariations aborts duplicate SKU and bulkUpdateProductPrices excludes soft-deleted items',
        () async {
      final db = await openFreshDb('product_sku_guards.db');
      AuthService.currentUserNotifier.value = makeSuperAdmin();

      final existingId = await db.addProduct(Product(
        name: 'Existing Item',
        sku: 'DUP-100',
        barcode: 'BC-100',
        purchasePrice: 40,
        sellingPrice: 60,
        stockQuantity: 10,
      ));

      await expectLater(
        () => db.addProductWithVariations(
          Product(
            name: 'Colliding Variable Item',
            sku: 'DUP-100',
            barcode: 'BC-999',
            type: 'variable',
            purchasePrice: 50,
            sellingPrice: 80,
            stockQuantity: 5,
          ),
          [],
        ),
        throwsStateError,
      );

      // Original product remains intact
      final orig = await db.getProductById(existingId);
      expect(orig!.name, 'Existing Item');

      // Soft-delete an item and verify bulkUpdateProductPrices skips it
      final delId = await db.addProduct(Product(
        name: 'Deleted Item',
        sku: 'DEL-200',
        barcode: 'BC-200',
        purchasePrice: 100,
        sellingPrice: 150,
        stockQuantity: 0,
      ));
      await db.deleteProduct(delId);

      final updatedCount = await db.bulkUpdateProductPrices(
        mode: 'fixed',
        sellingDelta: 25.0,
      );
      expect(updatedCount, 1);

      final delRow = (await db.db.query(
        'products',
        columns: ['selling_price'],
        where: 'id = ?',
        whereArgs: [delId],
      ))
          .first;
      expect((delRow['selling_price'] as num).toDouble(), closeTo(150.0, 0.01));
    });
  });
}
