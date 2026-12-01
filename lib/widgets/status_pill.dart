import 'package:flutter/material.dart';
import '../services/localization_service.dart';
import '../theme/app_theme_tokens.dart';

class StatusPill extends StatelessWidget {
  final String status;
  final String? customLabel;

  const StatusPill({super.key, required this.status, this.customLabel});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    Color bg;
    Color fg;
    final String label =
        customLabel ?? PosLocalization.tr(status.toUpperCase());

    switch (status.toLowerCase()) {
      case 'paid':
      case 'final':
      case 'received':
        bg = tokens.successContainer;
        fg = tokens.onSuccessContainer;
        break;
      case 'partial':
      case 'pending':
        bg = tokens.warningContainer;
        fg = tokens.onWarningContainer;
        break;
      case 'due':
      case 'out_of_stock':
        bg = tokens.dangerContainer;
        fg = tokens.onDangerContainer;
        break;
      case 'low_stock':
        bg = tokens.warningContainer;
        fg = tokens.onWarningContainer;
        break;
      case 'in_stock':
        bg = tokens.infoContainer;
        fg = tokens.onInfoContainer;
        break;
      case 'draft':
      case 'quotation':
      case 'suspended':
        bg = scheme.surfaceContainer;
        fg = tokens.textSecondary;
        break;
      default:
        bg = scheme.surfaceContainer;
        fg = tokens.textPrimary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
