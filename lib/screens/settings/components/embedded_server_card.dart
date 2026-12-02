import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import 'package:path/path.dart' as p;
import '../../../models/models.dart';
import '../../../services/embedded_database_service.dart';
import '../../../services/localization_service.dart';

/// Embedded Portable MySQL/MariaDB server lifecycle & port configuration card.
class EmbeddedServerCard extends StatefulWidget {
  final BusinessSettings settings;
  final bool autoStartEmbeddedServer;
  final int embeddedServerPort;
  final List<String> lanIps;
  final ValueChanged<bool> onAutoStartChanged;
  final ValueChanged<int> onPortChanged;
  final VoidCallback onUseInForm;

  const EmbeddedServerCard({
    super.key,
    required this.settings,
    required this.autoStartEmbeddedServer,
    required this.embeddedServerPort,
    required this.lanIps,
    required this.onAutoStartChanged,
    required this.onPortChanged,
    required this.onUseInForm,
  });

  @override
  State<EmbeddedServerCard> createState() => _EmbeddedServerCardState();
}

class _EmbeddedServerCardState extends State<EmbeddedServerCard> {
  bool _isTogglingEmbedded = false;
  bool _hasEngine = false;
  late TextEditingController _portCtrl;

  @override
  void initState() {
    super.initState();
    _hasEngine = EmbeddedDatabaseService.findEngineExecutable() != null;
    _portCtrl = TextEditingController(text: '${widget.embeddedServerPort}');
  }

