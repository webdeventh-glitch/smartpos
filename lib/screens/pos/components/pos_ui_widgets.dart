import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../services/localization_service.dart';
import '../../../services/urdu_font_service.dart';

/// Compact keyboard shortcut badge displayed inside POS buttons and inputs.
class PosShortcutBadge extends StatelessWidget {
  final String keyLabel;
  final bool onSolid;
  final Color? fgColor;
  final bool isDark;

  const PosShortcutBadge({
    super.key,
    required this.keyLabel,
    this.onSolid = false,
    this.fgColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final customFg = fgColor;
    final fg = onSolid
        ? Colors.white
        : (customFg ?? (isDark ? Colors.white : const Color(0xFF334155)));
    final bg = onSolid
        ? Colors.white.withValues(alpha: 0.20)
        : (customFg != null
            ? customFg.withValues(alpha: 0.12)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)));
    final border = onSolid
        ? Colors.white.withValues(alpha: 0.35)
        : (customFg != null
            ? customFg.withValues(alpha: 0.35)
            : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)));

    return Directionality(
      textDirection: ui.TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: border, width: 0.8),
        ),
        child: Text(
          keyLabel,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            color: fg,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }
}

/// Inline key + action pill used in the POS footer shortcut bar.
class PosShortcutPill extends StatelessWidget {
  final String keyLabel;
  final String actionLabel;
  final bool isDark;

  const PosShortcutPill({
    super.key,
    required this.keyLabel,
    required this.actionLabel,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Directionality(
          textDirection: ui.TextDirection.ltr,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              keyLabel,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Builder(
          builder: (context) {
            final baseColor =
                isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
            final idx = actionLabel.indexOf(' · ');
            if (idx <= 0 || idx + 3 >= actionLabel.length) {
              return Text(
                actionLabel,
                style: TextStyle(
                  fontSize: 10,
                  color: baseColor,
                  fontWeight: FontWeight.w600,
                ),
              );
            }
            final scale =
                PosLocalization.currentSettings?.secondaryFontScale ?? 0.82;
            return Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 10,
                  color: baseColor,
                  fontWeight: FontWeight.w600,
                ),
                children: [
                  TextSpan(text: actionLabel.substring(0, idx)),
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: actionLabel.substring(idx + 3),
                    style: TextStyle(
                      fontSize: (10.0 * scale).clamp(7.5, 10.0),
                      color: baseColor,
                      fontWeight: FontWeight.w500,
                      fontFamilyFallback:
                          UrduFontService.resolvedFallbackFamilies(
                        PosLocalization.currentSettings,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Keybinding legend row used in the POS keyboard shortcuts modal.
class PosShortcutRow extends StatelessWidget {
  final String shortcutKey;
  final String description;
  final bool isDark;

  const PosShortcutRow({
    super.key,
    required this.shortcutKey,
    required this.description,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 46,
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF312E81) : const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF4338CA) : const Color(0xFFC7D2FE),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              shortcutKey,
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color:
                    isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5),
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              description,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color:
                    isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact top-bar action icon button used in the POS terminal header.
class PosTopIconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
  final String? tooltip;
  final bool isDark;

  const PosTopIconBtn({
    super.key,
    required this.icon,
    required this.onTap,
    this.color,
    this.tooltip,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: tooltip ?? '',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Icon(
              icon,
              size: 16,
              color: color ??
                  (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Category/brand/rack filter pill button in the POS catalog pane.
class PosFilterBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final int? count;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final bool isDark;

  const PosFilterBtn({
    super.key,
    required this.icon,
    required this.label,
    this.count,
    this.isSelected = false,
    this.onTap,
    this.onClear,
    this.isDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? const Color(0xFF312E81) : const Color(0xFFEEF2FF))
              : cardBg,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? const Color(0xFF4F46E5) : borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected
                  ? (isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5))
                  : textSecondary,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isSelected
                      ? (isDark
                          ? const Color(0xFFA5B4FC)
                          : const Color(0xFF4F46E5))
                      : textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF4F46E5)
                      : (isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? Colors.white : textSecondary,
                  ),
                ),
              ),
            ],
            if (isSelected && onClear != null) ...[
              const SizedBox(width: 4),
              InkWell(
                onTap: onClear,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.close,
                    size: 12,
                    color: isDark
                        ? const Color(0xFFA5B4FC)
                        : const Color(0xFF4F46E5),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
