import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/business_settings.dart';
import 'app_logger.dart';

class UrduFontOption {
  final String id;
  final String label;
  final String description;
  final List<String> fileCandidates;
  final String cssFontFamily;

  const UrduFontOption({
    required this.id,
    required this.label,
    required this.description,
    required this.fileCandidates,
    required this.cssFontFamily,
  });
}

/// Manages selectable Urdu/Arabic fonts (Noto Nastaliq Urdu, Jameel Noori
/// Nastaleeq, Noto Naskh Arabic, Noto Sans Arabic, Noto Kufi Arabic, Tahoma)
/// across Flutter UI themes, HTML receipts, and PDF exports.
class UrduFontService {
  UrduFontService._();

  static final Set<String> _loadedFamilies = <String>{};
  static final ValueNotifier<String> fontChangeNotifier =
      ValueNotifier<String>('system');

  static const String fontSystem = 'system';
  static const String fontNotoNastaliq = 'Noto Nastaliq Urdu';
  static const String fontJameelNoori = 'Jameel Noori Nastaleeq';
  static const String fontNotoNaskh = 'NotoNaskhArabic';
  static const String fontNotoSansArabic = 'NotoSansArabic';
  static const String fontNotoKufiArabic = 'NotoKufiArabic';
  static const String fontTahoma = 'Tahoma';

  static const List<UrduFontOption> options = [
    UrduFontOption(
      id: fontSystem,
      label: 'System Default (Auto)',
      description: 'Uses Segoe UI with clean Naskh/Tahoma fallback',
      fileCandidates: [],
      cssFontFamily: "'Segoe UI', 'Tahoma', 'Noto Naskh Arabic', sans-serif",
    ),
    UrduFontOption(
      id: fontJameelNoori,
      label: 'Jameel Noori Nastaleeq (نستعلیق)',
      description:
          'Classic Pakistani Nastaliq calligraphy for Urdu headings & bills',
      fileCandidates: [
        'Jameel Noori Nastaleeq.ttf',
        'Jameel Noori Nastaleeq Regular.ttf',
        'JameelNooriNastaleeq.ttf',
      ],
      cssFontFamily:
          "'Jameel Noori Nastaleeq', 'Noto Nastaliq Urdu', 'Noto Naskh Arabic', 'Tahoma', serif",
    ),
    UrduFontOption(
      id: fontNotoNastaliq,
      label: 'Noto Nastaliq Urdu (گوگل نستعلیق)',
      description: 'Modern Google Nastaliq Urdu script font',
      fileCandidates: [
        'NotoNastaliqUrdu-Regular.ttf',
        'NotoNastaliqUrdu.ttf',
        'NotoNastaliqUrdu-Bold.ttf',
      ],
      cssFontFamily:
          "'Noto Nastaliq Urdu', 'Jameel Noori Nastaleeq', 'Noto Naskh Arabic', 'Tahoma', serif",
    ),
    UrduFontOption(
      id: fontNotoNaskh,
      label: 'Noto Naskh Arabic (نسخ — واضح و صاف)',
      description:
          'Crisp high-legibility Naskh font for POS tables & thermal bills',
      fileCandidates: [
        'NotoNaskhArabic-Regular.ttf',
        'NotoNaskhArabic-Bold.ttf',
      ],
      cssFontFamily:
          "'Noto Naskh Arabic', 'Noto Sans Arabic', 'Tahoma', sans-serif",
    ),
    UrduFontOption(
      id: fontNotoSansArabic,
      label: 'Noto Sans Arabic (جدید سادہ اردو)',
      description: 'Clean geometric Sans-Serif Arabic/Urdu UI font',
      fileCandidates: [
        'NotoSansArabic-Regular.ttf',
        'NotoSansArabic-Bold.ttf',
      ],
      cssFontFamily: "'Noto Sans Arabic', 'Tahoma', sans-serif",
    ),
    UrduFontOption(
      id: fontNotoKufiArabic,
      label: 'Noto Kufi Arabic (کوفی)',
      description: 'Bold modern Kufi display font for store headers',
      fileCandidates: [
        'NotoKufiArabic-Regular.ttf',
        'NotoKufiArabic-Bold.ttf',
      ],
      cssFontFamily: "'Noto Kufi Arabic', 'Noto Sans Arabic', sans-serif",
    ),
    UrduFontOption(
      id: fontTahoma,
      label: 'Tahoma (Windows Classic)',
      description: 'Built-in Windows Urdu/Arabic compatible font',
      fileCandidates: [
        'tahoma.ttf',
        'tahomabd.ttf',
      ],
      cssFontFamily: "'Tahoma', 'Segoe UI', sans-serif",
    ),
  ];

  static UrduFontOption optionFor(String? fontKey) {
    final normalized = (fontKey ?? fontSystem).trim();
    for (final opt in options) {
      if (opt.id.toLowerCase() == normalized.toLowerCase()) return opt;
    }
    return options.first;
  }

  static UrduFontOption optionById(String id) => optionFor(id);

  static const Set<String> _bundledFamilies = <String>{
    fontNotoNastaliq,
    fontNotoNaskh,
    fontNotoSansArabic,
    fontNotoKufiArabic,
  };

