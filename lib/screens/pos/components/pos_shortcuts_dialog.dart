import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/keyboard_shortcuts_service.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/smart_menu_dropdown.dart';
import 'pos_ui_widgets.dart';

/// Shows the customizable keyboard shortcuts help modal for the POS terminal.
class PosShortcutsDialog {
  static void show(
    BuildContext context, {
    required BusinessSettings settings,
    required Map<String, String> shortcutBindings,
    required Future<DatabaseService> dbFuture,
    required ValueChanged<BusinessSettings> onSettingsUpdated,
    required void Function(String encoded, Map<String, String> resolved)
        onBindingsSaved,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    bool isCustomizing = false;
    final draftBindings = Map<String, String>.from(shortcutBindings);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: 8,
          backgroundColor: cardBg,
          child: Container(
            width: 560,
            constraints: const BoxConstraints(maxHeight: 620),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF312E81)
                                  : const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.keyboard_rounded,
                              color: isDark
                                  ? const Color(0xFFA5B4FC)
                                  : const Color(0xFF4F46E5),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        PosLocalization.tr(
                                          'POS Terminal Shortcuts',
                                          settings: settings,
                                        ),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 17,
                                          color: textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    PosShortcutBadge(
                                      keyLabel: 'F1 / ?',
                                      isDark: isDark,
                                    ),
                                  ],
                                ),
                                Text(
                                  isCustomizing
                                      ? 'Reassign F-keys for cashier operations and save'
                                      : 'Quick keyboard hotkeys for rapid cashier operation',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton.icon(
                          onPressed: () =>
                              setDlgState(() => isCustomizing = !isCustomizing),
                          icon: Icon(
                            isCustomizing
                                ? Icons.visibility_outlined
                                : Icons.tune_rounded,
                            size: 16,
                          ),
                          label: Text(
                            isCustomizing ? 'Preview' : 'Customize F-Keys',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.close,
                            size: 20,
                            color: textSecondary,
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          splashRadius: 18,
                        ),
                      ],
                    ),
                  ],
                ),
                Divider(height: 20, color: borderColor),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        ...KeyboardShortcutsService.actions.map((spec) {
                          final currentKey =
                              draftBindings[spec.id] ?? spec.defaultKeyLabel;
                          if (!isCustomizing || spec.isGlobalOrForm) {
                            return PosShortcutRow(
                              shortcutKey: currentKey,
                              description: spec.label,
                              isDark: isDark,
                            );
                          }
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 96,
                                  child: SmartMenuDropdown<String>(
                                    value: KeyboardShortcutsService
                                            .customizableFKeys
                                            .contains(currentKey)
                                        ? currentKey
                                        : spec.defaultKeyLabel,
                                    items: KeyboardShortcutsService
                                        .customizableFKeys,
                                    menuMinWidth: 110,
                                    textStyle: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                    ),
                                    labelBuilder: (k) => k,
                                    onChanged: (newKey) => setDlgState(
                                      () => draftBindings[spec.id] = newKey,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    spec.label,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        PosShortcutRow(
                          shortcutKey: 'F11',
                          description: 'Custom Product / Ad-hoc Item',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: 'F12',
                          description: 'Toggle Wholesale Pricing Mode',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: '↑ / ↓',
                          description:
                              'Navigate Cart Items (or Search Results)',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: '→ / +  |  ← / -',
                          description:
                              'Increase / Decrease Selected (or Last) Item Qty',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: 'F3 / Ctrl+K',
                          description:
                              'Open Live Customer Search (Type & Enter)',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: 'Ctrl+N',
                          description:
                              'Quick Create Product in Catalog & Add to Cart',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: 'Ctrl+Q',
                          description: 'Edit Selected Item Quantity',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: 'Ctrl+E',
                          description: 'Edit Selected Item Price / Discount',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: 'Del',
                          description: 'Remove Selected Item from Cart',
                          isDark: isDark,
                        ),
                        PosShortcutRow(
                          shortcutKey: '2*SKU',
                          description:
                              'Multiply Quantity Prefix on Barcode / Search',
                          isDark: isDark,
                        ),
                        if (settings.enableVoiceSearch)
                          PosShortcutRow(
                            shortcutKey: 'Ctrl+M',
                            description: 'Voice Product Search (Mic)',
                            isDark: isDark,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (isCustomizing)
                      TextButton(
                        onPressed: () {
                          setDlgState(() {
                            for (final a in KeyboardShortcutsService.actions) {
                              draftBindings[a.id] = a.defaultKeyLabel;
                            }
                          });
                        },
                        child: const Text('Reset Defaults'),
                      )
                    else
                      const SizedBox.shrink(),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isCustomizing) ...[
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 11,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            icon: const Icon(Icons.save_rounded, size: 16),
                            label: const Text(
                              'Save Bindings',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            onPressed: () async {
                              final encoded =
                                  KeyboardShortcutsService.encodeBindings(
                                draftBindings,
                              );
                              final db = await dbFuture;
                              final updated = settings.copyWith(
                                keyboardShortcutsJson: encoded,
                              );
                              await db.updateBusinessSettings(updated);
                              onSettingsUpdated(updated);
                              onBindingsSaved(
                                encoded,
                                KeyboardShortcutsService.resolveBindings(
                                  encoded,
                                ),
                              );
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                          ),
                          const SizedBox(width: 10),
                        ],
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text(
                            'Close',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
