import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/business_settings.dart';
import '../theme/app_theme_tokens.dart';
import 'localization_service.dart';
import 'urdu_font_service.dart';

class ThemeService {
  static final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier(ThemeMode.light);
  static final ValueNotifier<bool> touchFriendlyNotifier = ValueNotifier(false);

  @visibleForTesting
  static String? prefsFilePathOverride;

  static bool get isDark => themeModeNotifier.value == ThemeMode.dark;
  static bool get isTouchFriendly => touchFriendlyNotifier.value;

  static File? _resolvePrefsFile() {
    try {
      if (prefsFilePathOverride != null && prefsFilePathOverride!.isNotEmpty) {
        return File(prefsFilePathOverride!);
      }
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final base = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Platform.environment['HOME'];
      if (base == null || base.trim().isEmpty) return null;
      final dir = Directory('$base${Platform.pathSeparator}SmartPOS');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}ui_prefs.json');
    } catch (_) {
      return null;
    }
  }

  /// Loads persisted theme mode synchronously on startup to prevent light-mode flash.
  static void loadSavedTheme() {
    try {
      final f = _resolvePrefsFile();
      if (f == null || !f.existsSync()) return;
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is Map<String, dynamic>) {
        final modeStr =
            (raw['themeMode'] as String? ?? '').trim().toLowerCase();
        if (modeStr == 'dark') {
          themeModeNotifier.value = ThemeMode.dark;
        } else if (modeStr == 'light') {
          themeModeNotifier.value = ThemeMode.light;
        } else if (modeStr == 'system') {
          themeModeNotifier.value = ThemeMode.system;
        }
      }
    } catch (_) {
      // Ignore corrupt preference file and keep default light theme.
    }
  }

  static void _persistThemeMode(ThemeMode mode) {
    try {
      final f = _resolvePrefsFile();
      if (f == null) return;
      final modeStr = switch (mode) {
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
        ThemeMode.light => 'light',
      };
      f.writeAsStringSync(
        jsonEncode({'themeMode': modeStr}),
        flush: true,
      );
    } catch (_) {
      // Non-fatal: in-memory theme switch still applies.
    }
  }

  static void toggleTheme() {
    setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  static void setMode(ThemeMode mode) {
    themeModeNotifier.value = mode;
    _persistThemeMode(mode);
  }

  static void setTouchFriendly(bool enabled) {
    touchFriendlyNotifier.value = enabled;
  }

  static void toggleTouchFriendly() {
    touchFriendlyNotifier.value = !touchFriendlyNotifier.value;
  }

  static ScrollBehavior get scrollBehavior =>
      const MaterialScrollBehavior().copyWith(
        dragDevices: {
          PointerDeviceKind.mouse,
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.trackpad,
        },
      );

  static const Color _brandSeed = Color(0xFF4F46E5);
  static const Color _brandSecondary = Color(0xFF10B981);

  static TextTheme _buildTextTheme(
    Color primary,
    Color secondary, {
    String? fontFamily,
    List<String>? fontFallback,
  }) {
    const tabular = [FontFeature.tabularFigures()];
    return TextTheme(
      headlineMedium: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: primary,
        letterSpacing: -0.3,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: primary,
        letterSpacing: -0.2,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: primary,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      titleSmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: primary,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      bodyLarge: TextStyle(
        fontSize: 14,
        color: primary,
        fontFeatures: tabular,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        color: primary,
        fontFeatures: tabular,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        color: secondary,
        fontFeatures: tabular,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      labelLarge: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: primary,
        fontFeatures: tabular,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
      labelMedium: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: secondary,
        fontFeatures: tabular,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
      ),
    );
  }

  // ================= LIGHT THEME =================
  static ThemeData get lightTheme =>
      buildLightTheme(PosLocalization.currentSettings);

  static ThemeData buildLightTheme([BusinessSettings? settings]) {
    final fontFamily = UrduFontService.resolvedUiFontFamily(settings);
    final fontFallback = UrduFontService.resolvedFallbackFamilies(settings);
    final scheme = ColorScheme.fromSeed(
      seedColor: _brandSeed,
      brightness: Brightness.light,
      primary: _brandSeed,
      secondary: _brandSecondary,
      surface: Colors.white,
    ).copyWith(
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF8FAFC),
      surfaceContainer: const Color(0xFFF1F5F9),
      surfaceContainerHigh: const Color(0xFFE2E8F0),
      outline: const Color(0xFFCBD5E1),
      outlineVariant: const Color(0xFFE2E8F0),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      visualDensity:
          isTouchFriendly ? VisualDensity.standard : VisualDensity.compact,
      materialTapTargetSize: isTouchFriendly
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      scaffoldBackgroundColor: const Color(0xFFF8FAFC),
      colorScheme: scheme,
      textTheme: _buildTextTheme(
        AppColorTokens.light.textPrimary,
        AppColorTokens.light.textSecondary,
        fontFamily: fontFamily,
        fontFallback: fontFallback,
      ),
      extensions: const <ThemeExtension<dynamic>>[AppColorTokens.light],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFF1E293B)),
        titleTextStyle: TextStyle(
          color: const Color(0xFF0F172A),
          fontSize: 16,
          fontWeight: FontWeight.w800,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFFE2E8F0),
        thickness: 1,
        space: 1,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStateProperty.all(const Color(0xFF94A3B8)),
        trackColor: WidgetStateProperty.all(const Color(0xFFF1F5F9)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: _brandSeed, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.8),
        ),
        errorStyle: const TextStyle(
          color: Color(0xFFDC2626),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          backgroundColor: _brandSeed,
          foregroundColor: Colors.white,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          backgroundColor: _brandSeed,
          foregroundColor: Colors.white,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          side: const BorderSide(color: Color(0xFFCBD5E1)),
          foregroundColor: const Color(0xFF0F172A),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          foregroundColor: _brandSeed,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm)),
          ),
          side: WidgetStateProperty.all(
              const BorderSide(color: Color(0xFFE2E8F0))),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFFF1F5F9),
        selectedColor: _brandSeed.withValues(alpha: 0.14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm)),
        labelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A)),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: _brandSeed,
        unselectedLabelColor: Color(0xFF64748B),
        indicatorColor: _brandSeed,
        dividerColor: Color(0xFFE2E8F0),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
        headingTextStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF475569),
        ),
        dataTextStyle: const TextStyle(
          fontSize: 13,
          color: Color(0xFF0F172A),
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        dividerThickness: 1,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(AppRadius.xs),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm)),
      ),
    );
  }

  // ================= DARK THEME =================
  static ThemeData get darkTheme =>
      buildDarkTheme(PosLocalization.currentSettings);

  static ThemeData buildDarkTheme([BusinessSettings? settings]) {
    final fontFamily = UrduFontService.resolvedUiFontFamily(settings);
    final fontFallback = UrduFontService.resolvedFallbackFamilies(settings);
    const darkBg = Color(0xFF0B0F19);
    const darkSurface = Color(0xFF1E293B);
    const darkBorder = Color(0xFF334155);
    const darkText = Color(0xFFF8FAFC);
    const darkSubtext = Color(0xFF94A3B8);
    const accentIndigo = Color(0xFF6366F1);

    final scheme = ColorScheme.fromSeed(
      seedColor: _brandSeed,
      brightness: Brightness.dark,
      primary: accentIndigo,
      secondary: _brandSecondary,
      surface: darkSurface,
    ).copyWith(
      surfaceContainerLowest: darkBg,
      surfaceContainerLow: const Color(0xFF0F172A),
      surfaceContainer: darkSurface,
      surfaceContainerHigh: const Color(0xFF283548),
      outline: const Color(0xFF475569),
      outlineVariant: darkBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      visualDensity:
          isTouchFriendly ? VisualDensity.standard : VisualDensity.compact,
      materialTapTargetSize: isTouchFriendly
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      scaffoldBackgroundColor: darkBg,
      colorScheme: scheme,
      textTheme: _buildTextTheme(
        darkText,
        darkSubtext,
        fontFamily: fontFamily,
        fontFallback: fontFallback,
      ),
      extensions: const <ThemeExtension<dynamic>>[AppColorTokens.dark],
      appBarTheme: AppBarTheme(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: darkText),
        titleTextStyle: TextStyle(
          color: darkText,
          fontSize: 16,
          fontWeight: FontWeight.w800,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: const BorderSide(color: darkBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        titleTextStyle: const TextStyle(
            color: darkText, fontSize: 18, fontWeight: FontWeight.bold),
      ),
      dividerTheme: const DividerThemeData(
        color: darkBorder,
        thickness: 1,
        space: 1,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(8),
        radius: const Radius.circular(4),
        thumbColor: WidgetStateProperty.all(const Color(0xFF64748B)),
        trackColor: WidgetStateProperty.all(const Color(0xFF0F172A)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF0F172A),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        hintStyle: const TextStyle(color: darkSubtext, fontSize: 13),
        labelStyle: const TextStyle(color: darkSubtext, fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: accentIndigo, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: Color(0xFFF87171), width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          borderSide: const BorderSide(color: Color(0xFFF87171), width: 1.8),
        ),
        errorStyle: const TextStyle(
          color: Color(0xFFF87171),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          backgroundColor: accentIndigo,
          foregroundColor: Colors.white,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          backgroundColor: accentIndigo,
          foregroundColor: Colors.white,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          side: const BorderSide(color: darkBorder),
          foregroundColor: darkText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm)),
          foregroundColor: const Color(0xFF818CF8),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm)),
          ),
          side: WidgetStateProperty.all(const BorderSide(color: darkBorder)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFF0F172A),
        selectedColor: accentIndigo.withValues(alpha: 0.28),
        side: const BorderSide(color: darkBorder),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm)),
        labelStyle: const TextStyle(
            fontSize: 12, fontWeight: FontWeight.w600, color: darkText),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: Color(0xFF818CF8),
        unselectedLabelColor: darkSubtext,
        indicatorColor: accentIndigo,
        dividerColor: darkBorder,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStateProperty.all(const Color(0xFF0F172A)),
        headingTextStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: darkSubtext,
        ),
        dataTextStyle: const TextStyle(
          fontSize: 13,
          color: darkText,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        dividerThickness: 1,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: const BorderSide(color: darkBorder),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(AppRadius.xs),
          border: Border.all(color: darkBorder),
        ),
        textStyle: const TextStyle(color: darkText, fontSize: 12),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sm)),
      ),
    );
  }
}
