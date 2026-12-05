import 'dart:async';
import 'package:flutter/material.dart';
import '../services/localization_service.dart';

/// App-wide top-right, closable toast notification system.
///
/// Drop-in replacement for `ScaffoldMessenger.of(context)` so all notifications
/// appear at the top-right corner with a close button instead of covering
/// bottom action bars.
class AppToast {
  AppToast._();

  static OverlayEntry? _activeEntry;

  static AppToastMessenger of(BuildContext context) {
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    return AppToastMessenger._(overlay);
  }

  static void showSnackBar(BuildContext context, SnackBar snackBar) {
    of(context).showSnackBar(snackBar);
  }

  static void dismiss() {
    final entry = _activeEntry;
    _activeEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }
}

class AppToastMessenger {
  final OverlayState? _overlay;

  AppToastMessenger._(this._overlay);

  void showSnackBar(SnackBar snackBar) {
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return;

    AppToast.dismiss();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopRightToastOverlay(
        snackBar: snackBar,
        onDismiss: () {
          if (identical(AppToast._activeEntry, entry)) {
            AppToast._activeEntry = null;
          }
          if (entry.mounted) {
            entry.remove();
          }
        },
      ),
    );

    AppToast._activeEntry = entry;
    overlay.insert(entry);
  }

  void hideCurrentSnackBar() => AppToast.dismiss();

  void clearSnackBars() => AppToast.dismiss();
}

class _TopRightToastOverlay extends StatefulWidget {
  final SnackBar snackBar;
  final VoidCallback onDismiss;

  const _TopRightToastOverlay({
    required this.snackBar,
    required this.onDismiss,
  });

  @override
  State<_TopRightToastOverlay> createState() => _TopRightToastOverlayState();
}

class _TopRightToastOverlayState extends State<_TopRightToastOverlay> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final duration = widget.snackBar.duration;
    if (duration > Duration.zero) {
      _timer = Timer(duration, () {
        if (mounted) {
          widget.onDismiss();
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.snackBar.backgroundColor ?? const Color(0xFF1E293B);
    final action = widget.snackBar.action;

    return Positioned(
      top: 16,
      right: 16,
      child: SafeArea(
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, minWidth: 240),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
                child: IconTheme(
                  data: const IconThemeData(color: Colors.white, size: 18),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(child: widget.snackBar.content),
                      if (action != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: action.textColor ?? Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            widget.onDismiss();
                            action.onPressed();
                          },
                          child: Text(
                            action.label,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                              decorationColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: PosLocalization.tr('Close'),
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        icon: const Icon(Icons.close,
                            color: Colors.white, size: 17),
                        onPressed: widget.onDismiss,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