  @override
  void didUpdateWidget(covariant EmbeddedServerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.embeddedServerPort != widget.embeddedServerPort) {
      final newText = '${widget.embeddedServerPort}';
      if (_portCtrl.text.trim() != newText) {
        _portCtrl.text = newText;
      }
    }
  }

  @override
  void dispose() {
    _portCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final hasEngine = _hasEngine;
    final enginePath = EmbeddedDatabaseService.detectedEngine.value;

    return ValueListenableBuilder<bool>(
      valueListenable: EmbeddedDatabaseService.isRunning,
      builder: (context, isRunning, _) {
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isRunning
                ? const Color(0xFF059669)
                    .withValues(alpha: isDark ? 0.15 : 0.06)
                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isRunning
                  ? const Color(0xFF10B981)
                  : (hasEngine
                      ? const Color(0xFF3B82F6).withValues(alpha: 0.5)
                      : borderColor),
              width: isRunning ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isRunning
                          ? const Color(0xFF10B981).withValues(alpha: 0.2)
                          : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isRunning ? Icons.dns_rounded : Icons.storage_rounded,
                      color: isRunning
                          ? const Color(0xFF10B981)
                          : const Color(0xFF3B82F6),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              PosLocalization.tr(
                                  'Embedded Portable Database Server',
                                  settings: widget.settings),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: isRunning
                                    ? const Color(0xFF10B981)
                                    : Colors.grey.shade600,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                isRunning
                                    ? PosLocalization.trParams(
                                        'RUNNING : {port}',
                                        {
                                          'port': '${widget.embeddedServerPort}'
                                        },
                                        settings: widget.settings,
                                      )
                                    : PosLocalization.tr('STOPPED',
                                        settings: widget.settings),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hasEngine
                              ? PosLocalization.trParams(
                                  'Detected Engine: {dir} ({file})',
                                  {
                                    'dir': p.basename(
                                        p.dirname(p.dirname(enginePath ?? ''))),
                                    'file': p.basename(enginePath ?? ''),
                                  },
                                  settings: widget.settings,
                                )
                              : PosLocalization.tr(
                                  'No portable engine found in engine/ folder. (SQLite is active)',
                                  settings: widget.settings),
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_isTogglingEmbedded)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  else if (isRunning)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      icon: const Icon(Icons.stop_circle_rounded, size: 16),
                      label: Text(
                          PosLocalization.tr('Stop Server',
                              settings: widget.settings),
                          style: const TextStyle(fontSize: 11.5)),
                      onPressed: () async {
                        setState(() => _isTogglingEmbedded = true);
                        await EmbeddedDatabaseService.stopServer(
                            port: widget.embeddedServerPort);
                        if (mounted) {
                          setState(() => _isTogglingEmbedded = false);
                        }
                      },
                    )
                  else
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      icon:
                          const Icon(Icons.play_circle_fill_rounded, size: 16),
                      label: Text(
                          PosLocalization.tr('Start Server',
                              settings: widget.settings),
                          style: const TextStyle(fontSize: 11.5)),
                      onPressed: () async {
                        final messenger = AppToast.of(context);
                        setState(() => _isTogglingEmbedded = true);
                        final ok = await EmbeddedDatabaseService.startServer(
                          port: widget.embeddedServerPort,
                          allowLanAccess: widget.settings.isPrimaryServer,
                        );
                        if (mounted) {
                          setState(() => _isTogglingEmbedded = false);
                          if (!ok) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(PosLocalization.trParams(
                                  'Could not start embedded server: {status}',
                                  {
                                    'status':
                                        EmbeddedDatabaseService.statusText.value
                                  },
                                  settings: widget.settings,
                                )),
                                backgroundColor: Colors.red.shade700,
                              ),
                            );
                          }
                        }
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr(
                            'Zero-Configuration Embedded MySQL: Software runs its own portable database automatically without installing Laragon or XAMPP.',
                            settings: widget.settings,
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF334155),
                          ),
                        ),
                        if (widget.lanIps.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            '📡 ${PosLocalization.trParams(
                              'Other LAN Counters Connection: {endpoints}',
                              {
                                'endpoints': widget.lanIps
                                    .map((ip) =>
                                        '$ip:${widget.embeddedServerPort}')
                                    .join('  •  ')
                              },
                              settings: widget.settings,
                            )}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4F46E5),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6)),
                    ),
                    icon: const Icon(Icons.flash_on_rounded, size: 14),
                    label: Text(
                      PosLocalization.tr('Use in Form',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                    onPressed: widget.onUseInForm,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.settings_ethernet_rounded,
                      size: 16, color: Color(0xFF4F46E5)),
                  const SizedBox(width: 8),
                  Text(
                      '${PosLocalization.tr('Port', settings: widget.settings)}: ',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12)),
                  SizedBox(
                    width: 85,
                    height: 32,
                    child: TextFormField(
                      controller: _portCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      onChanged: (val) {
                        final pNum = int.tryParse(val.trim());
                        if (pNum != null && pNum > 0 && pNum <= 65535) {
                          widget.onPortChanged(pNum);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      side: const BorderSide(color: Color(0xFF10B981)),
                      foregroundColor: const Color(0xFF059669),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6)),
                    ),
                    icon: const Icon(Icons.search_rounded, size: 14),
                    label: Text(
                      PosLocalization.tr('Auto-Find Free Port',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () async {
                      final messenger = AppToast.of(context);
                      final freePort =
                          await EmbeddedDatabaseService.findAvailablePort(
                              startPort: 3307);
                      widget.onPortChanged(freePort);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(PosLocalization.trParams(
                            'Free available port detected: {port} (No Laragon/XAMPP conflict!)',
                            {'port': '$freePort'},
                            settings: widget.settings,
                          )),
                          backgroundColor: const Color(0xFF10B981),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      side: const BorderSide(color: Color(0xFF6366F1)),
                      foregroundColor: const Color(0xFF4F46E5),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6)),
                    ),
                    icon: const Icon(Icons.security_rounded, size: 14),
                    label: Text(
                      PosLocalization.tr('Allow Firewall',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () async {
                      final messenger = AppToast.of(context);
                      final ok =
                          await EmbeddedDatabaseService.allowWindowsFirewall(
                              port: widget.embeddedServerPort);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(ok
                              ? PosLocalization.trParams(
                                  'Port {port} successfully opened in Windows Firewall for LAN access!',
                                  {'port': '${widget.embeddedServerPort}'},
                                  settings: widget.settings,
                                )
                              : PosLocalization.trParams(
                                  'Firewall rule command executed for port {port}.',
                                  {'port': '${widget.embeddedServerPort}'},
                                  settings: widget.settings,
                                )),
                          backgroundColor: ok
                              ? const Color(0xFF10B981)
                              : const Color(0xFF4F46E5),
                          duration: const Duration(seconds: 3),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Checkbox(
                    value: widget.autoStartEmbeddedServer,
                    activeColor: const Color(0xFF4F46E5),
                    onChanged: (val) => widget.onAutoStartChanged(val ?? false),
                  ),
                  Expanded(
                    child: Text(
                      PosLocalization.tr(
                        'Auto-start embedded database engine when SmartPOS launches',
                        settings: widget.settings,
                      ),
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
