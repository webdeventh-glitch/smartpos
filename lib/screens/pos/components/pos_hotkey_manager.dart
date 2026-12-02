import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../services/keyboard_shortcuts_service.dart';

/// Handles dynamic keyboard shortcuts, function key mappings, and action dispatching
/// for the POS terminal interface.
class PosHotkeyManager {
  PosHotkeyManager._();

  /// Builds the complete map of [ShortcutActivator] to [VoidCallback] for the POS terminal.
  static Map<ShortcutActivator, VoidCallback> buildShortcuts({
    required VoidCallback onToggleProductPanel,
    VoidCallback? onOpenDrawer,
    VoidCallback? onPriceCheck,
    required VoidCallback onOpenCustomProductDialog,
    required VoidCallback onToggleWholesaleMode,
    required VoidCallback onUndo,
    required VoidCallback onRedo,
    required VoidCallback onIncrementLastItem,
    required VoidCallback onDecrementLastItem,
    required VoidCallback onRemoveLastItem,
    required VoidCallback onEscape,
    required VoidCallback onShowShortcuts,
    required bool isCartNotEmpty,
    required bool isEditingText,
    bool Function()? isEditingTextGetter,
    bool Function()? isRouteCurrentGetter,
    required Map<String, String> shortcutBindings,
    required VoidCallback Function(String actionId) callbackForAction,
  }) {
    bool canFire({bool blockWhileTyping = false}) {
      if (isRouteCurrentGetter != null && !isRouteCurrentGetter()) {
        return false;
      }
      if (blockWhileTyping) {
        final editing = isEditingTextGetter?.call() ?? isEditingText;
        if (editing) return false;
      }
      return true;
    }

    VoidCallback guarded(VoidCallback cb, {bool blockWhileTyping = false}) {
      return () {
        if (!canFire(blockWhileTyping: blockWhileTyping)) return;
        cb();
      };
    }

    final map = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyB, control: true):
          guarded(onToggleProductPanel),
      if (onOpenDrawer != null)
        const SingleActivator(LogicalKeyboardKey.keyD, control: true):
            guarded(onOpenDrawer),
      if (onPriceCheck != null)
        const SingleActivator(LogicalKeyboardKey.keyL, control: true):
            guarded(onPriceCheck),
      const SingleActivator(LogicalKeyboardKey.f11):
          guarded(onOpenCustomProductDialog),
      const SingleActivator(LogicalKeyboardKey.f12):
          guarded(onToggleWholesaleMode),
      const SingleActivator(LogicalKeyboardKey.keyW, alt: true):
          guarded(onToggleWholesaleMode),
      const SingleActivator(LogicalKeyboardKey.escape): guarded(onEscape),
      if (!isEditingText) ...{
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
            guarded(onUndo, blockWhileTyping: true),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true):
            guarded(onRedo, blockWhileTyping: true),
        if (isCartNotEmpty) ...{
          const SingleActivator(LogicalKeyboardKey.numpadAdd):
              guarded(onIncrementLastItem, blockWhileTyping: true),
          const SingleActivator(LogicalKeyboardKey.equal):
              guarded(onIncrementLastItem, blockWhileTyping: true),
          const SingleActivator(LogicalKeyboardKey.equal, shift: true):
              guarded(onIncrementLastItem, blockWhileTyping: true),
          const SingleActivator(LogicalKeyboardKey.numpadSubtract):
              guarded(onDecrementLastItem, blockWhileTyping: true),
          const SingleActivator(LogicalKeyboardKey.minus):
              guarded(onDecrementLastItem, blockWhileTyping: true),
          const SingleActivator(LogicalKeyboardKey.delete):
              guarded(onRemoveLastItem, blockWhileTyping: true),
        },
        const SingleActivator(LogicalKeyboardKey.slash, shift: true):
            guarded(onShowShortcuts, blockWhileTyping: true),
        const SingleActivator(LogicalKeyboardKey.question, shift: true):
            guarded(onShowShortcuts, blockWhileTyping: true),
        const SingleActivator(LogicalKeyboardKey.question):
            guarded(onShowShortcuts, blockWhileTyping: true),
      },
    };

    for (final spec in KeyboardShortcutsService.actions) {
      if (spec.isGlobalOrForm) continue;
      final assignedKey = shortcutBindings[spec.id] ?? spec.defaultKeyLabel;
      final logicalKey = KeyboardShortcutsService.parseFunctionKey(assignedKey);
      if (logicalKey != null) {
        map[SingleActivator(logicalKey)] = guarded(callbackForAction(spec.id));
      }
    }

    return map;
  }
}
