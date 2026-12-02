import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/pos/pos_terminal_screen.dart';
import 'package:desktop_starter/screens/products/product_detail_dialog.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_schema.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/localization_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late String dbPath;
  late DatabaseService db;

  setUpAll(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    addTearDown(() => BaseRepository.enforceAccountBalanceGuard = true);
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() async {
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    AuthService.resetSecurityStateForTest();
    DatabaseService.suppressSync = false;
    tempDir = Directory.systemTemp.createTempSync('smartpos_stock_sync_reg_');
    dbPath = p.join(tempDir.path, 'test_stock_sync.db');
    db = await DatabaseService.initialize(customPath: dbPath);
  });

  tearDown(() async {
    DatabaseService.suppressSync = false;
    AuthService.currentUserNotifier.value = null;
    PosLocalization.setActiveSettings(null);
    await DatabaseService.closeOpenInstanceIfPathMatches(dbPath);
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('POS Stock & MySQL Sync Integrity Regression Tests', () {
    test(
      'Multi-unit received purchase (3 Pack x 36 = 108 base units) updates stock, prices, location stock, and queues authoritative product snapshot',
      () async {
        final prodId = await db.addProduct(
          Product(
            name: 'Longi Himo10x 750watt A Grade',
            sku: 'PRD-2139',
            barcode: 'PRD-2139',
            categoryName: 'Solar Panel',
            brandName: 'Longi',
            unit: 'Piece (Pc)',
            purchasePrice: 15000.0,
            sellingPrice: 16500.0,
            stockQuantity: 0.0,
            alertQuantity: 5.0,
            manageStock: true,
          ),
        );

        // Clear initial addProduct sync queue row to verify purchase queues its own snapshot
        await db.db.delete('sync_queue');

        final purchaseId = await db.createPurchase(
          purchase: Purchase(
            refNo: 'PO-2026-101',
            supplierName: 'Longi Pakistan',
            locationId: 1,
            locationName: 'Main Branch HQ',
            totalAmount: 1944000.0,
            paidAmount: 1944000.0,
            status: 'received',
            paymentStatus: 'paid',
            paymentMethod: 'cash',
            createdAt: '2026-12-01 08:38:00',
            purchaseDate: '2026-12-01 08:38:00',
          ),
          items: [
            {
              'product_id': prodId,
              'product_name': 'Longi Himo10x 750watt A Grade',
              'sku': 'PRD-2139',
              'quantity': 3.0,
              'bonus_quantity': 0.0,
              'unit_name': 'Pack (36 Pc)',
              'unit_multiplier': 36.0,
              'purchase_price': 648000.0,
              'selling_price': 19800.0,
              'subtotal': 1944000.0,
            },
          ],
        );
        expect(purchaseId, greaterThan(0));

        // 1. Product global stock, location stock, purchase price, selling price updated
        final updated = (await db.getProductById(prodId))!;
        expect(updated.stockQuantity, equals(108.0));
        expect(updated.purchasePrice, equals(18000.0));
        expect(updated.sellingPrice, equals(19800.0));

        final locStock = await db.getProductStockAtLocation(prodId, 1);
        expect(locStock, equals(108.0));

        // 2. sync_queue has BOTH purchase AND authoritative product snapshot with stock=108
        final pending = await db.getPendingSyncItems();
        expect(pending.any((r) => r['entity_type'] == 'purchase'), isTrue);
        final prodSyncRows = pending
            .where((r) =>
                r['entity_type'] == 'product' &&
                r['entity_id'] == prodId.toString())
            .toList();
        expect(prodSyncRows, isNotEmpty);
        final payload = jsonDecode(prodSyncRows.last['payload_json'] as String)
            as Map<String, dynamic>;
        expect((payload['stock_quantity'] as num).toDouble(), equals(108.0));
        expect((payload['purchase_price'] as num).toDouble(), equals(18000.0));
        expect((payload['selling_price'] as num).toDouble(), equals(19800.0));
      },
    );

    test(
      'DatabaseService.suppressSync prevents echoed sync_queue items and bogus ADJ-EDIT adjustments during pull',
      () async {
        final prodId = await db.addProduct(
          Product(
            name: 'Solar Inverter 6KW',
            sku: 'INV-6K',
            barcode: 'INV-6K',
            purchasePrice: 120000.0,
            sellingPrice: 135000.0,
            stockQuantity: 10.0,
          ),
        );
        await db.db.delete('sync_queue');
        final adjCountBefore = (await db.getStockAdjustments()).length;

        final prev = DatabaseService.suppressSync;
        DatabaseService.suppressSync = true;
        try {
          final existing = (await db.getProductById(prodId))!;
          await db.updateProduct(existing.copyWith(stockQuantity: 12.0));
        } finally {
          DatabaseService.suppressSync = prev;
        }

        expect(await db.getPendingSyncCount(), equals(0));
        expect((await db.getStockAdjustments()).length, equals(adjCountBefore));
      },
    );

    test(
      'Schema migration v25 heals MySQL-pull clobbered stock (Phase A), preserves legitimate zero stock, and is idempotent',
      () async {
        // Create 3 products:
        // 1. Clobbered by legacy MySQL pull (received 108, wiped by unlogged ADJ-EDIT with unit_cost)
        final clobberedId = await db.addProduct(
          Product(
            name: 'Longi Himo10x 750watt A Grade',
            sku: 'PRD-2139',
            barcode: 'PRD-2139',
            unit: 'Piece (Pc)',
            purchasePrice: 15000.0,
            sellingPrice: 16500.0,
            stockQuantity: 0.0,
          ),
        );
        // 2. Legitimately sold out (received 5, sold 5)
        final soldOutId = await db.addProduct(
          Product(
            name: 'Sold Out Panel',
            sku: 'PRD-SOLD',
            barcode: 'PRD-SOLD',
            unit: 'Piece (Pc)',
            purchasePrice: 10000.0,
            sellingPrice: 12000.0,
            stockQuantity: 0.0,
          ),
        );
        // 3. Unapplied received purchase stuck at 0 with zero outgoing movements (Phase B)
        final unappliedId = await db.addProduct(
          Product(
            name: 'Unapplied Purchase Item',
            sku: 'PRD-UNAPP',
            barcode: 'PRD-UNAPP',
            unit: 'Piece (Pc)',
            purchasePrice: 5000.0,
            sellingPrice: 6000.0,
            stockQuantity: 0.0,
          ),
        );

        // Create received purchases for all 3
        await db.createPurchase(
          purchase: Purchase(
            refNo: 'PO-2026-101',
            supplierName: 'Longi Pakistan',
            locationId: 1,
            locationName: 'Main Branch HQ',
            totalAmount: 1944000.0,
            paidAmount: 1944000.0,
            status: 'received',
            paymentStatus: 'paid',
            createdAt: '2026-12-01 08:38:00',
            purchaseDate: '2026-12-01 08:38:00',
          ),
          items: [
            {
              'product_id': clobberedId,
              'product_name': 'Longi Himo10x 750watt A Grade',
              'sku': 'PRD-2139',
              'quantity': 3.0,
              'unit_multiplier': 36.0,
              'purchase_price': 648000.0,
              'selling_price': 19800.0,
              'subtotal': 1944000.0,
            },
          ],
        );

        await db.createPurchase(
          purchase: Purchase(
            refNo: 'PO-2026-102',
            supplierName: 'Longi Pakistan',
            locationId: 1,
            locationName: 'Main Branch HQ',
            totalAmount: 50000.0,
            paidAmount: 50000.0,
            status: 'received',
            paymentStatus: 'paid',
            createdAt: '2026-12-01 08:40:00',
            purchaseDate: '2026-12-01 08:40:00',
          ),
          items: [
            {
              'product_id': soldOutId,
              'product_name': 'Sold Out Panel',
              'sku': 'PRD-SOLD',
              'quantity': 5.0,
              'unit_multiplier': 1.0,
              'purchase_price': 10000.0,
              'selling_price': 12000.0,
              'subtotal': 50000.0,
            },
          ],
        );
        final soldOutProd = (await db.getProductById(soldOutId))!;
        await db.createSale(
          sale: Sale(
            invoiceNo: 'INV-SOLD-1',
            customerName: 'Walk-in Customer',
            locationId: 1,
            subtotal: 60000.0,
            totalAmount: 60000.0,
            paidAmount: 60000.0,
            saleStatus: 'final',
            paymentStatus: 'paid',
            createdAt: '2026-12-01 08:45:00',
          ),
          items: [
            CartItem(
              product: soldOutProd,
              quantity: 5.0,
              unitPrice: 12000.0,
            ),
          ],
        );

        await db.createPurchase(
          purchase: Purchase(
            refNo: 'PO-2026-103',
            supplierName: 'Longi Pakistan',
            locationId: 1,
            locationName: 'Main Branch HQ',
            totalAmount: 100000.0,
            paidAmount: 100000.0,
            status: 'received',
            paymentStatus: 'paid',
            createdAt: '2026-12-01 08:46:00',
            purchaseDate: '2026-12-01 08:46:00',
          ),
          items: [
            {
              'product_id': unappliedId,
              'product_name': 'Unapplied Purchase Item',
              'sku': 'PRD-UNAPP',
              'quantity': 20.0,
              'unit_multiplier': 1.0,
              'purchase_price': 5000.0,
              'selling_price': 6500.0,
              'subtotal': 100000.0,
            },
          ],
        );

        // Simulate the exact legacy v24 corruption:
        // 1. Clobbered product reverted to 0 stock & old 15000/16500 prices + bogus unlogged ADJ-EDIT + stale pending sync item
        await db.db.update(
          'products',
          {
            'stock_quantity': 0.0,
            'purchase_price': 15000.0,
            'selling_price': 16500.0,
          },
          where: 'id = ?',
          whereArgs: [clobberedId],
        );
        await db.db.update(
          'product_locations',
          {'qty_available': 0.0},
          where: 'product_id = ?',
          whereArgs: [clobberedId],
        );
        await db.db.insert('stock_adjustments', {
          'ref_no': 'ADJ-EDIT-$clobberedId-12345',
          'location_id': 1,
          'location_name': 'Main Branch HQ',
          'adjustment_type': 'normal',
          'total_amount': 1620000.0,
          'recovered_amount': 0.0,
          'reason': 'Direct product catalog stock edit',
          'date': '2026-12-01T08:55:00.000',
          'items_json': jsonEncode([
            {
              'product_id': clobberedId,
              'product_name': 'Longi Himo10x 750watt A Grade',
              'sku': 'PRD-2139',
              'quantity': 108.0,
              'unit_cost': 15000.0,
              'direction': 'out',
            }
          ]),
        });
        await db.db.delete('sync_queue');
        await db.db.insert('sync_queue', {
          'entity_type': 'product',
          'entity_id': clobberedId.toString(),
          'action': 'update',
          'payload_json': jsonEncode({
            'id': clobberedId,
            'sku': 'PRD-2139',
            'stock_quantity': 0.0,
            'purchase_price': 15000.0,
            'selling_price': 16500.0,
          }),
          'status': 'pending',
          'retry_count': 0,
          'created_at': '2026-12-01T08:55:00.000',
        });

        // 2. Unapplied product stuck at 0 without any ADJ-EDIT row
        await db.db.update(
          'products',
          {'stock_quantity': 0.0, 'selling_price': 6000.0},
          where: 'id = ?',
          whereArgs: [unappliedId],
        );
        await db.db.update(
          'product_locations',
          {'qty_available': 0.0},
          where: 'product_id = ?',
          whereArgs: [unappliedId],
        );

        // Downgrade DB version marker to 24 and re-run migration v24 -> v25
        await db.db
            .delete('schema_migrations', where: 'version = ?', whereArgs: [25]);
        await db.db.setVersion(24);
        await DatabaseSchema.runMigrations(db.db,
            fromVersion: 24, toVersion: 25);
        await db.db.setVersion(25);

        // Verify Product 1 (clobbered) healed to 108 stock & 18000 / 19800 prices
        final healed1 = (await db.getProductById(clobberedId))!;
        expect(healed1.stockQuantity, equals(108.0));
        expect(healed1.purchasePrice, equals(18000.0));
        expect(healed1.sellingPrice, equals(19800.0));
        expect(
            await db.getProductStockAtLocation(clobberedId, 1), equals(108.0));
        final remainingBogusAdj = await db.db.query(
          'stock_adjustments',
          where: "ref_no = ?",
          whereArgs: ['ADJ-EDIT-$clobberedId-12345'],
        );
        expect(remainingBogusAdj, isEmpty);

        // Stale pending sync row for clobberedId was superseded by healed snapshot (stock=108)
        final pendingFor1 = await db.db.query(
          'sync_queue',
          where:
              "entity_type = 'product' AND entity_id = ? AND status = 'pending'",
          whereArgs: [clobberedId.toString()],
        );
        expect(pendingFor1, hasLength(1));
        final syncPayload =
            jsonDecode(pendingFor1.first['payload_json'] as String)
                as Map<String, dynamic>;
        expect(
            (syncPayload['stock_quantity'] as num).toDouble(), equals(108.0));

        // Verify Product 2 (legitimately sold out) remains 0.0
        final soldOutAfter = (await db.getProductById(soldOutId))!;
        expect(soldOutAfter.stockQuantity, equals(0.0));
        expect(await db.getProductStockAtLocation(soldOutId, 1), equals(0.0));

        // Verify Product 3 (Phase B unapplied received purchase) healed to 20.0 & sell 6500
        final healed3 = (await db.getProductById(unappliedId))!;
        expect(healed3.stockQuantity, equals(20.0));
        expect(healed3.sellingPrice, equals(6500.0));
        expect(
            await db.getProductStockAtLocation(unappliedId, 1), equals(20.0));

        // Re-running ensureSchemaMigration() MUST be 100% idempotent
        await db.ensureSchemaMigration();
        expect((await db.getProductById(clobberedId))!.stockQuantity,
            equals(108.0));
        expect((await db.getProductById(unappliedId))!.stockQuantity,
            equals(20.0));
        expect(
            (await db.getProductById(soldOutId))!.stockQuantity, equals(0.0));
      },
    );

    testWidgets(
      'PosTerminalScreen & ProductDetailDialog show live 108 stock and Main Branch HQ after multi-unit purchase',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        late int prodId;
        await tester.runAsync(() async {
          prodId = await db.addProduct(
            Product(
              name: 'Longi Himo10x 750watt A Grade',
              sku: 'PRD-2139',
              barcode: 'PRD-2139',
              categoryName: 'Solar Panel',
              brandName: 'Longi',
              unit: 'Piece (Pc)',
              purchasePrice: 15000.0,
              sellingPrice: 16500.0,
              stockQuantity: 0.0,
              manageStock: true,
            ),
          );

          await db.createPurchase(
            purchase: Purchase(
              refNo: 'PO-2026-101',
              supplierName: 'Longi Pakistan',
              locationId: 1,
              locationName: 'Main Branch HQ',
              totalAmount: 1944000.0,
              paidAmount: 1944000.0,
              status: 'received',
              paymentStatus: 'paid',
              createdAt: '2026-12-01 08:38:00',
              purchaseDate: '2026-12-01 08:38:00',
            ),
            items: [
              {
                'product_id': prodId,
                'product_name': 'Longi Himo10x 750watt A Grade',
                'sku': 'PRD-2139',
                'quantity': 3.0,
                'unit_multiplier': 36.0,
                'purchase_price': 648000.0,
                'selling_price': 19800.0,
                'subtotal': 1944000.0,
              },
            ],
          );
        });

        final settings = BusinessSettings(
          businessName: 'Alhdullilah Solar Agency',
          branchName: 'Main Branch HQ',
          currencySymbol: 'Rs',
          isConfigured: true,
        );

        // 1. Verify PosTerminalScreen displays "108 stk" and "Rs 19800" (NOT "Out")
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: ThemeService.lightTheme,
              home: Scaffold(
                body: PosTerminalScreen(settings: settings),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        });
        await tester.pumpAndSettle();

        expect(find.text('108 stk'), findsOneWidget);
        expect(find.text('Out'), findsNothing);
        expect(find.text('Rs 19,800'), findsOneWidget);

        // 2. Verify ProductDetailDialog displays live "108.00 Piece (Pc)" and "Main Branch HQ"
        final stalePassedProduct = Product(
          id: prodId,
          name: 'Longi Himo10x 750watt A Grade',
          sku: 'PRD-2139',
          barcode: 'PRD-2139',
          unit: 'Piece (Pc)',
          purchasePrice: 15000.0,
          sellingPrice: 16500.0,
          stockQuantity: 0.0,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeService.lightTheme,
            home: Scaffold(
              body: ProductDetailDialog(
                product: stalePassedProduct,
                settings: settings,
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        });
        await tester.pumpAndSettle();

        expect(find.text('Main Branch HQ'), findsWidgets);
        expect(find.text('108.00 Piece (Pc)'), findsOneWidget);
        expect(find.text('Rs 19,800.00'), findsWidgets);
      },
    );
  });
}
