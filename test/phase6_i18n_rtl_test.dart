import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/services/localization_service.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/widgets/stat_card.dart';

void main() {
  tearDown(() {
    PosLocalization.setActiveSettings(null);
  });

  group('Phase 6: i18n, RTL HTML Print & Urdu/Arabic Font Fallback', () {
    test(
        'ThemeService configures Urdu/Arabic fontFamilyFallback in Light and Dark themes',
        () {
      expect(
        ThemeService.lightTheme.textTheme.bodyMedium?.fontFamilyFallback,
        contains('NotoNaskhArabic'),
      );
      expect(
        ThemeService.darkTheme.textTheme.bodyMedium?.fontFamilyFallback,
        contains('NotoNaskhArabic'),
      );
    });

    test(
        'PrintService.applyRtlHtmlDirection injects dir="rtl" and RTL CSS for Urdu/Arabic',
        () {
      const baseHtml =
          '<!DOCTYPE html><html><head></head><body>Hi</body></html>';
      final urSettings = BusinessSettings(primaryLanguage: 'ur');
      final enSettings = BusinessSettings(primaryLanguage: 'en');

      final rtlOut =
          PrintService.applyRtlHtmlDirection(baseHtml, settings: urSettings);
      expect(rtlOut, contains('dir="rtl"'));
      expect(rtlOut, contains('lang="ur"'));
      expect(rtlOut, contains('data-smartpos-rtl="1"'));

      final ltrOut =
          PrintService.applyRtlHtmlDirection(baseHtml, settings: enSettings);
      expect(ltrOut, isNot(contains('dir="rtl"')));
    });

    test('Urdu and Arabic dictionaries translate new validation & branch keys',
        () {
      final ur = BusinessSettings(primaryLanguage: 'ur');
      final ar = BusinessSettings(primaryLanguage: 'ar');

      expect(
        PosLocalization.tr('Assigned Branch', settings: ur),
        'مقررہ برانچ',
      );
      expect(
        PosLocalization.tr('Cheque number is required', settings: ar),
        'رقم الشيك مطلوب',
      );
    });

    testWidgets('StatCard renders cleanly in RTL Urdu layout without overflow',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeService.lightTheme,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SizedBox(
                width: 260,
                height: 100,
                child: StatCard(
                  title: 'آج کی فروخت',
                  value: 'Rs 45,250',
                  subtitle: '12 بل',
                  icon: Icons.point_of_sale,
                  accentColor: Color(0xFF4F46E5),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
