import 'package:flutter/material.dart';
import '../models/business_settings.dart';
import '../services/auth_service.dart';
import '../services/localization_service.dart';

/// Prompts for the Superadmin password before opening protected financial screens
/// (Accounting & Ledgers, Reports, Cash & Bank Accounts).
class SuperadminLockDialog {
  SuperadminLockDialog._();

  static Future<bool> show(
    BuildContext context, {
    required BusinessSettings settings,
    required String sectionName,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _SuperadminLockDialogWidget(
        settings: settings,
        sectionName: sectionName,
      ),
    );
    return result == true;
  }
}

class _SuperadminLockDialogWidget extends StatefulWidget {
  final BusinessSettings settings;
  final String sectionName;

  const _SuperadminLockDialogWidget({
    required this.settings,
    required this.sectionName,
  });

  @override
  State<_SuperadminLockDialogWidget> createState() =>
      _SuperadminLockDialogWidgetState();
}

class _SuperadminLockDialogWidgetState
    extends State<_SuperadminLockDialogWidget> {
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _checking = false;
  String? _errMsg;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _verifyAndUnlock() async {
    if (_checking) return;
    final raw = _passCtrl.text;
    if (raw.trim().isEmpty) {
      setState(() => _errMsg = PosLocalization.tr(
            'Please enter Superadmin password.',
            settings: widget.settings,
          ));
      return;
    }
    setState(() {
      _checking = true;
      _errMsg = null;
    });
    final res = await AuthService.verifySuperadminPassword(
      raw,
      sectionName: widget.sectionName,
    );
    if (!mounted) return;
    if (res.authorized) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _checking = false;
        _errMsg = res.errorMessage ??
            PosLocalization.tr(
              'Invalid Superadmin password.',
              settings: widget.settings,
            );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    return AlertDialog(
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.lock_person_rounded,
              color: Color(0xFF4F46E5),
              size: 22,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  PosLocalization.tr(
                    'Superadmin Password Required',
                    settings: widget.settings,
                  ),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
                Text(
                  PosLocalization.trParams(
                    'Enter Superadmin password to open {section}',
                    {'section': widget.sectionName},
                    settings: widget.settings,
                  ),
                  style: TextStyle(fontSize: 11.5, color: textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 390,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                PosLocalization.tr(
                  'Superadmin Password *',
                  settings: widget.settings,
                ),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _passCtrl,
                obscureText: _obscure,
                autofocus: true,
                style: TextStyle(fontSize: 14, color: textPrimary),
                onChanged: (_) {
                  if (_errMsg != null) setState(() => _errMsg = null);
                },
                onSubmitted: (_) => _verifyAndUnlock(),
                decoration: InputDecoration(
                  hintText: PosLocalization.tr(
                    'Enter Superadmin password...',
                    settings: widget.settings,
                  ),
                  errorText: _errMsg,
                  isDense: true,
                  filled: true,
                  fillColor: inputBg,
                  prefixIcon:
                      Icon(Icons.key_rounded, size: 18, color: textSecondary),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: textSecondary,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: borderCol),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _checking ? null : () => Navigator.pop(context, false),
          child: Text(
            PosLocalization.tr('Cancel', settings: widget.settings),
            style: TextStyle(color: textSecondary),
          ),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF4F46E5),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          ),
          onPressed: _checking ? null : _verifyAndUnlock,
          icon: _checking
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.lock_open_rounded, size: 17),
          label: Text(
            PosLocalization.tr(
              _checking ? 'Verifying...' : 'Unlock',
              settings: widget.settings,
            ),
          ),
        ),
      ],
    );
  }
}
