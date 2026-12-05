import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../services/qulop_service.dart';
import '../../../widgets/about_developer_dialog.dart';

/// Modular Tab 4: Hardware-bound License & MAC Key Management view.
class LicenseManagementTab extends StatefulWidget {
  final BusinessSettings settings;
  final BusinessSettings Function() buildSettingsSnapshot;
  final Function(BusinessSettings) onSettingsUpdated;

  const LicenseManagementTab({
    super.key,
    required this.settings,
    required this.buildSettingsSnapshot,
    required this.onSettingsUpdated,
  });

  @override
  State<LicenseManagementTab> createState() => _LicenseManagementTabState();
}

class _LicenseManagementTabState extends State<LicenseManagementTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late TextEditingController _purchaseKeyCtrl;
  String _hostHwId = 'Detecting...';
  String _hostMac = 'Detecting...';
  LicenseStatus? _currentLicenseStatus;

  @override
  void initState() {
    super.initState();
    _purchaseKeyCtrl = TextEditingController(text: widget.settings.purchaseKey);
    _initLicenseInfo();
  }

  @override
  void didUpdateWidget(covariant LicenseManagementTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      _purchaseKeyCtrl.text = widget.settings.purchaseKey;
      _initLicenseInfo();
    }
  }

  @override
  void dispose() {
    _purchaseKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLicenseInfo() async {
    final hwId = await QulopService.getHardwareId();
    final mac = await QulopService.getDeviceMacAddress();
    final status = await QulopService.checkCurrentQulop(widget.settings);
    if (mounted) {
      setState(() {
        _hostHwId = hwId;
        _hostMac = mac;
        _currentLicenseStatus = status;
      });
    }
  }

  Future<void> _activatePurchaseKey() async {
    final key = QulopService.sanitizeKeyInput(_purchaseKeyCtrl.text);
    _purchaseKeyCtrl.text = key;
    if (key.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please enter a purchase key to activate'),
            backgroundColor: Colors.orange),
      );
      return;
    }

    final verification = await QulopService.verifyQulopKey(key);
    if (!verification.isValid) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.red),
                SizedBox(width: 8),
                Text('License Activation Failed',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: Text(verification.message),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close')),
            ],
          ),
        );
      }
      return;
    }

    final previousStatus = QulopService.qulopNotifier.value;
    QulopService.qulopNotifier.value = verification;
    QulopService.syncLicenseFeatureGate();

    final updated = QulopService.applyLicenseToSettings(
      widget.buildSettingsSnapshot().copyWith(
            purchaseKey: key,
            hardwareId: _hostHwId.startsWith('HWID-')
                ? _hostHwId
                : widget.settings.hardwareId,
            isConfigured: true,
          ),
      verification,
      previousStatus: previousStatus,
      unlockNewlyLicensedFeatures:
          previousStatus == null || !previousStatus.isValid,
    );

    try {
      final db = await DatabaseService.initialize();
      await db.updateBusinessSettings(updated);
      PosLocalization.setActiveSettings(updated);
      widget.onSettingsUpdated(updated);

      if (mounted) {
        setState(() => _currentLicenseStatus = verification);
        AppToast.of(context).showSnackBar(
          SnackBar(
            content:
                Text('License Activated Successfully! ${verification.message}'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save activated license: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x04000000),
                    blurRadius: 8,
                    offset: Offset(0, 2))
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF312E81)
                                    .withValues(alpha: 0.45)
                                : const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.fingerprint_rounded,
                              color: isDark
                                  ? const Color(0xFFA5B4FC)
                                  : const Color(0xFF4F46E5),
                              size: 24),
                        ),
                        const SizedBox(width: 14),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  PosLocalization.tr(
                                      'Hardware Machine Fingerprint (HWID & MAC)',
                                      settings: widget.settings),
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A))),
                              const SizedBox(height: 2),
                              SelectableText(
                                  'Hardware ID: $_hostHwId  |  Physical MAC: $_hostMac',
                                  style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                      fontSize: 13)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF4F46E5),
                            side: const BorderSide(color: Color(0xFFC7D2FE)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: Text(PosLocalization.tr('Copy HWID',
                              settings: widget.settings)),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _hostHwId));
                            AppToast.of(context).showSnackBar(
                              const SnackBar(
                                  content:
                                      Text('Hardware ID copied to clipboard!'),
                                  duration: Duration(seconds: 2)),
                            );
                          },
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF4F46E5),
                            side: const BorderSide(color: Color(0xFFC7D2FE)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: Text(PosLocalization.tr('Copy MAC',
                              settings: widget.settings)),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _hostMac));
                            AppToast.of(context).showSnackBar(
                              const SnackBar(
                                  content:
                                      Text('MAC Address copied to clipboard!'),
                                  duration: Duration(seconds: 2)),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: _currentLicenseStatus?.isValid == true
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _currentLicenseStatus?.isValid == true
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFFECACA),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _currentLicenseStatus?.isValid == true
                                ? Icons.verified_rounded
                                : Icons.lock_outline_rounded,
                            color: _currentLicenseStatus?.isValid == true
                                ? const Color(0xFF059669)
                                : const Color(0xFFDC2626),
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _currentLicenseStatus != null
                                ? _currentLicenseStatus!.message
                                : 'Checking License...',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: _currentLicenseStatus?.isValid == true
                                  ? const Color(0xFF047857)
                                  : const Color(0xFFB91C1C),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    if (_currentLicenseStatus?.expiryDate != null)
                      Text(
                        'Expires: ${_currentLicenseStatus!.expiryDate!.toLocal().toString().split(' ')[0]}',
                        style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 13,
                            fontWeight: FontWeight.w500),
                      ),
                    if (_currentLicenseStatus != null) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _currentLicenseStatus!.allowsHybridSync
                              ? const Color(0xFFEEF2FF)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _currentLicenseStatus!.allowsHybridSync
                                ? const Color(0xFFC7D2FE)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        child: Text(
                          '${_currentLicenseStatus!.packageTierLabel} • ${_currentLicenseStatus!.accessModeLabel}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _currentLicenseStatus!.allowsHybridSync
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _purchaseKeyCtrl,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr(
                              'Enter Software License Key',
                              settings: widget.settings),
                          hintText: 'QULOP-YRL-XXXX-XXXX...',
                          prefixIcon: const Icon(Icons.key_rounded, size: 20),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 22, vertical: 15),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.check_circle_outline_rounded,
                          size: 18),
                      label: Text(
                          PosLocalization.tr('Activate License',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _activatePurchaseKey,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.support_agent_rounded,
                          color: Color(0xFF2563EB), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              PosLocalization.tr(
                                  'How to Renew or Purchase a Software License Key',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 16)),
                          const SizedBox(height: 2),
                          Text(
                              PosLocalization.tr(
                                  'Contact software vendor to purchase or extend your software subscription',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  color: Color(0xFF64748B), fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  '1. ${PosLocalization.tr('Click "Copy MAC" above to copy your machine\'s unique Hardware ID.', settings: widget.settings)}\n'
                  '2. ${PosLocalization.tr('Send your Hardware ID to your software provider via WhatsApp or phone.', settings: widget.settings)}\n'
                  '3. ${PosLocalization.tr('The vendor will issue an encrypted license key (Quarterly, Yearly, or Lifetime).', settings: widget.settings)}\n'
                  '4. ${PosLocalization.tr('Paste the key above and click "Activate License" to immediately unlock full features.', settings: widget.settings)}',
                  style: const TextStyle(
                      color: Color(0xFF475569), fontSize: 13, height: 1.6),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.verified_user_rounded,
                              color: Color(0xFF059669), size: 20),
                          const SizedBox(width: 8),
                          Text(
                            PosLocalization.tr(
                                'Software Provider & Developer Support',
                                settings: widget.settings),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const Spacer(),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6)),
                            ),
                            icon: const Icon(Icons.info_outline, size: 15),
                            label: Text(
                              PosLocalization.tr('About Developer & Support',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            onPressed: () => AboutDeveloperDialog.show(context,
                                settings: widget.settings),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Webpixels Software Solutions (Engr. Muhammad Rafiq)\n'
                        'Website: https://webpixels.net  •  Phone / WhatsApp: +92 313 8437438  •  WhatsApp Only: +92 320 1166949  •  Email: webdeventh@gmail.com',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF475569),
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
