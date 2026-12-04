import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/localization_service.dart';
import 'pos_ui_widgets.dart';

/// Speed shortcuts bottom footer bar for PosTerminalScreen.
class PosFooterBar extends StatelessWidget {
  final BusinessSettings settings;
  final Map<String, String> shortcutBindings;
  final bool isTouchFriendly;
  final bool isDark;
  final Color cardBg;
  final Color borderColor;
  final Color textSecondary;

  const PosFooterBar({
    super.key,
    required this.settings,
    required this.shortcutBindings,
    required this.isTouchFriendly,
    required this.isDark,
    required this.cardBg,
    required this.borderColor,
    required this.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            PosShortcutPill(
              keyLabel: shortcutBindings['help'] ?? 'F1',
              actionLabel:
                  '${PosLocalization.tr('Shortcuts Help', settings: settings)} (?)',
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: shortcutBindings['quickCash'] ?? 'F2',
              actionLabel:
                  PosLocalization.tr('Cash Checkout', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: shortcutBindings['customerSearch'] ?? 'F3',
              actionLabel: PosLocalization.tr('Customer', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: shortcutBindings['suspendSale'] ?? 'F4',
              actionLabel: PosLocalization.tr('Hold Bill', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: shortcutBindings['multiPay'] ?? 'F7',
              actionLabel: PosLocalization.tr(
                'Partial / Split Pay',
                settings: settings,
              ),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: shortcutBindings['clearCart'] ?? 'F8',
              actionLabel:
                  PosLocalization.tr('Reset Order', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: shortcutBindings['registerDetails'] ?? 'F10',
              actionLabel: PosLocalization.tr(
                'Shift Reconciliation',
                settings: settings,
              ),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: 'Ctrl+Z',
              actionLabel: PosLocalization.tr('Undo Cart', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: '↑ / ↓',
              actionLabel:
                  PosLocalization.tr('Select Item', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: '→/+  ←/-',
              actionLabel: PosLocalization.tr('Adjust Qty', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 10),
            PosShortcutPill(
              keyLabel: 'Esc',
              actionLabel:
                  PosLocalization.tr('Search Focus', settings: settings),
              isDark: isDark,
            ),
            const SizedBox(width: 24),
            Text(
              isTouchFriendly
                  ? PosLocalization.tr(
                      'Smart POS • Touch Mode Active',
                      settings: settings,
                    )
                  : PosLocalization.tr(
                      'Smart POS Engine • Multi-Industry',
                      settings: settings,
                    ),
              style: TextStyle(
                fontSize: 10,
                color: textSecondary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
