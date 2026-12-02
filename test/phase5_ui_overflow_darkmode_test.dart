import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/products/import_products_screen.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/widgets/data_table_pagination_bar.dart';
import 'package:desktop_starter/widgets/universal_print_preview_dialog.dart';

void main() {
  group('Phase 5: Overflow & Dark Mode Widget Verification', () {
    testWidgets('DataTablePaginationBar renders cleanly at narrow width & RTL',
        (tester) async {
      tester.view.physicalSize = const Size(480, 300);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.darkTheme,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: DataTablePaginationBar(
                currentPage: 2,
                totalItems: 250,
                pageSize: 25,
                onPageChanged: (_) {},
                onPageSizeChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '58mm UniversalPrintPreviewDialog renders without overflow at 1280x720',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.darkTheme,
          home: Scaffold(
            body: UniversalPrintPreviewDialog(
              title: 'Receipt Preview',
              htmlContent: '<html><body><p>Test 58mm Receipt</p></body></html>',
              settings: BusinessSettings(receiptPaperSize: '58mm'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ImportProductsScreen renders in Dark Mode at 1280x720 without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.darkTheme,
          home: ImportProductsScreen(settings: BusinessSettings()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