  static File? resolveFontFileOnDisk(String fontKey, {bool bold = false}) {
    final opt = optionFor(fontKey);
    if (opt.fileCandidates.isEmpty) return null;
    final winDir = Platform.environment['WINDIR'] ?? r'C:\Windows';
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = bold && opt.fileCandidates.length > 1
        ? [opt.fileCandidates[1], opt.fileCandidates.first]
        : opt.fileCandidates;

    for (final fileName in candidates) {
      for (final path in [
        'assets/fonts/$fileName',
        '$exeDir\\data\\flutter_assets\\assets\\fonts\\$fileName',
        '$winDir\\Fonts\\$fileName',
      ]) {
        try {
          final file = File(path);
          if (file.existsSync()) return file;
        } catch (_) {}
      }
    }
    return null;
  }

  static bool isFontAvailableOnDevice(String fontKey) {
    final opt = optionFor(fontKey);
    if (opt.id == fontSystem) return true;
    if (_bundledFamilies.contains(opt.id)) return true;
    return resolveFontFileOnDisk(opt.id) != null;
  }

  /// Dynamically loads the chosen TTF into Flutter's font engine on Windows
  /// (and bundled assets) so settings changes apply immediately without restart.
  static Future<void> ensureFontLoaded(String? fontKey) async {
    final opt = optionFor(fontKey);
    if (opt.id != fontSystem && !_loadedFamilies.contains(opt.id)) {
      try {
        final loader = FontLoader(opt.id);
        bool addedAny = false;
        for (final fileName in opt.fileCandidates) {
          final winDir = Platform.environment['WINDIR'] ?? r'C:\Windows';
          final exeDir = File(Platform.resolvedExecutable).parent.path;
          final diskPaths = [
            'assets/fonts/$fileName',
            '$exeDir\\data\\flutter_assets\\assets\\fonts\\$fileName',
            '$winDir\\Fonts\\$fileName',
          ];
          bool loadedThis = false;
          try {
            final bundleBytes = await rootBundle.load('assets/fonts/$fileName');
            loader.addFont(Future<ByteData>.value(bundleBytes));
            addedAny = true;
            loadedThis = true;
          } catch (_) {}
          if (!loadedThis) {
            for (final p in diskPaths) {
              try {
                final f = File(p);
                if (f.existsSync()) {
                  final bytes = await f.readAsBytes();
                  loader.addFont(
                    Future<ByteData>.value(ByteData.sublistView(bytes)),
                  );
                  addedAny = true;
                  break;
                }
              } catch (_) {}
            }
          }
        }
        if (addedAny) {
          await loader.load();
          _loadedFamilies.add(opt.id);
        }
      } catch (e, st) {
        AppLogger.warning(
          'UrduFontService',
          'Failed loading font "${opt.id}"',
          e,
          st,
        );
      }
    }
    // Notify UI listeners after FontLoader completes so ThemeData rebuilds
    // with the loaded glyphs immediately.
    if (fontChangeNotifier.value == opt.id) {
      fontChangeNotifier.value =
          '${opt.id}_reload_${DateTime.now().microsecondsSinceEpoch}';
    }
    fontChangeNotifier.value = opt.id;
  }

  static String resolvedUiFontFamily(BusinessSettings? settings) {
    final primary = settings?.activePrimaryLanguage ?? 'en';
    final selected = optionFor(settings?.urduFontFamily).id;
    if (selected != fontSystem &&
        (primary == 'ur' ||
            primary == 'fa' ||
            primary == 'ar' ||
            primary == 'ps')) {
      if (isFontAvailableOnDevice(selected)) return selected;
    }
    return 'Segoe UI';
  }

  static List<String> resolvedFallbackFamilies(BusinessSettings? settings) {
    final selected = optionFor(settings?.urduFontFamily).id;
    final list = <String>[
      if (selected != fontSystem && isFontAvailableOnDevice(selected)) selected,
      if (isFontAvailableOnDevice(fontNotoNaskh)) fontNotoNaskh,
      if (isFontAvailableOnDevice(fontNotoSansArabic)) fontNotoSansArabic,
      'Tahoma',
      'Arial',
      'Segoe UI',
    ];
    return list.toSet().toList();
  }

  static String cssFontFamilyFor(BusinessSettings? settings) {
    final opt = optionFor(settings?.urduFontFamily);
    return opt.cssFontFamily;
  }

  /// Per-font baseline scale so script metrics align comfortably in the UI.
  /// - [fontNotoNastaliq] renders tall glyphs/line-height (`0.86`).
  /// - [fontJameelNoori] is visually more compact than Noto Nastaliq (`1.06`).
  static double baseFontScaleForFamily(String? familyId) {
    final selected = optionFor(familyId).id;
    if (selected == fontNotoNastaliq) return 0.86;
    if (selected == fontJameelNoori) return 1.06;
    return 1.0;
  }

  static double uiTextScaleFactor(BusinessSettings? settings) {
    final base = baseFontScaleForFamily(settings?.urduFontFamily);
    final custom = (settings?.uiFontScale ?? 1.0).clamp(0.75, 1.35).toDouble();
    return (base * custom).clamp(0.65, 1.50).toDouble();
  }

  static TextStyle? urduTextStyle(
    BusinessSettings? settings, {
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
  }) {
    final opt = optionFor(settings?.urduFontFamily);
    final family =
        opt.id != fontSystem && isFontAvailableOnDevice(opt.id) ? opt.id : null;
    final isNastaliq = opt.id == fontJameelNoori || opt.id == fontNotoNastaliq;
    final scale = uiTextScaleFactor(settings);
    final scaledSize = fontSize != null ? fontSize * scale : null;
    return TextStyle(
      fontFamily: family,
      fontFamilyFallback: resolvedFallbackFamilies(settings),
      fontSize: scaledSize,
      fontWeight: fontWeight,
      color: color,
      height: height ?? (isNastaliq ? 1.55 : null),
    );
  }
}
