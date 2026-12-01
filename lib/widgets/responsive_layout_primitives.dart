import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme_tokens.dart';

/// Overflow-safe responsive page header that wraps actions cleanly on compact widths.
class AppPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final EdgeInsetsGeometry? padding;

  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final titleBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: AppSpacing.md),
        ],
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPrimary,
                  letterSpacing: -0.3,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 13,
                    color: tokens.textSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final content = LayoutBuilder(
      builder: (context, constraints) {
        if (actions.isEmpty) return titleBlock;
        if (constraints.maxWidth < AppBreakpoints.compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleBlock,
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: actions,
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              flex: 0,
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.end,
                children: actions,
              ),
            ),
          ],
        );
      },
    );

    if (padding != null) {
      return Padding(padding: padding!, child: content);
    }
    return content;
  }
}

/// Wraps any DataTable so it expands to full container width on wide screens
/// and scrolls horizontally without RenderFlex overflow on narrow screens.
class AppResponsiveTable extends StatelessWidget {
  final Widget child;
  final ScrollController? controller;

  const AppResponsiveTable({
    super.key,
    required this.child,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth:
                  constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
            ),
            child: child,
          ),
        );
      },
    );
  }
}

/// Overflow-safe Material 3 dialog wrapper that clamps width to viewport
/// and ensures content scrolls cleanly on short viewports or high text scaling.
class AppDialog extends StatelessWidget {
  final Widget? icon;
  final Widget? title;
  final Widget content;
  final List<Widget>? actions;
  final double maxWidth;
  final EdgeInsetsGeometry? contentPadding;

  const AppDialog({
    super.key,
    this.icon,
    this.title,
    required this.content,
    this.actions,
    this.maxWidth = 540,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final clampedWidth = math.min(maxWidth, math.max(280.0, screenW - 32.0));
    return AlertDialog(
      icon: icon,
      title: title,
      contentPadding:
          contentPadding ?? const EdgeInsets.fromLTRB(24, 16, 24, 16),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: clampedWidth,
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(child: content),
      ),
      actions: actions,
    );
  }
}
