import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/providers/cart_provider.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/utils/input_validators.dart';
import 'package:desktop_starter/widgets/responsive_layout_primitives.dart';
import 'package:desktop_starter/widgets/stat_card.dart';
import 'package:desktop_starter/widgets/status_pill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Audit Fixes Regression Suite', () {
    late String dbPath;
    late DatabaseService db;

    setUp(() async {
      BaseRepository.enforceAccountBalanceGuard = false;
      dbPath = p.join(
        Directory.systemTemp.path,
        'smartpos_audit_reg_${DateTime.now().microsecondsSinceEpoch}.db',
      );
      db = await DatabaseService.initialize(customPath: dbPath);
    });

    tearDown(() async {
      BaseRepository.enforceAccountBalanceGuard = true;
      await DatabaseService.closeOpenInstanceIfPathMatches(dbPath);
      final file = File(dbPath);
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    });

    test(
      'Tentative 15000 product -> pending then received purchase batch at 19500 shows stock & 19500 price',
      () async {
        final prodId = await db.addProduct(
          Product(
            name: 'Inverter Battery 180Ah',
            sku: 'BAT-180-01',
            barcode: 'BAT-180-01',
            purchasePrice: 15000.0,
            sellingPrice: 15000.0,
            stockQuantity: 0.0,
            unit: 'Pc',
            manageStock: true,
          ),
        );

        // Purchase initially saved as pending with new batch at 19500
        final purchaseId = await db.createPurchase(
          purchase: Purchase(
            refNo: 'PO-19500-01',
            supplierName: 'Power Distributors',
            locationId: 0, // intentionally 0 to verify normalization -> 1
            status: 'pending',
            paymentStatus: 'due',
            totalAmount: 97500.0,
            paidAmount: 0.0,
            purchaseDate: '2026-12-01',
            createdAt: DateTime.now().toIso8601String(),
          ),
          items: [
            {
              'product_id': prodId,
              'product_name': 'Inverter Battery 180Ah',
              'sku': 'BAT-180-01',
              'quantity': 5.0,
              'unit_cost': 19500.0,
              'selling_price': 19500.0,
              'batch_number': 'BATCH-NEW-19500',
              'expiry_date': '2027-12-01',
            },
          ],
        );

        // Before receiving, no active batch is available
        final beforeBatches = await db.getActiveBatchesForProduct(prodId);
        expect(beforeBatches, isEmpty);

        // Mark purchase received
        final ok = await db.updatePurchaseStatus(purchaseId, 'received');
        expect(ok, isTrue);

        // Verify location 1 stock is 5.0 (NOT "No Stock")
        final locStock = await db.getProductStockAtLocation(prodId, 1);
        expect(locStock, equals(5.0));

        // Verify active batch is visible at location 1 with qty=5.0 & sellingPrice=19500
        final activeBatches = await db.getActiveBatchesForProduct(prodId);
        expect(activeBatches, hasLength(1));
        expect(activeBatches.first.locationId, equals(1));
        expect(activeBatches.first.batchNumber, equals('BATCH-NEW-19500'));
        expect(activeBatches.first.quantity, equals(5.0));
        expect(activeBatches.first.sellingPrice, equals(19500.0));

        // Verify CartNotifier preserves 19500 batch price across unit change
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final prod = (await db.getProductById(prodId))!;
        container.read(cartProvider.notifier).addProduct(
              prod,
              batchNumber: activeBatches.first.batchNumber,
              customUnitPrice: activeBatches.first.sellingPrice,
              selectedBatchNumber: activeBatches.first.batchNumber,
            );
        expect(container.read(cartProvider).items.first.unitPrice, 19500.0);
        expect(container.read(cartProvider).items.first.basePrice, 19500.0);
        container
            .read(cartProvider.notifier)
            .changeItemUnit(0, 'Box (2 Pc)', 2.0);
        expect(container.read(cartProvider).items.first.unitPrice, 39000.0);
      },
    );

    test(
      'Serial purchase stores quantity 1.0 per serial and ensureSchemaMigration is idempotent',
      () async {
        final prodId = await db.addProduct(
          Product(
            name: 'Router X1',
            sku: 'RTR-X1',
            barcode: 'RTR-X1',
            purchasePrice: 5000.0,
            sellingPrice: 6500.0,
            stockQuantity: 0.0,
            unit: 'Pc',
          ),
        );

        await db.createPurchase(
          purchase: Purchase(
            refNo: 'PUR-SN-01',
            supplierName: 'Tech Hub',
            locationId: 1,
            status: 'received',
            paymentStatus: 'paid',
            totalAmount: 15000.0,
            paidAmount: 15000.0,
            purchaseDate: '2026-12-01',
            createdAt: DateTime.now().toIso8601String(),
          ),
          items: [
            {
              'product_id': prodId,
              'product_name': 'Router X1',
              'sku': 'RTR-X1',
              'quantity': 3.0,
              'unit_cost': 5000.0,
              'selling_price': 6500.0,
              'batch_number': 'LOT-SN-1',
              'serials': ['SN-001', 'SN-002', 'SN-003'],
            },
          ],
        );

        final serialRows = await db.getProductSerialsBatches(prodId);
        expect(serialRows, hasLength(3));
        for (final row in serialRows) {
          expect(row.quantity, equals(1.0));
        }

        // Now test non-serial batch + partial sale + idempotent ensureSchemaMigration
        final batchProdId = await db.addProduct(
          Product(
            name: 'Motor Oil 4L',
            sku: 'OIL-4L',
            barcode: 'OIL-4L',
            purchasePrice: 4000.0,
            sellingPrice: 4800.0,
            stockQuantity: 0.0,
            unit: 'Can',
          ),
        );
        await db.createPurchase(
          purchase: Purchase(
            refNo: 'PUR-OIL-01',
            supplierName: 'Lube Co',
            locationId: 1,
            status: 'received',
            paymentStatus: 'paid',
            totalAmount: 40000.0,
            paidAmount: 40000.0,
            purchaseDate: '2026-12-01',
            createdAt: DateTime.now().toIso8601String(),
          ),
          items: [
            {
              'product_id': batchProdId,
              'product_name': 'Motor Oil 4L',
              'sku': 'OIL-4L',
              'quantity': 10.0,
              'unit_cost': 4000.0,
              'selling_price': 4800.0,
              'batch_number': 'OIL-B1',
            },
          ],
        );

        // Simulate selling 4 units from batch
        await db.db.rawUpdate(
          'UPDATE product_serials_batches SET quantity = 6.0 WHERE product_id = ? AND batch_number = ?',
          [batchProdId, 'OIL-B1'],
        );

        // Running ensureSchemaMigration must NOT reset batch quantity back to 10.0
        await db.ensureSchemaMigration();
        final afterBatches = await db.getActiveBatchesForProduct(batchProdId);
        expect(afterBatches.first.quantity, equals(6.0));
      },
    );

    test(
      'InputValidators rejects invalid email/phone/username & hierarchical secondary units compute Piece -> Pack -> Container',
      () {
        expect(
          InputValidators.email(
              'admin@alhamdullilahsolaragency.comsd fsd 4453'),
          isNotNull,
        );
        expect(InputValidators.email('admin@solaragency.com'), isNull);
        expect(InputValidators.phone('0347328wwerwer'), isNotNull);
        expect(InputValidators.phone('+92 300 1234567'), isNull);
        expect(InputValidators.username('bad user'), isNotNull);
        expect(InputValidators.username('webdeventh'), isNull);

        // Piece (1) -> Pack (36 Piece) -> Container (10 Pack = 360 Piece)
        const units = [
          ProductSecondaryUnit(
            unitName: 'Pack (Pkt)',
            shortName: 'Pkt',
            quantityPerParent: 36,
          ),
          ProductSecondaryUnit(
            unitName: 'Container',
            shortName: 'Cnt',
            quantityPerParent: 10,
            parentUnitName: 'Pack (Pkt)',
          ),
        ];
        expect(units[0].resolveBaseMultiplier(units), equals(36.0));
        expect(units[1].resolveBaseMultiplier(units), equals(360.0));
      },
    );

    testWidgets(
      'M3 responsive primitives & StatCard/StatusPill render with zero RenderFlex overflow in Light & Dark at 360px + 1.25x text scale',
      (tester) async {
        for (final theme in [ThemeService.lightTheme, ThemeService.darkTheme]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 640),
                  textScaler: TextScaler.linear(1.25),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppPageHeader(
                          title: 'Purchases & Restocking Workspace',
                          subtitle:
                              'Manage incoming supplier shipments, purchase invoices, and vendor payables.',
                          actions: [
                            FilledButton.icon(
                              onPressed: () {},
                              icon: const Icon(Icons.add),
                              label: const Text('Add Purchase'),
                            ),
                            OutlinedButton(
                              onPressed: () {},
                              child: const Text('Export'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const StatCard(
                          title: 'Total Inventory Value',
                          value: 'Rs 1,950,000.00',
                          subtitle: 'Active Batches',
                          icon: Icons.inventory_2_outlined,
                          accentColor: Color(0xFF4F46E5),
                        ),
                        const SizedBox(height: 8),
                        const Wrap(
                          spacing: 8,
                          children: [
                            StatusPill(status: 'paid'),
                            StatusPill(status: 'pending'),
                            StatusPill(status: 'out_of_stock'),
                            StatusPill(status: 'in_stock'),
                          ],
                        ),
                        const SizedBox(height: 12),
                        AppResponsiveTable(
                          child: DataTable(
                            columns: const [
                              DataColumn(label: Text('SKU')),
                              DataColumn(label: Text('PRODUCT NAME')),
                              DataColumn(label: Text('BATCH')),
                              DataColumn(label: Text('STOCK')),
                              DataColumn(label: Text('PRICE')),
                            ],
                            rows: const [
                              DataRow(cells: [
                                DataCell(Text('BAT-180-01')),
                                DataCell(Text('Inverter Battery 180Ah')),
                                DataCell(Text('BATCH-NEW-19500')),
                                DataCell(Text('5 Pc')),
                                DataCell(Text('Rs 19,500.00')),
                              ]),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
