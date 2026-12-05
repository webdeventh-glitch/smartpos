import 'dart:io';
import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import '../../../models/models.dart';
import '../../../services/app_logger.dart';
import '../../../services/backup_update_service.dart';
import '../../../services/database_encryption_service.dart';
import '../../../services/database_service.dart';
import '../../../services/local_api_service.dart';
import '../../../services/localization_service.dart';
import '../../../services/mysql_service.dart';
import '../../../services/qulop_service.dart';
import '../../../services/regional_data_service.dart';
import '../../../widgets/smart_menu_dropdown.dart';
import '../../../widgets/system_logs_dialog.dart';
import 'settings_ui_cards.dart';

/// Modular Tab 6: AES-256 Encryption, Local REST API Monitor, Online/Offline
/// Software Updates, and Backup & Restore Center.
class SoftwareUpdateBackupTab extends StatefulWidget {
  final BusinessSettings settings;
  final Function(BusinessSettings) onSettingsUpdated;

  const SoftwareUpdateBackupTab({
    super.key,
    required this.settings,
    required this.onSettingsUpdated,
  });

  @override
  State<SoftwareUpdateBackupTab> createState() =>
      _SoftwareUpdateBackupTabState();
}

class _SoftwareUpdateBackupTabState extends State<SoftwareUpdateBackupTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final TextEditingController _encPassphraseCtrl = TextEditingController();
  final TextEditingController _offlinePkgCtrl = TextEditingController();
  final TextEditingController _updateFeedUrlCtrl = TextEditingController();
  late TextEditingController _backupIntervalHoursCtrl;
  late TextEditingController _backupRetentionCtrl;

  bool _isUpdatingEncryptionKey = false;
  bool _isCheckingUpdate = false;
  Map<String, dynamic>? _updateInfo;
  bool _isApplyingUpdate = false;
  String _updateStatusMessage = '';
  bool _isCreatingBackup = false;
  List<FileSystemEntity> _backupFiles = [];
  bool _isLoadingBackups = false;
  bool _isStartingApi = false;
  bool _autoBackupEnabled = false;
  String _backupFrequency = 'daily';
  bool _isSavingBackupSchedule = false;
  String _customBackupDir = '';
  String _resolvedBackupDirPath = '';

  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    _autoBackupEnabled = s.autoBackupEnabled;
    _backupFrequency =
        s.backupFrequency.isNotEmpty ? s.backupFrequency : 'daily';
    _customBackupDir = s.customBackupDir.trim();
    _backupIntervalHoursCtrl = TextEditingController(
      text: '${s.backupIntervalHours > 0 ? s.backupIntervalHours : 24}',
    );
    _backupRetentionCtrl = TextEditingController(
      text: '${s.backupRetentionCount > 0 ? s.backupRetentionCount : 10}',
    );
    _loadBackups();
    _loadUpdateFeedUrl();
  }

  Future<void> _loadUpdateFeedUrl() async {
    final feedUrl = await BackupUpdateService.instance.loadUpdateFeedUrl();
    if (mounted && _updateFeedUrlCtrl.text.isEmpty && feedUrl.isNotEmpty) {
      setState(() => _updateFeedUrlCtrl.text = feedUrl);
    }
  }

  @override
  void dispose() {
    _encPassphraseCtrl.dispose();
    _offlinePkgCtrl.dispose();
    _updateFeedUrlCtrl.dispose();
    _backupIntervalHoursCtrl.dispose();
    _backupRetentionCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBackups() async {
    setState(() => _isLoadingBackups = true);
    try {
      final dir = await BackupUpdateService.instance.getBackupDirectory(
        customDirOverride: _customBackupDir,
      );
      final list = await BackupUpdateService.instance.listBackups(
        customDirOverride: _customBackupDir,
      );
      if (mounted) {
        setState(() {
          _resolvedBackupDirPath = dir.path;
          _backupFiles = list;
          _isLoadingBackups = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('SettingsScreen', 'Failed loading backup files', e, st);
      if (mounted) setState(() => _isLoadingBackups = false);
    }
  }

  Future<void> _updateCustomBackupFolder(String newPath) async {
    final messenger = AppToast.of(context);
    try {
      final db = await DatabaseService.initialize();
      final latest = await db.getBusinessSettings();
      final updated = latest.copyWith(customBackupDir: newPath.trim());
      await db.updateBusinessSettings(updated);
      widget.onSettingsUpdated(updated);
      if (mounted) {
        setState(() => _customBackupDir = updated.customBackupDir);
        await _loadBackups();
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            content: Text(
              newPath.trim().isEmpty
                  ? 'Backup folder reset to default location.'
                  : 'Backup folder updated: ${newPath.trim()}',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed updating backup folder: $e'),
          ),
        );
      }
    }
  }

  Future<void> _chooseDefaultBackupFolder() async {
    final picked = await NativeFileHelper.pickDirectory(
      title: 'Select Backup Storage Folder (e.g. D:\\Backups or USB Drive)',
      initialDirectory: _resolvedBackupDirPath,
    );
    if (picked == null || !mounted) return;
    await _updateCustomBackupFolder(picked);
  }

  Future<void> _browseAndRestoreExternalBackup() async {
    final picked = await NativeFileHelper.pickCustomFile(
      title: 'Select Smart POS Backup (.zip / .db.enc / .db)',
      filter:
          'Smart POS Backups (*.zip;*.db.enc;*.db)|*.zip;*.db.enc;*.db|All Files (*.*)|*.*',
    );
    if (picked == null || !mounted) return;
    await _confirmAndRestoreBackup(File(picked));
  }

  Future<void> _createInstantBackup() async {
    final passCtrl = TextEditingController();
    final isMySqlMode = widget.settings.isMySql;
    final hasMysqldump = isMySqlMode &&
        BackupUpdateService.instance.hasMySqlCliTool('mysqldump');
    bool backupMySqlSql = isMySqlMode;
    bool includeImages = true;
    String oneOffDirPath = _resolvedBackupDirPath;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(isMySqlMode
              ? 'Create Database Backup (MySQL / Local)'
              : 'Create Encrypted Backup'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMySqlMode) ...[
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: backupMySqlSql,
                    activeThumbColor: const Color(0xFF00758F),
                    onChanged: (v) => setDlgState(() => backupMySqlSql = v),
                    title: const Text(
                      'Export MySQL Database SQL Dump (.sql)',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: Text(
                      hasMysqldump
                          ? 'Runs mysqldump on "${widget.settings.dbName}" (${widget.settings.dbHost}:${widget.settings.dbPort > 0 ? widget.settings.dbPort : 3307}).'
                          : 'mysqldump.exe not found in bundled engine or PATH. Turn OFF to save encrypted local SQLite cache instead.',
                      style: TextStyle(
                        fontSize: 11,
                        color: hasMysqldump ? null : const Color(0xFFD97706),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (!backupMySqlSql)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: includeImages,
                    activeThumbColor: const Color(0xFF10B981),
                    onChanged: (v) => setDlgState(() => includeImages = v),
                    title: const Text(
                      'Include Product Images & Store Logo (.zip)',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Bundles encrypted SQLite database + all product photos for complete disaster recovery.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: Colors.grey.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.folder_rounded,
                          size: 18, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Save Location:',
                              style: TextStyle(
                                  fontSize: 10.5, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              oneOffDirPath.isNotEmpty
                                  ? oneOffDirPath
                                  : 'Default Backup Folder',
                              style: const TextStyle(fontSize: 11),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          final picked = await NativeFileHelper.pickDirectory(
                            title: 'Choose Destination Folder for This Backup',
                            initialDirectory: oneOffDirPath,
                          );
                          if (picked != null) {
                            setDlgState(() => oneOffDirPath = picked);
                          }
                        },
                        child: const Text('Browse...',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
                if (!backupMySqlSql) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Optional: Enter a portable passphrase if you want to restore this backup on another PC. Leave blank to use this PC\'s local vault key.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Portable Backup Passphrase (Optional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: backupMySqlSql
                    ? const Color(0xFF00758F)
                    : const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
              onPressed: (backupMySqlSql && !hasMysqldump)
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: Text(backupMySqlSql
                  ? 'Create MySQL Dump (.sql)'
                  : (includeImages
                      ? 'Create Full Backup (.zip)'
                      : 'Create DB Backup')),
            ),
          ],
        ),
      ),
    );
    final enteredPass = passCtrl.text.trim();
    passCtrl.dispose();
    if (proceed != true || !mounted) return;

    setState(() => _isCreatingBackup = true);
    try {
      final targetDir = oneOffDirPath.trim().isNotEmpty
          ? Directory(oneOffDirPath.trim())
          : null;
      final File file;
      if (backupMySqlSql) {
        final db = await DatabaseService.initialize();
        final latestSettings = await db.getBusinessSettings();
        file = await BackupUpdateService.instance.createMySqlSqlBackup(
          latestSettings,
          targetDir: targetDir,
        );
      } else {
        file = includeImages
            ? await BackupUpdateService.instance.createFullBackupWithImages(
                targetDir: targetDir,
                passphrase: enteredPass.isNotEmpty ? enteredPass : null,
              )
            : await BackupUpdateService.instance.createBackup(
                targetDir: targetDir,
                passphrase: enteredPass.isNotEmpty ? enteredPass : null,
              );
      }
      await _loadBackups();
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF10B981),
            content: Text(
              backupMySqlSql
                  ? 'MySQL SQL dump saved:\n${file.path}'
                  : (includeImages
                      ? 'Full backup (DB + Images) saved:\n${file.path}'
                      : 'Database backup saved:\n${file.path}'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              backgroundColor: Colors.red,
              content: Text('Backup creation failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isCreatingBackup = false);
    }
  }

  Future<void> _confirmAndRestoreBackup(FileSystemEntity entity) async {
    final fileName = entity.path.split(Platform.pathSeparator).last;
    final lowerName = fileName.toLowerCase();
    final isZipBundle = lowerName.endsWith('.zip');
    final isSqlDump = lowerName.endsWith('.sql');
    final needsPassphrase = isSqlDump
        ? false
        : await BackupUpdateService.instance
            .isBackupPassphraseRequired(File(entity.path));
    final passCtrl = TextEditingController();
    String? enteredPassphrase;
    if (!mounted) {
      passCtrl.dispose();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: Colors.orange, size: 28),
            const SizedBox(width: 10),
            Text(isSqlDump
                ? 'Confirm MySQL SQL Restore'
                : 'Confirm Backup Restore'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isSqlDump
                  ? 'Are you sure you want to restore MySQL SQL dump "$fileName"?\n\n'
                      'WARNING: This will execute the SQL statements against your configured MySQL database ("${widget.settings.dbName}") and overwrite existing tables.'
                  : (isZipBundle
                      ? 'Are you sure you want to restore full bundle "$fileName"?\n\n'
                          'This will restore SQLite data, product images, and store logo, then sign out the active session.'
                      : 'Are you sure you want to restore from "$fileName"?\n\n'
                          'WARNING: This will overwrite current SQLite data with this backup copy '
                          'and sign out the active session.'),
            ),
            if (isSqlDump && !widget.settings.isMySql) ...[
              const SizedBox(height: 10),
              const Text(
                'Note: Your active database engine is SQLite. Switch to MySQL / MariaDB in Database Engine settings before restoring a .sql dump.',
                style: TextStyle(fontSize: 11.5, color: Color(0xFFD97706)),
              ),
            ],
            if (needsPassphrase) ...[
              const SizedBox(height: 14),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Backup Passphrase',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
              enteredPassphrase = passCtrl.text;
              Navigator.pop(ctx, true);
            },
            child: const Text('Yes, Overwrite & Restore'),
          ),
        ],
      ),
    );
    passCtrl.dispose();

    if (confirmed == true) {
      if (!mounted) return;
      try {
        final messenger = ScaffoldMessenger.maybeOf(context);
        final bool success;
        if (isSqlDump) {
          final db = await DatabaseService.initialize();
          final latestSettings = await db.getBusinessSettings();
          if (!latestSettings.isMySql) {
            throw StateError(
              'Active database engine is SQLite. Switch to MySQL / MariaDB in Settings -> Database Engine before restoring a .sql file.',
            );
          }
          success = await BackupUpdateService.instance.restoreMySqlSqlBackup(
            latestSettings,
            entity.path,
          );
          if (success) {
            await MySqlService.pullDataFromMySql(
              settings: latestSettings,
              localDb: db,
            );
          }
        } else {
          success = await BackupUpdateService.instance.restoreFromBackup(
            entity.path,
            passphrase: enteredPassphrase,
            onSettingsReloaded: widget.onSettingsUpdated,
          );
        }
        messenger?.showSnackBar(
          SnackBar(
            backgroundColor: success ? const Color(0xFF10B981) : Colors.red,
            content: Text(success
                ? (isSqlDump
                    ? 'MySQL database restored and pulled cleanly!'
                    : 'Database restored successfully! Please sign in again.')
                : (isSqlDump
                    ? 'MySQL restore failed. Verify mysql.exe and MySQL server connectivity.'
                    : 'Failed to restore database (invalid passphrase or corrupted backup).')),
          ),
        );
        if (success && mounted && !isSqlDump) {
          Navigator.of(context, rootNavigator: true)
              .popUntil((route) => route.isFirst);
        }
      } catch (e) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
                backgroundColor: Colors.red,
                content: Text('Restore error: $e')),
          );
        }
      }
    }
  }

  Future<void> _checkOnlineUpdates() async {
    setState(() {
      _isCheckingUpdate = true;
      _updateStatusMessage = '';
    });
    try {
      final enteredUrl = _updateFeedUrlCtrl.text.trim();
      if (enteredUrl.isNotEmpty) {
        await BackupUpdateService.instance.saveUpdateFeedUrl(enteredUrl);
      }
      final info = await BackupUpdateService.instance.checkOnlineUpdate(
        settings: widget.settings,
        feedUrlOverride: enteredUrl.isNotEmpty ? enteredUrl : null,
      );
      BackupUpdateService.availableUpdateNotifier.value =
          (info['has_update'] == true && info['update_allowed'] == true)
              ? info
              : null;
      if (mounted) {
        setState(() {
          _updateInfo = info;
          if (info['blocked_reason'] != null) {
            _updateStatusMessage = info['blocked_reason'].toString();
          } else if (info['error'] != null) {
            _updateStatusMessage = info['error'].toString();
          } else if (info['message'] != null) {
            _updateStatusMessage = info['message'].toString();
          } else if (info['has_update'] == false) {
            _updateStatusMessage =
                'You are already on the latest version (v${BackupUpdateService.currentAppVersion}+${BackupUpdateService.currentBuildNumber}).';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              backgroundColor: Colors.red,
              content: Text('Update check failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isCheckingUpdate = false);
    }
  }

  Future<void> _applyOnlineUpdate() async {
    if (_updateInfo == null || _updateInfo!['has_update'] != true) return;
    setState(() => _isApplyingUpdate = true);
    try {
      final prep =
          await BackupUpdateService.instance.downloadAndPrepareSafeUpdate(
        updateInfo: _updateInfo!,
        settings: widget.settings,
      );
      if (prep['success'] != true) {
        if (mounted) {
          setState(() {
            _updateStatusMessage =
                prep['error']?.toString() ?? 'Failed preparing update.';
          });
          AppToast.of(context).showSnackBar(
            SnackBar(
                backgroundColor: Colors.red,
                content: Text(prep['error']?.toString() ?? 'Update failed')),
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _updateStatusMessage =
              'Verified SHA-256 & saved encrypted DB backup (${prep['backup_path']}). Launching silent upgrade...';
        });
      }
      await BackupUpdateService.instance.launchPreparedInstallerSafely(
        prep['installer_path'] as String,
      );
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              backgroundColor: Colors.red,
              content: Text('Update application error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isApplyingUpdate = false);
    }
  }

  Future<void> _applyOfflineUpdate() async {
    final pathVal = _offlinePkgCtrl.text.trim();
    if (pathVal.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
            backgroundColor: Colors.orange,
            content: Text('Please enter installer or package file path.')),
      );
      return;
    }

    setState(() => _isApplyingUpdate = true);
    try {
      final lower = pathVal.toLowerCase();
      final res = await BackupUpdateService.instance.applyOfflineUpdatePackage(
        pathVal,
        launchExe: lower.endsWith('.exe'),
        launchUpdater: Platform.isWindows &&
            (lower.endsWith('.zip') || lower.endsWith('.spup')),
      );
      if (mounted) {
        if (res['success'] == true) {
          setState(() {
            _updateStatusMessage = '${res['message']}';
          });
          AppToast.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF10B981),
              content: Text('Pre-update backup created & update verified!'),
            ),
          );
        } else {
          AppToast.of(context).showSnackBar(
            SnackBar(
                backgroundColor: Colors.red,
                content: Text('Error: ${res['error']}')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              backgroundColor: Colors.red,
              content: Text('Offline update error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isApplyingUpdate = false);
    }
  }

  Future<void> _toggleLocalApi() async {
    setState(() => _isStartingApi = true);
    try {
      if (LocalApiService.instance.isRunning) {
        await LocalApiService.instance.stopServer();
        if (mounted) {
          AppToast.of(context).showSnackBar(
            const SnackBar(
                content: Text('Embedded Local REST API server stopped.')),
          );
        }
      } else {
        final ok = await LocalApiService.instance
            .startServer(port: widget.settings.serverPort);
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              backgroundColor: ok ? const Color(0xFF10B981) : Colors.red,
              content: Text(
                ok
                    ? 'Local REST API running on port ${LocalApiService.instance.port}'
                    : 'Failed to bind Local REST API on port ${widget.settings.serverPort}',
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isStartingApi = false);
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _formatFileDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final serverRunning = LocalApiService.instance.isRunning;
    final serverPort = LocalApiService.instance.port;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section 0: Database Encryption & Windows Credential Store Security
          Container(
            padding: const EdgeInsets.all(20),
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.enhanced_encryption_rounded,
                        color: Color(0xFF10B981),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr(
                                'AES-256-GCM Encryption & Windows Credential Store',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Master key is stored inside Windows Credential Manager (never in plain text files). Backups and stored API/DB secrets are encrypted with AES-256-GCM.',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _encPassphraseCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr(
                              'Optional Custom Encryption Passphrase (min 8 chars)',
                              settings: widget.settings),
                          isDense: true,
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.key_rounded, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      onPressed: _isUpdatingEncryptionKey
                          ? null
                          : () async {
                              final messenger = AppToast.of(context);
                              final phrase = _encPassphraseCtrl.text.trim();
                              if (phrase.length < 8) {
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        'Passphrase must be at least 8 characters.'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }
                              setState(() => _isUpdatingEncryptionKey = true);
                              try {
                                final db = await DatabaseService.initialize();
                                await DatabaseEncryptionService
                                    .rotateEncryptionPassphrase(
                                  db,
                                  phrase,
                                );
                                _encPassphraseCtrl.clear();
                                if (mounted) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                          'Encryption key rotated across all stored secrets and vault re-sealed in Windows Credential Store.'),
                                      backgroundColor: Color(0xFF10B981),
                                    ),
                                  );
                                }
                              } catch (e, st) {
                                if (context.mounted) {
                                  await AppErrorHandler.showErrorDialog(
                                    context,
                                    title: 'Encryption Key Update Failed',
                                    message:
                                        'Could not update encryption key in Windows Credential Store.',
                                    error: e,
                                    stackTrace: st,
                                    tag: 'SettingsScreen',
                                  );
                                }
                              } finally {
                                if (mounted) {
                                  setState(
                                      () => _isUpdatingEncryptionKey = false);
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                      ),
                      icon: const Icon(Icons.vpn_lock_rounded, size: 16),
                      label: Text(_isUpdatingEncryptionKey
                          ? PosLocalization.tr('Updating...',
                              settings: widget.settings)
                          : PosLocalization.tr('Set Encryption Key',
                              settings: widget.settings)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Section 1: Embedded Local REST API Server Monitor (Only when LAN Multi-Counter is enabled)
          if (widget.settings
              .isModuleEnabled(BusinessSettings.moduleLanMultiPc)) ...[
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (serverRunning
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF64748B))
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.wifi_tethering_rounded,
                          color: serverRunning
                              ? const Color(0xFF10B981)
                              : const Color(0xFF64748B),
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  PosLocalization.tr(
                                      'Smart POS Embedded Local REST API Server',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: (serverRunning
                                            ? const Color(0xFF10B981)
                                            : Colors.grey)
                                        .withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: serverRunning
                                          ? const Color(0xFF10B981)
                                          : Colors.grey,
                                    ),
                                  ),
                                  child: Text(
                                    serverRunning
                                        ? PosLocalization.tr('● LIVE ACTIVE',
                                            settings: widget.settings)
                                        : PosLocalization.tr('○ STOPPED',
                                            settings: widget.settings),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: serverRunning
                                          ? const Color(0xFF10B981)
                                          : Colors.grey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              serverRunning
                                  ? PosLocalization.trParams(
                                      'Companion Flutter Mobile Apps (Waiter KOT, Field Sales, Live Owner Dashboard) can connect to http://127.0.0.1:{port}',
                                      {'port': '$serverPort'},
                                      settings: widget.settings)
                                  : PosLocalization.tr(
                                      'Local REST Server is inactive. Start the server to accept connections from mobile terminals and LAN clients.',
                                      settings: widget.settings),
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: serverRunning
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: _isStartingApi
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : Icon(
                                serverRunning
                                    ? Icons.stop_circle_rounded
                                    : Icons.play_circle_fill_rounded,
                                size: 20),
                        label: Text(_isStartingApi
                            ? PosLocalization.tr('Switching...',
                                settings: widget.settings)
                            : (serverRunning
                                ? PosLocalization.tr('Stop Server',
                                    settings: widget.settings)
                                : PosLocalization.tr('Start Server',
                                    settings: widget.settings))),
                        onPressed: _isStartingApi ? null : _toggleLocalApi,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  Text(
                    PosLocalization.tr(
                        'Active REST Endpoints (Local Wi-Fi Network):',
                        settings: widget.settings),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SettingsApiChip(
                          title: 'GET /health',
                          subtitle: PosLocalization.tr(
                              'System health & DB connectivity',
                              settings: widget.settings),
                          color: const Color(0xFF3B82F6)),
                      SettingsApiChip(
                          title: 'GET /products',
                          subtitle: PosLocalization.tr(
                              'Real-time inventory & stock query',
                              settings: widget.settings),
                          color: const Color(0xFF10B981)),
                      SettingsApiChip(
                          title: 'GET /contacts',
                          subtitle: PosLocalization.tr(
                              'Customer balances & credit ledgers',
                              settings: widget.settings),
                          color: const Color(0xFF8B5CF6)),
                      SettingsApiChip(
                          title: 'GET /reports/summary',
                          subtitle: PosLocalization.tr(
                              'Owner shift & sales overview',
                              settings: widget.settings),
                          color: const Color(0xFFF59E0B)),
                      SettingsApiChip(
                          title: 'POST /orders',
                          subtitle: PosLocalization.tr(
                              'Push orders from Waiter KOT/Mobile POS',
                              settings: widget.settings),
                          color: const Color(0xFFEC4899)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          // Section 2: Online and Offline Updates Grid
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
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
                              color: const Color(0xFF3B82F6)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.cloud_download_rounded,
                                color: Color(0xFF3B82F6), size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    PosLocalization.tr('Online Software Update',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold)),
                                Text(
                                    PosLocalization.tr(
                                        'Check cloud repository for patches & releases',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.grey)),
                              ],
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0038B8),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: _isCheckingUpdate
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.refresh_rounded, size: 16),
                            label: Text(_isCheckingUpdate
                                ? PosLocalization.tr('Checking...',
                                    settings: widget.settings)
                                : PosLocalization.tr('Check Now',
                                    settings: widget.settings)),
                            onPressed:
                                _isCheckingUpdate ? null : _checkOnlineUpdates,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                PosLocalization.tr('Installed Version:',
                                    settings: widget.settings),
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0038B8)
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'v${BackupUpdateService.currentAppVersion}+${BackupUpdateService.currentBuildNumber} ${QulopService.qulopNotifier.value?.packageTierLabel ?? 'Standard'}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                      color: Color(0xFF0038B8)),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _updateFeedUrlCtrl,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: PosLocalization.tr(
                              'Vendor Update Feed URL (version.json)',
                              settings: widget.settings),
                          hintText: BackupUpdateService.defaultUpdateFeedUrl,
                          prefixIcon: const Icon(Icons.link_rounded, size: 18),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                      if (_updateInfo != null &&
                          _updateInfo!['has_update'] == true &&
                          _updateInfo!['update_allowed'] == true) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.new_releases_rounded,
                                      color: Color(0xFF10B981), size: 20),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Update Available: v${_updateInfo!['latest_version']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Color(0xFF10B981)),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${_updateInfo!['download_size_mb']} MB',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.grey),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _updateInfo!['release_notes'] ?? '',
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.4,
                                  color: isDark
                                      ? const Color(0xFFCBD5E1)
                                      : const Color(0xFF334155),
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF10B981),
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8)),
                                  ),
                                  icon: _isApplyingUpdate
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white))
                                      : const Icon(Icons.download_rounded,
                                          size: 18),
                                  label: Text(_isApplyingUpdate
                                      ? 'Downloading & Applying Patch...'
                                      : 'Download & Apply v${_updateInfo!['latest_version']} Patch'),
                                  onPressed: _isApplyingUpdate
                                      ? null
                                      : _applyOnlineUpdate,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      const Divider(height: 1),
                      const SizedBox(height: 14),
                      Text(
                        PosLocalization.tr(
                            'Zero-Installer / Offline Update (.zip / .spup / .exe)',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        PosLocalization.tr(
                            'Pick a SmartPOS_Update_v*.zip package — database, images & app files are backed up first, then updated in-place and restarted without running setup.',
                            settings: widget.settings),
                        style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _offlinePkgCtrl,
                              style: const TextStyle(fontSize: 12),
                              decoration: InputDecoration(
                                isDense: true,
                                labelText: PosLocalization.tr(
                                    'Update Package (.zip / .spup / .exe) Path',
                                    settings: widget.settings),
                                prefixIcon: const Icon(Icons.folder_zip_rounded,
                                    size: 18),
                                suffixIcon: IconButton(
                                  tooltip: PosLocalization.tr(
                                      'Browse Update Package',
                                      settings: widget.settings),
                                  icon: const Icon(Icons.folder_open_rounded,
                                      size: 18),
                                  onPressed: () async {
                                    final picked =
                                        await NativeFileHelper.pickCustomFile(
                                      title:
                                          'Select Offline Update Package (.zip / .spup / .exe)',
                                      filter:
                                          'SmartPOS Update Package (*.zip;*.spup)|*.zip;*.spup|Windows Installer (*.exe)|*.exe|Update Packages (*.pkg)|*.pkg|All Files (*.*)|*.*',
                                    );
                                    if (picked != null && mounted) {
                                      setState(
                                          () => _offlinePkgCtrl.text = picked);
                                    }
                                  },
                                ),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF6366F1),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                            ),
                            icon: const Icon(Icons.install_desktop_rounded,
                                size: 16),
                            label: Text(
                                PosLocalization.tr('Apply Package',
                                    settings: widget.settings),
                                style: const TextStyle(fontSize: 12)),
                            onPressed:
                                _isApplyingUpdate ? null : _applyOfflineUpdate,
                          ),
                        ],
                      ),
                      if (_updateStatusMessage.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF10B981)),
                          ),
                          child: Text(
                            _updateStatusMessage,
                            style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF10B981),
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 24),

              // Right Column: Database Backup & Restore Center
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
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
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.shield_rounded,
                                color: Color(0xFF10B981), size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    PosLocalization.tr(
                                        '1-Click SQLite Backup & Restore',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold)),
                                Text(
                                    PosLocalization.tr(
                                        'Instant safe snapshot with rollback capability',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.grey)),
                              ],
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: _isCreatingBackup
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.save_rounded, size: 16),
                            label: Text(_isCreatingBackup
                                ? PosLocalization.tr('Saving...',
                                    settings: widget.settings)
                                : PosLocalization.tr('Backup Now',
                                    settings: widget.settings)),
                            onPressed:
                                _isCreatingBackup ? null : _createInstantBackup,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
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
                                const Icon(Icons.folder_special_rounded,
                                    size: 18, color: Color(0xFF10B981)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    PosLocalization.tr(
                                        'Backup Storage Location',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (_customBackupDir.isNotEmpty
                                            ? const Color(0xFF4F46E5)
                                            : const Color(0xFF10B981))
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _customBackupDir.isNotEmpty
                                        ? PosLocalization.tr('Custom Folder',
                                            settings: widget.settings)
                                        : PosLocalization.tr('Default Folder',
                                            settings: widget.settings),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: _customBackupDir.isNotEmpty
                                          ? const Color(0xFF4F46E5)
                                          : const Color(0xFF059669),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _resolvedBackupDirPath.isNotEmpty
                                  ? _resolvedBackupDirPath
                                  : 'Resolving...',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _chooseDefaultBackupFolder,
                                  icon: const Icon(
                                      Icons.drive_folder_upload_rounded,
                                      size: 15),
                                  label: Text(
                                      PosLocalization.tr('Change Folder',
                                          settings: widget.settings),
                                      style: const TextStyle(fontSize: 11.5)),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _resolvedBackupDirPath.isEmpty
                                      ? null
                                      : () => NativeFileHelper
                                          .openDirectoryInExplorer(
                                              _resolvedBackupDirPath),
                                  icon: const Icon(Icons.folder_open_rounded,
                                      size: 15),
                                  label: Text(
                                      PosLocalization.tr('Open Folder',
                                          settings: widget.settings),
                                      style: const TextStyle(fontSize: 11.5)),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF4F46E5),
                                    side: const BorderSide(
                                        color: Color(0xFF4F46E5)),
                                  ),
                                  onPressed: _browseAndRestoreExternalBackup,
                                  icon: const Icon(Icons.restore_page_rounded,
                                      size: 15),
                                  label: Text(
                                      PosLocalization.tr('Restore From File...',
                                          settings: widget.settings),
                                      style: const TextStyle(fontSize: 11.5)),
                                ),
                                if (_customBackupDir.isNotEmpty)
                                  TextButton.icon(
                                    onPressed: () =>
                                        _updateCustomBackupFolder(''),
                                    icon: const Icon(Icons.restart_alt_rounded,
                                        size: 15),
                                    label: Text(
                                        PosLocalization.tr('Reset Default',
                                            settings: widget.settings),
                                        style: const TextStyle(fontSize: 11.5)),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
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
                                const Icon(Icons.schedule_rounded,
                                    size: 18, color: Color(0xFF4F46E5)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    PosLocalization.tr(
                                        'Automated Backup Scheduler & Retention',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                                Switch(
                                  value: _autoBackupEnabled,
                                  onChanged: (v) =>
                                      setState(() => _autoBackupEnabled = v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: SmartMenuDropdown<String>(
                                    value: _backupFrequency,
                                    items: const ['daily', 'weekly', 'custom'],
                                    decoration: InputDecoration(
                                      labelText: PosLocalization.tr('Frequency',
                                          settings: widget.settings),
                                      isDense: true,
                                      border: const OutlineInputBorder(),
                                    ),
                                    labelBuilder: (val) => switch (val) {
                                      'weekly' => PosLocalization.tr(
                                          'Weekly (7d)',
                                          settings: widget.settings),
                                      'custom' => PosLocalization.tr(
                                          'Custom Hours',
                                          settings: widget.settings),
                                      _ => PosLocalization.tr('Daily (24h)',
                                          settings: widget.settings),
                                    },
                                    onChanged: (v) =>
                                        setState(() => _backupFrequency = v),
                                  ),
                                ),
                                if (_backupFrequency == 'custom') ...[
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 100,
                                    child: TextField(
                                      controller: _backupIntervalHoursCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: InputDecoration(
                                        labelText: PosLocalization.tr(
                                            'Every (hrs)',
                                            settings: widget.settings),
                                        isDense: true,
                                        border: const OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 110,
                                  child: TextField(
                                    controller: _backupRetentionCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: InputDecoration(
                                      labelText: PosLocalization.tr(
                                          'Keep Last N',
                                          settings: widget.settings),
                                      isDense: true,
                                      border: const OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed: _isSavingBackupSchedule
                                      ? null
                                      : () async {
                                          final messenger =
                                              AppToast.of(context);
                                          setState(() =>
                                              _isSavingBackupSchedule = true);
                                          try {
                                            final hrs = int.tryParse(
                                                    _backupIntervalHoursCtrl
                                                        .text
                                                        .trim()) ??
                                                24;
                                            final keep = int.tryParse(
                                                    _backupRetentionCtrl.text
                                                        .trim()) ??
                                                10;
                                            final db = await DatabaseService
                                                .initialize();
                                            // Re-read latest settings from DB so we never overwrite a newer lastAutoBackupAt
                                            final latestSettings =
                                                await db.getBusinessSettings();
                                            final updated =
                                                latestSettings.copyWith(
                                              autoBackupEnabled:
                                                  _autoBackupEnabled,
                                              backupFrequency: _backupFrequency,
                                              backupIntervalHours:
                                                  hrs > 0 ? hrs : 24,
                                              backupRetentionCount:
                                                  keep > 0 ? keep : 10,
                                            );
                                            await db.updateBusinessSettings(
                                                updated);
                                            BusinessSettings finalSettings =
                                                updated;
                                            if (updated.autoBackupEnabled) {
                                              await BackupUpdateService.instance
                                                  .runScheduledBackupIfDue(
                                                settings: updated,
                                                db: db,
                                              );
                                              finalSettings = await db
                                                  .getBusinessSettings();
                                              await _loadBackups();
                                            }
                                            widget.onSettingsUpdated(
                                                finalSettings);
                                            if (mounted) {
                                              messenger.showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                      'Automated backup schedule saved!'),
                                                  backgroundColor:
                                                      Color(0xFF10B981),
                                                ),
                                              );
                                            }
                                          } catch (e) {
                                            if (mounted) {
                                              messenger.showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                      'Failed to save backup schedule: $e'),
                                                  backgroundColor: Colors.red,
                                                ),
                                              );
                                            }
                                          } finally {
                                            if (mounted) {
                                              setState(() =>
                                                  _isSavingBackupSchedule =
                                                      false);
                                            }
                                          }
                                        },
                                  child: Text(_isSavingBackupSchedule
                                      ? PosLocalization.tr('Saving...',
                                          settings: widget.settings)
                                      : PosLocalization.tr('Save Schedule',
                                          settings: widget.settings)),
                                ),
                              ],
                            ),
                            if (widget.settings.lastAutoBackupAt.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  PosLocalization.trParams(
                                      'Last Auto Backup: {time}',
                                      {
                                        'time': widget.settings.lastAutoBackupAt
                                      },
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontSize: 10.5, color: Colors.grey),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              PosLocalization.trParams(
                                  'Stored Database Backups ({count})',
                                  {'count': '${_backupFiles.length}'},
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFEF4444),
                              side: const BorderSide(color: Color(0xFFEF4444)),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6)),
                            ),
                            icon:
                                const Icon(Icons.bug_report_rounded, size: 14),
                            label: Text(
                              PosLocalization.tr('View Error Logs',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                            onPressed: () => SystemLogsDialog.show(context),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.refresh, size: 18),
                            tooltip: PosLocalization.tr('Refresh Backups',
                                settings: widget.settings),
                            onPressed: _loadBackups,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: Material(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _isLoadingBackups
                              ? const Center(
                                  child: Padding(
                                      padding: EdgeInsets.all(24),
                                      child: CircularProgressIndicator()))
                              : _backupFiles.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                                Icons.folder_open_rounded,
                                                size: 36,
                                                color: Colors.grey),
                                            const SizedBox(height: 8),
                                            Text(
                                              PosLocalization.tr(
                                                  'No manual backups saved yet.\nClick "Backup Now" to create your first safe snapshot.',
                                                  settings: widget.settings),
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey.shade500),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      shrinkWrap: true,
                                      itemCount: _backupFiles.length,
                                      separatorBuilder: (_, __) =>
                                          const Divider(height: 1),
                                      itemBuilder: (ctx, idx) {
                                        final item = _backupFiles[idx];
                                        final name = item.path
                                            .split(Platform.pathSeparator)
                                            .last;
                                        final isZip =
                                            name.toLowerCase().endsWith('.zip');
                                        final isSql =
                                            name.toLowerCase().endsWith('.sql');
                                        FileStat? stat;
                                        try {
                                          stat = item.statSync();
                                        } catch (_) {
                                          stat = null;
                                        }
                                        return ListTile(
                                          dense: true,
                                          leading: Icon(
                                              isZip
                                                  ? Icons.folder_zip_rounded
                                                  : (isSql
                                                      ? Icons.dns_rounded
                                                      : Icons.storage_rounded),
                                              color: isZip
                                                  ? const Color(0xFF10B981)
                                                  : (isSql
                                                      ? const Color(0xFF00758F)
                                                      : const Color(
                                                          0xFF0038B8)),
                                              size: 20),
                                          title: Text(
                                            name,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          subtitle: Text(
                                            stat != null
                                                ? '${isSql ? 'MySQL SQL Dump' : (isZip ? 'Full Bundle (DB + Images)' : 'DB Backup')} • ${_formatFileSize(stat.size)} • ${_formatFileDate(stat.modified)}'
                                                : 'Backup file unavailable',
                                            style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.grey),
                                          ),
                                          trailing: OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.red,
                                              side: const BorderSide(
                                                  color: Colors.red),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () =>
                                                _confirmAndRestoreBackup(item),
                                            child: Text(
                                                PosLocalization.tr('Restore',
                                                    settings: widget.settings),
                                                style: const TextStyle(
                                                    fontSize: 11)),
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
