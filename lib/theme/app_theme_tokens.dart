import 'package:flutter/material.dart';

/// Shared responsive breakpoints for desktop/tablet POS layouts.
abstract final class AppBreakpoints {
  static const double compact = 768;
  static const double medium = 1100;
  static const double expanded = 1440;
}

/// Shared spacing scale.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
}

/// Shared border-radius scale.
abstract final class AppRadius {
  static const double xs = 6;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 999;
}

/// Semantic Material 3 color tokens for Light and Dark POS modes.
@immutable
class AppColorTokens extends ThemeExtension<AppColorTokens> {
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color danger;
  final Color dangerContainer;
  final Color onDangerContainer;
  final Color info;
  final Color infoContainer;
  final Color onInfoContainer;
  final Color surfaceSubtle;
  final Color borderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color shortcutBg;
  final Color shortcutBorder;

  const AppColorTokens({
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.onDangerContainer,
    required this.info,
    required this.infoContainer,
    required this.onInfoContainer,
    required this.surfaceSubtle,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.shortcutBg,
    required this.shortcutBorder,
  });

  static const AppColorTokens light = AppColorTokens(
    success: Color(0xFF059669),
    successContainer: Color(0xFFDCFCE7),
    onSuccessContainer: Color(0xFF065F46),
    warning: Color(0xFFD97706),
    warningContainer: Color(0xFFFEF3C7),
    onWarningContainer: Color(0xFF92400E),
    danger: Color(0xFFDC2626),
    dangerContainer: Color(0xFFFEE2E2),
    onDangerContainer: Color(0xFF991B1B),
    info: Color(0xFF2563EB),
    infoContainer: Color(0xFFDBEAFE),
    onInfoContainer: Color(0xFF1E40AF),
    surfaceSubtle: Color(0xFFF1F5F9),
    borderSubtle: Color(0xFFE2E8F0),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF64748B),
    shortcutBg: Color(0xFFF1F5F9),
    shortcutBorder: Color(0xFFCBD5E1),
  );

  static const AppColorTokens dark = AppColorTokens(
    success: Color(0xFF34D399),
    successContainer: Color(0xFF064E3B),
    onSuccessContainer: Color(0xFFA7F3D0),
    warning: Color(0xFFFBBF24),
    warningContainer: Color(0xFF78350F),
    onWarningContainer: Color(0xFFFDE68A),
    danger: Color(0xFFF87171),
    dangerContainer: Color(0xFF7F1D1D),
    onDangerContainer: Color(0xFFFECACA),
    info: Color(0xFF60A5FA),
    infoContainer: Color(0xFF1E3A8A),
    onInfoContainer: Color(0xFFBFDBFE),
    surfaceSubtle: Color(0xFF0F172A),
    borderSubtle: Color(0xFF334155),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFF94A3B8),
    shortcutBg: Color(0xFF0F172A),
    shortcutBorder: Color(0xFF475569),
  );

  static AppColorTokens of(BuildContext context) {
    final ext = Theme.of(context).extension<AppColorTokens>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  AppColorTokens copyWith({
    Color? success,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? onDangerContainer,
    Color? info,
    Color? infoContainer,
    Color? onInfoContainer,
    Color? surfaceSubtle,
    Color? borderSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? shortcutBg,
    Color? shortcutBorder,
  }) {
    return AppColorTokens(
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      onDangerContainer: onDangerContainer ?? this.onDangerContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      onInfoContainer: onInfoContainer ?? this.onInfoContainer,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      shortcutBg: shortcutBg ?? this.shortcutBg,
      shortcutBorder: shortcutBorder ?? this.shortcutBorder,
    );
  }

  @override
  AppColorTokens lerp(ThemeExtension<AppColorTokens>? other, double t) {
    if (other is! AppColorTokens) return this;
    return AppColorTokens(
      success: Color.lerp(success, other.success, t)!,
      successContainer:
          Color.lerp(successContainer, other.successContainer, t)!,
      onSuccessContainer:
          Color.lerp(onSuccessContainer, other.onSuccessContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      onDangerContainer:
          Color.lerp(onDangerContainer, other.onDangerContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      shortcutBg: Color.lerp(shortcutBg, other.shortcutBg, t)!,
      shortcutBorder: Color.lerp(shortcutBorder, other.shortcutBorder, t)!,
    );
  }
}
