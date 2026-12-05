import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../models/models.dart';
import '../repositories/base_repository.dart';
import 'app_logger.dart';
import 'auth_service.dart';
import 'cloud_sync_service.dart';
import 'database_encryption_service.dart';
import 'database_service.dart';
import 'embedded_database_service.dart';
import 'local_api_service.dart';
import 'localization_service.dart';
import 'mysql_service.dart';
import 'product_image_service.dart';
import 'qulop_service.dart';

/// Enterprise Software Update & Encrypted Database Backup Center Service
class BackupUpdateService {
  static const String currentAppVersion = '1.3.4';
  static const int currentBuildNumber = 9;
  static const String defaultUpdateFeedUrl =
      'https://webpixels.net/updates/smartpos/version.json';

  static final ValueNotifier<Map<String, dynamic>?> availableUpdateNotifier =
      ValueNotifier<Map<String, dynamic>?>(null);

  static BackupUpdateService? _instance;
  static BackupUpdateService get instance =>
      _instance ??= BackupUpdateService._();

  BackupUpdateService._();
  Timer? _autoBackupTimer;

  bool get isSchedulerRunning => _autoBackupTimer != null;

  /// Compares semantic versions (`1.1.2` vs `1.1.1`) plus optional build numbers.
  static bool isNewerVersion(
    String remoteVersion, {
    String currentVersion = currentAppVersion,
    int? remoteBuild,
    int currentBuild = currentBuildNumber,
  }) {
    List<int> parseParts(String v) {
      final clean = v.trim().toLowerCase().replaceFirst(RegExp(r'^v'), '');
      final base = clean.split('+').first.split('-').first;
      return base
          .split('.')
          .map((seg) => int.tryParse(seg.trim()) ?? 0)
          .toList();
    }

    final rParts = parseParts(remoteVersion);
    final cParts = parseParts(currentVersion);
    final len = rParts.length > cParts.length ? rParts.length : cParts.length;
    for (int i = 0; i < len; i++) {
      final r = i < rParts.length ? rParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }
    if (remoteBuild != null && remoteBuild > currentBuild) return true;
    return false;
  }

  File _updateConfigFile({Directory? baseDirOverride}) {
    final base = baseDirOverride?.path ?? path.join(_getBaseDir(), 'SmartPOS');
    return File(path.join(base, 'update_config.json'));
  }

  Future<String> loadUpdateFeedUrl({Directory? baseDirOverride}) async {
    try {
      final f = _updateConfigFile(baseDirOverride: baseDirOverride);
      if (f.existsSync()) {
        final decoded = jsonDecode(await f.readAsString());
        if (decoded is Map && decoded['feed_url'] is String) {
          final configured = (decoded['feed_url'] as String).trim();
          if (configured.isNotEmpty) return configured;
        }
      }
    } catch (_) {}
    return defaultUpdateFeedUrl;
  }

  Future<void> saveUpdateFeedUrl(String url,
      {Directory? baseDirOverride}) async {
    final f = _updateConfigFile(baseDirOverride: baseDirOverride);
    if (!f.parent.existsSync()) {
      f.parent.createSync(recursive: true);
    }
    await f.writeAsString(
      jsonEncode({
        'feed_url': url.trim(),
        'updated_at': DateTime.now().toIso8601String(),
      }),
      flush: true,
    );
  }

  /// Resolves interval in hours from frequency setting ('daily', 'weekly', 'custom').
  static Duration intervalForSettings(BusinessSettings settings) {
    switch (settings.backupFrequency.toLowerCase()) {
      case 'weekly':
        return const Duration(days: 7);
      case 'custom':
        final hours = settings.backupIntervalHours > 0
            ? settings.backupIntervalHours
            : 24;
        return Duration(hours: hours);
      case 'daily':
      default:
        return const Duration(hours: 24);
    }
  }

  /// Returns true when automated backup is enabled and the configured schedule interval has elapsed.
  static bool isAutoBackupDue(BusinessSettings settings, {DateTime? now}) {
    if (!settings.autoBackupEnabled) return false;
    final lastRaw = settings.lastAutoBackupAt.trim();
    if (lastRaw.isEmpty) return true;
    final last = DateTime.tryParse(lastRaw);
    if (last == null) return true;
    final checkNow = now ?? DateTime.now();
    return checkNow.difference(last) >= intervalForSettings(settings);
  }

  /// Creates a safety backup before schema upgrades on file-backed databases.
  Future<File?> createPreMigrationBackupIfNeeded({
    required String dbPath,
    required int oldVersion,
    required int newVersion,
    Directory? targetDir,
  }) async {
    if (dbPath.isEmpty ||
        dbPath == inMemoryDatabasePath ||
        oldVersion >= newVersion ||
        !File(dbPath).existsSync()) {
      return null;
    }
    try {
      // Flush WAL frames into the main DB file before snapshotting
      final openDb = DatabaseService.instanceOrNull;
      if (openDb != null &&
          openDb.db.isOpen &&
          openDb.dbFilePath != null &&
          path.equals(openDb.dbFilePath!, dbPath)) {
        try {
          await openDb.db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
        } catch (e, st) {
          AppLogger.warning('BackupUpdateService',
              'WAL checkpoint before pre-migration backup skipped', e, st);
        }
      }
      final dir = targetDir ?? await getBackupDirectory();
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final dest = File(
        path.join(
          dir.path,
          'smartpos_premigration_v${oldVersion}_to_v${newVersion}_$stamp.db.enc',
        ),
      );
      await DatabaseEncryptionService.encryptFile(File(dbPath), dest);
      AppLogger.info(
        'BackupUpdateService',
        'Pre-migration backup created at ${dest.path} (v$oldVersion -> v$newVersion)',
      );
      return dest;
    } catch (e, st) {
      AppLogger.warning(
          'BackupUpdateService', 'Pre-migration backup failed', e, st);
      return null;
    }
  }

  static bool _isSupportedBackupFile(String filePath) {
    final lower = filePath.toLowerCase();
    return lower.endsWith('.db.enc') ||
        lower.endsWith('.zip') ||
        lower.endsWith('.db') ||
        lower.endsWith('.sql');
  }

  /// Prunes oldest backup files so at most [keepCount] backups remain.
  Future<int> enforceBackupRetention({
    required int keepCount,
    Directory? targetDir,
  }) async {
    if (keepCount <= 0) return 0;
    final dir = targetDir ?? await getBackupDirectory();
    if (!dir.existsSync()) return 0;
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => _isSupportedBackupFile(f.path))
        .toList();
    if (files.length <= keepCount) return 0;
    files
        .sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    int deleted = 0;
    for (final stale in files.skip(keepCount)) {
      try {
        await stale.delete();
        deleted++;
      } catch (e, st) {
        AppLogger.warning('BackupUpdateService',
            'Failed deleting old backup ${stale.path}', e, st);
      }
    }
    return deleted;
  }

  /// Executes an automatic backup if due, updates `last_auto_backup_at`, and trims retention.
  Future<File?> runScheduledBackupIfDue({
    required BusinessSettings settings,
    DatabaseService? db,
    Directory? targetDir,
    String? dbPathOverride,
    DateTime? now,
  }) async {
    final checkNow = now ?? DateTime.now();
    if (!isAutoBackupDue(settings, now: checkNow)) return null;

    final file = (settings.isMySql &&
            !Platform.environment.containsKey('FLUTTER_TEST') &&
            hasMySqlCliTool('mysqldump'))
        ? await createMySqlSqlBackup(settings, targetDir: targetDir)
        : await createBackup(
            customNote: 'scheduled_${settings.backupFrequency}',
            targetDir: targetDir,
            dbPathOverride: dbPathOverride,
          );
    await enforceBackupRetention(
      keepCount: settings.backupRetentionCount,
      targetDir: targetDir,
    );
    final updated =
        settings.copyWith(lastAutoBackupAt: checkNow.toIso8601String());
    if (db != null) {
      await BaseRepository.runWithSystemServiceAuth(
        () => db.updateBusinessSettings(updated),
      );
    } else if (DatabaseService.instanceOrNull != null) {
      await BaseRepository.runWithSystemServiceAuth(
        () => DatabaseService.instance.updateBusinessSettings(updated),
      );
    }
    return file;
  }

  /// Starts periodic background check for due scheduled backups (skipped in flutter test).
  void startAutoBackupScheduler(
      {Duration checkInterval = const Duration(minutes: 15)}) {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    _autoBackupTimer?.cancel();
    _autoBackupTimer = Timer.periodic(checkInterval, (_) async {
      try {
        final db = DatabaseService.instanceOrNull;
        if (db == null || !db.db.isOpen) return;
        final settings = await db.getBusinessSettings();
        await runScheduledBackupIfDue(settings: settings, db: db);
      } catch (e, st) {
        AppLogger.warning(
            'BackupUpdateService', 'Scheduled backup tick failed', e, st);
      }
    });
  }

  void stopAutoBackupScheduler() {
    _autoBackupTimer?.cancel();
    _autoBackupTimer = null;
  }

  String _getBaseDir() {
    return Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
  }

  /// Active SQLite Database path matching DatabaseService
  String getActiveDatabasePath() {
    final openPath = DatabaseService.instanceOrNull?.dbFilePath;
    if (openPath != null &&
        openPath.isNotEmpty &&
        openPath != inMemoryDatabasePath) {
      return openPath;
    }
    final base = _getBaseDir();
    return path.join(base, 'SmartPOS', 'smart_pos.db');
  }

  /// Default built-in directory where backups are stored (`%LOCALAPPDATA%/SmartPOS/backups`).
  Future<Directory> getDefaultBackupDirectory() async {
    final base = _getBaseDir();
    final backupDir = Directory(path.join(base, 'SmartPOS', 'backups'));
    if (!backupDir.existsSync()) {
      backupDir.createSync(recursive: true);
    }
    return backupDir;
  }

  /// Directory where automated & manual backups are stored.
  /// Honors [BusinessSettings.customBackupDir] when configured and writable,
  /// falling back safely to [getDefaultBackupDirectory] if unavailable.
  Future<Directory> getBackupDirectory({String? customDirOverride}) async {
    String customPath = (customDirOverride ?? '').trim();
    if (customPath.isEmpty) {
      try {
        final inst = DatabaseService.instanceOrNull;
        if (inst != null && inst.db.isOpen) {
          final settings = await inst.getBusinessSettings();
          customPath = settings.customBackupDir.trim();
        }
      } catch (_) {}
    }
    if (customPath.isNotEmpty) {
      try {
        final customDir = Directory(customPath);
        if (!customDir.existsSync()) {
          customDir.createSync(recursive: true);
        }
        return customDir;
      } catch (e, st) {
        AppLogger.warning(
          'BackupUpdateService',
          'Custom backup folder "$customPath" unavailable; falling back to default directory',
          e,
          st,
        );
      }
    }
    return getDefaultBackupDirectory();
  }

  static final List<int> _sqliteMagicBytes = utf8.encode('SQLite format 3\x00');

  static bool _isSecureUpdateUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return true;
    final host = uri.host.toLowerCase();
    return scheme == 'http' && (host == '127.0.0.1' || host == 'localhost');
  }

  static Future<bool> _validateStagedSqliteFile(File stagedFile) async {
    if (!stagedFile.existsSync()) return false;
    final len = await stagedFile.length();
    if (len < 100) return false;

    final raf = await stagedFile.open();
    try {
      final header = await raf.read(16);
      if (header.length < 16) return false;
      for (int i = 0; i < 16; i++) {
        if (header[i] != _sqliteMagicBytes[i]) return false;
      }
    } finally {
      await raf.close();
    }

    sqfliteFfiInit();
    Database? checkDb;
    try {
      checkDb = await databaseFactoryFfi.openDatabase(
        stagedFile.path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      final rows = await checkDb.rawQuery('PRAGMA integrity_check;');
      if (rows.isEmpty) return false;
      final firstVal = rows.first.values.first?.toString().trim().toLowerCase();
      return firstVal == 'ok';
    } catch (_) {
      return false;
    } finally {
      try {
        await checkDb?.close();
      } catch (_) {}
    }
  }

  /// Creates a timestamped AES-256-GCM encrypted backup copy of the SQLite database.
  /// Uses `VACUUM INTO` when the database is currently open for a transaction-safe snapshot,
  /// and supports optional [passphrase] for cross-PC portable encrypted backups.
  Future<File> createBackup({
    String? customNote,
    Directory? targetDir,
    String? dbPathOverride,
    String? passphrase,
  }) async {
    final backupDir = targetDir ?? await getBackupDirectory();
    if (!backupDir.existsSync()) {
      backupDir.createSync(recursive: true);
    }
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

    final backupFileName = 'smartpos_backup_$stamp.db.enc';
    final backupPath = path.join(backupDir.path, backupFileName);
    final destFile = File(backupPath);

    final openInst = DatabaseService.instanceOrNull;
    final openFilePath = openInst?.dbFilePath;
    final effectivePath = (dbPathOverride != null && dbPathOverride.isNotEmpty)
        ? dbPathOverride
        : ((openFilePath != null &&
                openFilePath != inMemoryDatabasePath &&
                File(openFilePath).existsSync())
            ? openFilePath
            : getActiveDatabasePath());

    final isLiveOpenDb = openInst != null &&
        openInst.db.isOpen &&
        openInst.dbFilePath != null &&
        path.normalize(openInst.dbFilePath!).toLowerCase() ==
            path.normalize(effectivePath).toLowerCase();

    final activeDbFile = File(effectivePath);
    if (activeDbFile.existsSync()) {
      final stageFile = File(
        path.join(
            backupDir.path, '.stage_backup_${now.microsecondsSinceEpoch}.db'),
      );
      bool snapshottedToStage = false;
      try {
        if (isLiveOpenDb) {
          try {
            if (stageFile.existsSync()) await stageFile.delete();
            final escapedStagePath = stageFile.path.replaceAll("'", "''");
            await openInst.db.execute("VACUUM INTO '$escapedStagePath'");
            snapshottedToStage = stageFile.existsSync();
          } catch (_) {
            await openInst.checkpointWal();
          }
        }
        if (!snapshottedToStage &&
            passphrase != null &&
            passphrase.trim().isNotEmpty) {
          await activeDbFile.copy(stageFile.path);
          snapshottedToStage = true;
        }

        if (snapshottedToStage &&
            passphrase != null &&
            passphrase.trim().isNotEmpty) {
          // Strip machine-bound enc:gcm1: secrets inside staging DB before whole-file
          // Argon2id + AES-256-GCM encryption so the backup restores cleanly on any PC.
          sqfliteFfiInit();
          Database? stageDb;
          try {
            stageDb = await databaseFactoryFfi.openDatabase(stageFile.path);
            await DatabaseEncryptionService.prepareStagingDbForPortableBackup(
                stageDb);
          } catch (_) {
          } finally {
            try {
              await stageDb?.close();
            } catch (_) {}
          }
        }

        final sourceToEncrypt = snapshottedToStage ? stageFile : activeDbFile;
        await DatabaseEncryptionService.encryptFile(
          sourceToEncrypt,
          destFile,
          passphrase: passphrase,
        );
      } finally {
        if (stageFile.existsSync()) {
          try {
            await stageFile.delete();
          } catch (_) {}
        }
      }
      AppLogger.info(
        'BackupUpdateService',
        'Created encrypted backup at $backupPath${customNote != null ? ' ($customNote)' : ''}',
      );
      return destFile;
    } else {
      final encryptedPlaceholder = await DatabaseEncryptionService.encryptBytes(
        Uint8List.fromList(utf8.encode('Smart POS Schema Backup $stamp')),
        passphrase: passphrase,
      );
      await destFile.writeAsBytes(encryptedPlaceholder, flush: true);
      AppLogger.warning(
        'BackupUpdateService',
        'Active database file not found at $effectivePath; wrote encrypted placeholder backup at $backupPath',
      );
      return destFile;
    }
  }

  /// Lists all stored database & full bundle backups (`.zip`, `.db.enc`, `.db`, and `.sql`).
  Future<List<FileSystemEntity>> listBackups(
      {String? customDirOverride}) async {
    final dir = await getBackupDirectory(customDirOverride: customDirOverride);
    if (!dir.existsSync()) return [];
    final list = dir
        .listSync()
        .where((f) => f is File && _isSupportedBackupFile(f.path))
        .toList();
    list.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return list;
  }

  /// Checks whether [file] (either `.db.enc` or `.zip` bundle) requires a portable passphrase.
  Future<bool> isBackupPassphraseRequired(File file) async {
    if (!file.existsSync()) return false;
    if (!file.path.toLowerCase().endsWith('.zip')) {
      return DatabaseEncryptionService.isPortablePassphraseBackup(file);
    }
    try {
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final norm = entry.name.replaceAll('\\', '/').toLowerCase();
        if (norm == 'manifest.json') {
          final decoded = jsonDecode(utf8.decode(entry.content));
          if (decoded is Map && decoded['hasPassphrase'] is bool) {
            return decoded['hasPassphrase'] as bool;
          }
        }
      }
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final norm = entry.name.replaceAll('\\', '/').toLowerCase();
        if (norm.endsWith('.db.enc')) {
          final header = entry.content;
          if (header.length >= 6) {
            final magic =
                utf8.decode(header.sublist(0, 6), allowMalformed: true);
            return magic == 'SMPTPB';
          }
        }
      }
    } catch (_) {}
    return false;
  }

  /// Creates a portable ZIP backup bundle containing the AES-encrypted SQLite DB,
  /// all product images (`SmartPOS/product_images` + DB-referenced image paths),
  /// and the business logo when present.
  Future<File> createFullBackupWithImages({
    String? customNote,
    Directory? targetDir,
    String? dbPathOverride,
    String? passphrase,
    Directory? productImagesDirOverride,
  }) async {
    final backupDir = targetDir ?? await getBackupDirectory();
    if (!backupDir.existsSync()) {
      backupDir.createSync(recursive: true);
    }

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final zipPath =
        path.join(backupDir.path, 'smartpos_full_backup_$stamp.zip');
    final tempStageDir = Directory(
      path.join(backupDir.path, '.stage_full_${now.microsecondsSinceEpoch}'),
    );
    await tempStageDir.create(recursive: true);

    try {
      // 1. Create encrypted SQLite snapshot in temporary staging directory
      final encryptedDbFile = await createBackup(
        customNote: customNote,
        targetDir: tempStageDir,
        dbPathOverride: dbPathOverride,
        passphrase: passphrase,
      );

      final archive = Archive();
      final dbBytes = await encryptedDbFile.readAsBytes();
      archive.addFile(ArchiveFile.bytes('database.db.enc', dbBytes));

      // 2. Collect managed product images + any DB-referenced product/logo files
      final addedImageNames = <String>{};
      int imageCount = 0;

      Future<void> addImageFile(File f,
          {String archivePrefix = 'product_images'}) async {
        if (!f.existsSync()) return;
        final baseName = path.basename(f.path);
        if (baseName.isEmpty) return;
        final key = '$archivePrefix/$baseName'.toLowerCase();
        if (!addedImageNames.add(key)) return;
        final bytes = await f.readAsBytes();
        archive.addFile(ArchiveFile.bytes('$archivePrefix/$baseName', bytes));
        if (archivePrefix == 'product_images') {
          imageCount++;
        }
      }

      final imgDir = ProductImageService.resolveStorageDirectory(
        directoryOverride: productImagesDirOverride,
      );
      if (imgDir.existsSync()) {
        for (final entity in imgDir.listSync(followLinks: false)) {
          if (entity is File) {
            await addImageFile(entity);
          }
        }
      }

      String? logoArchiveEntry;
      final openInst = DatabaseService.instanceOrNull;
      if (openInst != null && openInst.db.isOpen) {
        try {
          final prodRows = await openInst.db.rawQuery(
            "SELECT image_path, image_color FROM products WHERE deleted_at IS NULL",
          );
          for (final r in prodRows) {
            final resolved = ProductImageService.resolveImagePath(
              imagePath: r['image_path'] as String?,
              imageColor: r['image_color'] as String?,
            );
            if (resolved != null && resolved.isNotEmpty) {
              await addImageFile(File(resolved));
            }
          }
        } catch (_) {}

        try {
          final settings = await openInst.getBusinessSettings();
          final logoPath = settings.logoPath.trim();
          if (logoPath.isNotEmpty) {
            final logoFile = File(logoPath);
            if (logoFile.existsSync()) {
              final logoName = path.basename(logoFile.path);
              logoArchiveEntry = 'assets/$logoName';
              await addImageFile(logoFile, archivePrefix: 'assets');
            }
          }
        } catch (_) {}
      }

      // 3. Add manifest metadata
      final manifest = <String, dynamic>{
        'version': 1,
        'appVersion': currentAppVersion,
        'createdAt': now.toIso8601String(),
        'hasPassphrase': passphrase != null && passphrase.trim().isNotEmpty,
        'productImageCount': imageCount,
        if (logoArchiveEntry != null) 'logoFile': logoArchiveEntry,
        if (customNote != null && customNote.isNotEmpty) 'note': customNote,
      };
      archive.addFile(
        ArchiveFile.string('manifest.json', jsonEncode(manifest)),
      );

      final zipBytes = ZipEncoder().encodeBytes(archive);
      final destZip = File(zipPath);
      await destZip.writeAsBytes(zipBytes, flush: true);

      AppLogger.info(
        'BackupUpdateService',
        'Created full backup bundle at $zipPath ($imageCount product image(s))',
      );
      return destZip;
    } finally {
      if (tempStageDir.existsSync()) {
        try {
          await tempStageDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Restores database (and optional product images + store logo from `.zip` bundles)
  /// after verifying decryption, SQLite header magic, and `PRAGMA integrity_check == 'ok'`
  /// on a staging copy BEFORE closing or modifying the live database.
  Future<bool> restoreFromBackup(
    String backupFilePath, {
    String? dbPathOverride,
    String? passphrase,
    Directory? productImagesDirOverride,
    void Function(BusinessSettings restoredSettings)? onSettingsReloaded,
  }) async {
    final backupFile = File(backupFilePath);
    if (!backupFile.existsSync()) {
      AppLogger.warning(
          'BackupUpdateService', 'Backup not found: $backupFilePath');
      return false;
    }

    final targetPath = dbPathOverride ?? getActiveDatabasePath();
    final activeDbFile = File(targetPath);
    if (!activeDbFile.parent.existsSync()) {
      await activeDbFile.parent.create(recursive: true);
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final stageFile = File('$targetPath.restore_stage_$stamp.tmp');
    final preRestoreBak = File('$targetPath.pre_restore.bak');
    Directory? extractedBundleDir;
    bool liveDbSwapped = false;

    try {
      File dbSourceFile = backupFile;
      final restoredImageMap = <String, String>{};
      String? restoredLogoPath;

      // 0. If restoring a full `.zip` bundle, safely unpack & locate DB + media assets
      if (backupFilePath.toLowerCase().endsWith('.zip')) {
        extractedBundleDir = Directory(
          path.join(activeDbFile.parent.path, '.restore_bundle_$stamp'),
        );
        await extractedBundleDir.create(recursive: true);

        final zipBytes = await backupFile.readAsBytes();
        final archive = ZipDecoder().decodeBytes(zipBytes);
        File? extractedDb;
        for (final entry in archive) {
          if (!entry.isFile) continue;
          final normalizedRel = entry.name.replaceAll('\\', '/');
          final parts = normalizedRel
              .split('/')
              .where((seg) => seg.isNotEmpty && seg != '.' && seg != '..')
              .toList();
          if (parts.isEmpty) continue;
          final outPath = path.joinAll([extractedBundleDir.path, ...parts]);
          if (!path.isWithin(extractedBundleDir.path, outPath)) {
            continue;
          }
          final outFile = File(outPath);
          await outFile.parent.create(recursive: true);
          await outFile.writeAsBytes(entry.content, flush: true);

          final lowerRel = parts.join('/').toLowerCase();
          if (lowerRel == 'database.db.enc' ||
              lowerRel == 'database.db' ||
              (extractedDb == null &&
                  (lowerRel.endsWith('.db.enc') || lowerRel.endsWith('.db')))) {
            extractedDb = outFile;
          }
        }
        if (extractedDb == null || !extractedDb.existsSync()) {
          AppLogger.error(
            'BackupUpdateService',
            'Rejected zip restore of $backupFilePath: no SQLite backup found inside archive.',
          );
          return false;
        }
        dbSourceFile = extractedDb;
      }

      // 1. Decrypt/copy into isolated staging file FIRST (live DB remains untouched!)
      if (await DatabaseEncryptionService.isEncryptedFile(dbSourceFile)) {
        await DatabaseEncryptionService.decryptFile(
          dbSourceFile,
          stageFile,
          passphrase: passphrase,
        );
      } else {
        await dbSourceFile.copy(stageFile.path);
      }

      // 2. Verify SQLite magic header + PRAGMA integrity_check == 'ok' BEFORE touching live DB
      final isHealthy = await _validateStagedSqliteFile(stageFile);
      if (!isHealthy) {
        AppLogger.error(
          'BackupUpdateService',
          'Rejected restore of $backupFilePath: staged file failed SQLite header or PRAGMA integrity_check.',
        );
        if (stageFile.existsSync()) await stageFile.delete();
        return false;
      }

      // 3. Pause background DB consumers, close live SQLite handle, preserve rollback copy, and atomically swap verified DB
      final wasLanRunning = LocalApiService.instance.isRunning;
      final lanPort = LocalApiService.instance.port;
      final wasSchedulerRunning = isSchedulerRunning;
      if (wasSchedulerRunning) stopAutoBackupScheduler();
      CloudSyncService.stopPeriodicSync();
      if (wasLanRunning) {
        await LocalApiService.instance.stopServer();
      }
      await DatabaseService.closeOpenInstanceIfPathMatches(targetPath);
      for (final suffix in ['-wal', '-shm']) {
        final sidecar = File('$targetPath$suffix');
        if (sidecar.existsSync()) {
          await sidecar.delete();
        }
      }

      if (activeDbFile.existsSync()) {
        await activeDbFile.copy(preRestoreBak.path);
      }
      await stageFile.copy(activeDbFile.path);
      liveDbSwapped = true;
      if (stageFile.existsSync()) {
        await stageFile.delete();
      }

      // 4. Restore bundled product images & logo before opening DB so paths remap cleanly
      if (extractedBundleDir != null && extractedBundleDir.existsSync()) {
        final bundledImgDir =
            Directory(path.join(extractedBundleDir.path, 'product_images'));
        if (bundledImgDir.existsSync()) {
          final targetImgDir = ProductImageService.resolveStorageDirectory(
            directoryOverride: productImagesDirOverride,
          );
          if (!targetImgDir.existsSync()) {
            await targetImgDir.create(recursive: true);
          }
          for (final entity in bundledImgDir.listSync(followLinks: false)) {
            if (entity is File) {
              final baseName = path.basename(entity.path);
              final dest = path.join(targetImgDir.path, baseName);
              await entity.copy(dest);
              restoredImageMap[baseName.toLowerCase()] = dest;
            }
          }
        }

        final bundledAssetsDir =
            Directory(path.join(extractedBundleDir.path, 'assets'));
        if (bundledAssetsDir.existsSync()) {
          final targetLogoDir =
              Directory(path.join(activeDbFile.parent.path, 'logos'));
          if (!targetLogoDir.existsSync()) {
            await targetLogoDir.create(recursive: true);
          }
          for (final entity in bundledAssetsDir.listSync(followLinks: false)) {
            if (entity is File) {
              final dest =
                  path.join(targetLogoDir.path, path.basename(entity.path));
              await entity.copy(dest);
              restoredLogoPath = dest;
            }
          }
        }
      }

      final restoredDb =
          await DatabaseService.initialize(customPath: activeDbFile.path);

      // 5. Remap product image paths & business logo path to local machine folders
      if (restoredImageMap.isNotEmpty) {
        final rows = await restoredDb.db.rawQuery(
            'SELECT id, image_path, image_color FROM products WHERE deleted_at IS NULL');
        for (final row in rows) {
          final id = row['id'] as int?;
          if (id == null) continue;
          final rawPath = ProductImageService.resolveImagePath(
            imagePath: row['image_path'] as String?,
            imageColor: row['image_color'] as String?,
          );
          if (rawPath == null || rawPath.isEmpty) continue;
          final fileName =
              rawPath.split(RegExp(r'[/\\]')).last.trim().toLowerCase();
          final localDest = restoredImageMap[fileName];
          if (localDest != null && localDest != row['image_path']) {
            await restoredDb.db.update(
              'products',
              {'image_path': localDest},
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }
      }
      if (restoredLogoPath != null && restoredLogoPath.isNotEmpty) {
        await restoredDb.db.update(
          'business_settings',
          {'logo_path': restoredLogoPath},
        );
      }

      final restoredSettings = await restoredDb.getBusinessSettings();
      PosLocalization.setActiveSettings(restoredSettings);
      onSettingsReloaded?.call(restoredSettings);
      await DatabaseEncryptionService.sealVaultSnapshot(activeDbFile.path);
      await AuthService.logout(
        reason: 'Database was restored from backup. Please sign in again.',
      );
      if (wasLanRunning) {
        await LocalApiService.instance.startServer(port: lanPort);
      }
      await CloudSyncService.initialize(restoredSettings);
      if (wasSchedulerRunning) startAutoBackupScheduler();
      if (preRestoreBak.existsSync()) {
        try {
          await preRestoreBak.delete();
        } catch (_) {}
      }
      AppLogger.info(
          'BackupUpdateService', 'Restored database from $backupFilePath');
      return true;
    } catch (e, st) {
      if (stageFile.existsSync()) {
        try {
          await stageFile.delete();
        } catch (_) {}
      }
      // Automatic rollback if live DB was already swapped before failure
      if (liveDbSwapped && preRestoreBak.existsSync()) {
        try {
          await DatabaseService.closeOpenInstanceIfPathMatches(targetPath);
          await preRestoreBak.copy(activeDbFile.path);
          await DatabaseService.initialize(customPath: activeDbFile.path);
          AppLogger.warning(
            'BackupUpdateService',
            'Automatically rolled back live database from pre_restore.bak after failed restore.',
          );
        } catch (rbErr, rbSt) {
          AppLogger.critical(
            'BackupUpdateService',
            'Rollback from pre_restore.bak failed',
            rbErr,
            rbSt,
          );
        }
      }
      AppLogger.error('BackupUpdateService',
          'Failed restoring backup $backupFilePath', e, st);
      return false;
    } finally {
      if (extractedBundleDir != null && extractedBundleDir.existsSync()) {
        try {
          await extractedBundleDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  String? _resolveMySqlCliTool(String toolName) {
    final exeName = Platform.isWindows ? '$toolName.exe' : toolName;
    final engineExe = EmbeddedDatabaseService.findEngineExecutable();
    if (engineExe != null) {
      final candidate = File(path.join(path.dirname(engineExe), exeName));
      if (candidate.existsSync()) return candidate.path;
    }

    // Check system PATH entries directly so we never blindly assume availability.
    final envPath = Platform.environment['PATH'] ?? '';
    final sep = Platform.isWindows ? ';' : ':';
    for (final dirPath in envPath.split(sep)) {
      final cleanDir = dirPath.trim().replaceAll('"', '');
      if (cleanDir.isEmpty) continue;
      final candidate = File(path.join(cleanDir, exeName));
      if (candidate.existsSync()) return candidate.path;
    }

    if (Platform.isWindows) {
      const commonDirs = [
        r'C:\xampp\mysql\bin',
        r'C:\laragon\bin\mysql',
      ];
      for (final d in commonDirs) {
        final candidate = File(path.join(d, exeName));
        if (candidate.existsSync()) return candidate.path;
      }
    }
    return null;
  }

  /// Returns whether a MySQL CLI utility (`mysqldump` or `mysql`) is available
  /// either in the bundled engine or system PATH.
  bool hasMySqlCliTool(String toolName) =>
      _resolveMySqlCliTool(toolName) != null;

  Future<String> _resolveEffectiveMySqlPassword(
      BusinessSettings settings) async {
    if (settings.dbPassword.isNotEmpty) return settings.dbPassword;
    final host = MySqlService.normalizeHost(settings.dbHost).toLowerCase();
    final port = settings.dbPort > 0 ? settings.dbPort : 3307;
    if ((host == '127.0.0.1' || host == 'localhost') && port != 3306) {
      final stored = await EmbeddedDatabaseService.getStoredRootPassword();
      if (stored != null && stored.isNotEmpty) return stored;
    }
    return '';
  }

  /// Creates a SQL dump backup when `primaryDbType == 'mysql'` using `mysqldump`.
  Future<File> createMySqlSqlBackup(
    BusinessSettings settings, {
    Directory? targetDir,
  }) async {
    final tool = _resolveMySqlCliTool('mysqldump');
    if (tool == null) {
      throw StateError(
        'MySQL backup CLI (mysqldump) was not found in the bundled engine or system PATH.',
      );
    }
    final safeDbName = MySqlService.sanitizeDbIdentifier(settings.dbName);
    final backupDir = targetDir ?? await getBackupDirectory();
    if (!backupDir.existsSync()) backupDir.createSync(recursive: true);
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final dest = File(
        path.join(backupDir.path, 'smartpos_mysql_${safeDbName}_$stamp.sql'));

    final effectivePassword = await _resolveEffectiveMySqlPassword(settings);
    final args = <String>[
      '--protocol=TCP',
      '--default-character-set=utf8mb4',
      '-h',
      MySqlService.normalizeHost(settings.dbHost),
      '-P',
      '${settings.dbPort > 0 ? settings.dbPort : 3307}',
      '-u',
      settings.dbUser.isNotEmpty ? settings.dbUser : 'root',
      '--single-transaction',
      '--routines',
      '--triggers',
      safeDbName,
    ];
    final env = <String, String>{
      if (effectivePassword.isNotEmpty) 'MYSQL_PWD': effectivePassword,
    };
    final res = await Process.run(
      tool,
      args,
      environment: env,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) {
      throw StateError(
          'mysqldump failed (exit ${res.exitCode}): ${res.stderr}');
    }
    await dest.writeAsString(res.stdout.toString(),
        encoding: utf8, flush: true);
    AppLogger.info(
        'BackupUpdateService', 'MySQL SQL backup saved: ${dest.path}');
    return dest;
  }

  /// Restores a `.sql` backup into MySQL when `primaryDbType == 'mysql'`.
  Future<bool> restoreMySqlSqlBackup(
    BusinessSettings settings,
    String sqlFilePath,
  ) async {
    final sqlFile = File(sqlFilePath);
    if (!sqlFile.existsSync()) return false;
    final tool = _resolveMySqlCliTool('mysql');
    if (tool == null) {
      throw StateError(
        'MySQL restore CLI (mysql) was not found in the bundled engine or system PATH.',
      );
    }
    final safeDbName = MySqlService.sanitizeDbIdentifier(settings.dbName);
    final effectivePassword = await _resolveEffectiveMySqlPassword(settings);
    final args = <String>[
      '--protocol=TCP',
      '--default-character-set=utf8mb4',
      '-h',
      MySqlService.normalizeHost(settings.dbHost),
      '-P',
      '${settings.dbPort > 0 ? settings.dbPort : 3307}',
      '-u',
      settings.dbUser.isNotEmpty ? settings.dbUser : 'root',
      safeDbName,
    ];
    final env = <String, String>{
      if (effectivePassword.isNotEmpty) 'MYSQL_PWD': effectivePassword,
    };
    final proc = await Process.start(tool, args, environment: env);
    final stdoutFuture = proc.stdout.drain<void>();
    final stderrFuture = utf8.decodeStream(proc.stderr);
    try {
      await proc.stdin.addStream(sqlFile.openRead());
      await proc.stdin.close();
    } catch (e, st) {
      AppLogger.warning(
          'BackupUpdateService', 'Error streaming SQL into mysql stdin', e, st);
      try {
        await proc.stdin.close();
      } catch (_) {}
    }
    await stdoutFuture;
    final err = await stderrFuture;
    final exitCode = await proc.exitCode;
    if (exitCode != 0) {
      AppLogger.error(
          'BackupUpdateService', 'MySQL restore failed (exit $exitCode): $err');
      return false;
    }
    AppLogger.info('BackupUpdateService', 'MySQL restored from $sqlFilePath');
    return true;
  }

  /// Non-blocking startup update check that populates [availableUpdateNotifier]
  /// when a licensed, newer release exists on the update manifest server.
  Future<Map<String, dynamic>?> checkForUpdatesInBackground({
    BusinessSettings? settings,
    http.Client? httpClient,
    String? feedUrlOverride,
    Directory? baseDirOverride,
    bool allowInTest = false,
  }) async {
    if (!allowInTest && Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      final info = await checkOnlineUpdate(
        settings: settings,
        feedUrlOverride: feedUrlOverride,
        httpClient: httpClient,
        baseDirOverride: baseDirOverride,
      );
      if (info['has_update'] == true && info['update_allowed'] == true) {
        availableUpdateNotifier.value = info;
        return info;
      }
      if (info['error'] == null) {
        availableUpdateNotifier.value = null;
      }
    } catch (e, st) {
      AppLogger.warning(
          'BackupUpdateService', 'Background update check failed', e, st);
    }
    return null;
  }

  /// Checks license eligibility, fetches `version.json` manifest, and enforces
  /// vendor revocation & multi-system duplicate license lockouts during update checks.
  Future<Map<String, dynamic>> checkOnlineUpdate({
    BusinessSettings? settings,
    String? feedUrlOverride,
    http.Client? httpClient,
    Directory? baseDirOverride,
  }) async {
    final resolvedSettings = settings ??
        (DatabaseService.instanceOrNull != null
            ? await DatabaseService.instance.getBusinessSettings()
            : BusinessSettings());

    // 1. Local License Gate
    final licStatus = await QulopService.checkCurrentQulop(resolvedSettings);
    if (!licStatus.isValid) {
      return {
        'has_update': false,
        'update_allowed': false,
        'current_version': currentAppVersion,
        'current_build': currentBuildNumber,
        'blocked_reason':
            'Active license required for software updates (${licStatus.message}).',
      };
    }

    // 2. Resolve Vendor Update Manifest URL
    final feedUrl = (feedUrlOverride ??
            await loadUpdateFeedUrl(baseDirOverride: baseDirOverride))
        .trim();
    if (feedUrl.isEmpty) {
      if (!licStatus.allowUpdates) {
        return {
          'has_update': false,
          'update_allowed': false,
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
          'blocked_reason':
              'Online software updates are disabled on your current license plan. Please contact vendor to enable updates or renew.',
        };
      }
      return {
        'has_update': false,
        'update_allowed': true,
        'needs_feed_url': true,
        'current_version': currentAppVersion,
        'current_build': currentBuildNumber,
        'message':
            'Update Server URL is not set yet. Enter your vendor version.json URL and click Check Now.',
      };
    }

    final uri = Uri.tryParse(feedUrl);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        !_isSecureUpdateUri(uri)) {
      if (!licStatus.allowUpdates) {
        return {
          'has_update': false,
          'update_allowed': false,
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
          'blocked_reason':
              'Online software updates are disabled on your current license plan. Please contact vendor to enable updates or renew.',
        };
      }
      return {
        'has_update': false,
        'update_allowed': true,
        'error':
            'Invalid or insecure update manifest URL (HTTPS required): $feedUrl',
        'current_version': currentAppVersion,
        'current_build': currentBuildNumber,
      };
    }

    final currentLicNo = licStatus.licenseNumber.trim().toUpperCase();
    final parentLicNo = licStatus.parentLicenseNumber.trim().toUpperCase();
    final currentKeyHash =
        QulopService.computeKeyHash(resolvedSettings.purchaseKey);

    bool matchesTokenList(dynamic rawList) {
      if (rawList is! List) return false;
      for (final item in rawList) {
        final token = item.toString().trim();
        if (token.isEmpty) continue;
        final upper = token.toUpperCase();
        final lower = token.toLowerCase();
        if (currentKeyHash.isNotEmpty && lower == currentKeyHash) return true;
        if (currentLicNo.isNotEmpty && upper == currentLicNo) return true;
        if (parentLicNo.isNotEmpty && upper == parentLicNo) return true;
      }
      return false;
    }

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final resp = await client.get(uri).timeout(const Duration(seconds: 12));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        if (!licStatus.allowUpdates) {
          return {
            'has_update': false,
            'update_allowed': false,
            'current_version': currentAppVersion,
            'current_build': currentBuildNumber,
            'blocked_reason':
                'Online software updates are disabled on your current license plan. Please contact vendor to enable updates or renew.',
          };
        }
        return {
          'has_update': false,
          'update_allowed': true,
          'error': 'Update server returned HTTP ${resp.statusCode}',
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
        };
      }

      final manifest = jsonDecode(resp.body);
      if (manifest is! Map) {
        return {
          'has_update': false,
          'update_allowed': licStatus.allowUpdates,
          'error': 'Malformed update manifest JSON.',
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
        };
      }

      // 2a. Check static manifest revocation list (`revoked_licenses`)
      if (matchesTokenList(manifest['revoked_licenses'])) {
        final reason =
            'License${currentLicNo.isNotEmpty ? ' ($currentLicNo)' : ''} has been revoked by the vendor. Software locked.';
        await QulopService.recordRemoteLockout(
          licenseKey: resolvedSettings.purchaseKey,
          licenseNumber: currentLicNo,
          reason: reason,
          lockType: 'revoked',
        );
        return {
          'has_update': false,
          'update_allowed': false,
          'software_locked': true,
          'lock_type': 'revoked',
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
          'blocked_reason': reason,
        };
      }

      // 2b. Check static manifest duplicate-license blacklist (`blocked_duplicate_licenses`)
      if (matchesTokenList(manifest['blocked_duplicate_licenses'])) {
        final reason =
            'Duplicate license installation detected on multiple systems${currentLicNo.isNotEmpty ? ' ($currentLicNo)' : ''}. Software locked on all systems.';
        await QulopService.recordRemoteLockout(
          licenseKey: resolvedSettings.purchaseKey,
          licenseNumber: currentLicNo,
          reason: reason,
          lockType: 'duplicate',
        );
        return {
          'has_update': false,
          'update_allowed': false,
          'software_locked': true,
          'lock_type': 'duplicate',
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
          'blocked_reason': reason,
        };
      }

      // 3. Optional Remote Website License Verification Endpoint
      final licenseVerifyUrl =
          (manifest['license_verify_url'] ?? '').toString().trim();
      if (licenseVerifyUrl.isNotEmpty) {
        final verifyUri = Uri.tryParse(licenseVerifyUrl);
        if (verifyUri != null &&
            verifyUri.hasScheme &&
            verifyUri.hasAuthority &&
            _isSecureUpdateUri(verifyUri)) {
          try {
            final hwId = await QulopService.getHardwareId();
            final mac = await QulopService.getDeviceMacAddress();
            final verifyResp = await client
                .post(
                  verifyUri,
                  headers: const {'Content-Type': 'application/json'},
                  body: jsonEncode({
                    'license_key': resolvedSettings.purchaseKey,
                    'license_key_hash': currentKeyHash,
                    'license_number': currentLicNo,
                    'system_role': licStatus.systemRole,
                    'parent_license_number': parentLicNo,
                    'hardware_id': hwId,
                    'mac_address': mac,
                    'business_name': resolvedSettings.businessName,
                    'business_type': resolvedSettings.businessType,
                    'current_version': currentAppVersion,
                  }),
                )
                .timeout(const Duration(seconds: 10));
            if (verifyResp.statusCode >= 200 && verifyResp.statusCode < 300) {
              final body = jsonDecode(verifyResp.body);
              if (body is Map) {
                final isRevoked = body['revoked'] == true ||
                    body['status']?.toString().toLowerCase() == 'revoked';
                final activeCount =
                    (body['active_machines'] as num?)?.toInt() ??
                        (body['active_devices'] as num?)?.toInt() ??
                        1;
                final isDuplicate = body['duplicate_detected'] == true ||
                    body['duplicate_license'] == true ||
                    activeCount > 1;
                final shouldLock =
                    isRevoked || isDuplicate || body['lock_software'] == true;

                if (shouldLock) {
                  final reason = (body['message'] ??
                          (isDuplicate
                              ? 'Same license detected running on multiple computers ($activeCount devices). Software locked on all systems.'
                              : 'License has been revoked on vendor server. Software locked.'))
                      .toString();
                  await QulopService.recordRemoteLockout(
                    licenseKey: resolvedSettings.purchaseKey,
                    licenseNumber: currentLicNo,
                    reason: reason,
                    lockType: isDuplicate ? 'duplicate' : 'revoked',
                  );
                  return {
                    'has_update': false,
                    'update_allowed': false,
                    'software_locked': true,
                    'lock_type': isDuplicate ? 'duplicate' : 'revoked',
                    'current_version': currentAppVersion,
                    'current_build': currentBuildNumber,
                    'blocked_reason': reason,
                  };
                }

                if (body['allow_update'] == false) {
                  return {
                    'has_update': false,
                    'update_allowed': false,
                    'current_version': currentAppVersion,
                    'current_build': currentBuildNumber,
                    'blocked_reason': (body['message'] ??
                            'Server denied software update for this license.')
                        .toString(),
                  };
                }
              }
            } else if (verifyResp.statusCode == 403 ||
                verifyResp.statusCode == 401 ||
                verifyResp.statusCode == 409) {
              Map<String, dynamic>? errBody;
              try {
                final dec = jsonDecode(verifyResp.body);
                if (dec is Map) errBody = Map<String, dynamic>.from(dec);
              } catch (_) {}
              final isDuplicate = verifyResp.statusCode == 409 ||
                  errBody?['duplicate_detected'] == true ||
                  errBody?['duplicate_license'] == true;
              final isRevoked = errBody?['revoked'] == true ||
                  errBody?['lock_software'] == true;
              if (isDuplicate || isRevoked) {
                final reason = (errBody?['message'] ??
                        (isDuplicate
                            ? 'Duplicate license detected on multiple systems. Software locked.'
                            : 'License revoked by vendor server. Software locked.'))
                    .toString();
                await QulopService.recordRemoteLockout(
                  licenseKey: resolvedSettings.purchaseKey,
                  licenseNumber: currentLicNo,
                  reason: reason,
                  lockType: isDuplicate ? 'duplicate' : 'revoked',
                );
                return {
                  'has_update': false,
                  'update_allowed': false,
                  'software_locked': true,
                  'lock_type': isDuplicate ? 'duplicate' : 'revoked',
                  'current_version': currentAppVersion,
                  'current_build': currentBuildNumber,
                  'blocked_reason': reason,
                };
              }
              return {
                'has_update': false,
                'update_allowed': false,
                'current_version': currentAppVersion,
                'current_build': currentBuildNumber,
                'blocked_reason':
                    'License server denied update access (HTTP ${verifyResp.statusCode}).',
              };
            }
          } catch (e, st) {
            AppLogger.warning(
                'BackupUpdateService',
                'Remote license verify unreachable; falling back to local signed key check',
                e,
                st);
          }
        }
      }

      if (!licStatus.allowUpdates) {
        return {
          'has_update': false,
          'update_allowed': false,
          'current_version': currentAppVersion,
          'current_build': currentBuildNumber,
          'blocked_reason':
              'Online software updates are disabled on your current license plan. Please contact vendor to enable updates or renew.',
        };
      }

      final latestVersion = (manifest['version'] ?? '').toString().trim();
      final latestBuild = int.tryParse((manifest['build'] ?? '').toString());
      final hasUpdate = latestVersion.isNotEmpty &&
          isNewerVersion(latestVersion, remoteBuild: latestBuild);

      return {
        'has_update': hasUpdate,
        'update_allowed': true,
        'current_version': currentAppVersion,
        'current_build': currentBuildNumber,
        'latest_version':
            latestVersion.isNotEmpty ? latestVersion : currentAppVersion,
        'latest_build': latestBuild,
        'release_date': (manifest['release_date'] ?? '').toString(),
        'release_notes': (manifest['release_notes'] ?? '').toString(),
        'download_url': (manifest['download_url'] ?? '').toString().trim(),
        'sha256': (manifest['sha256'] ?? '').toString().trim().toLowerCase(),
        'download_size_mb': manifest['download_size_mb'] ?? 0,
      };
    } catch (e) {
      return {
        'has_update': false,
        'update_allowed': true,
        'error': 'Unable to check updates: $e',
        'current_version': currentAppVersion,
        'current_build': currentBuildNumber,
      };
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Downloads verified installer `.exe`, enforces SHA-256 checksum, and creates a mandatory encrypted DB backup first.
  Future<Map<String, dynamic>> downloadAndPrepareSafeUpdate({
    required Map<String, dynamic> updateInfo,
    required BusinessSettings settings,
    http.Client? httpClient,
    Directory? backupDirOverride,
    Directory? stagingDirOverride,
    String? dbPathOverride,
  }) async {
    final licStatus = await QulopService.checkCurrentQulop(settings);
    if (!licStatus.isValid || !licStatus.allowUpdates) {
      return {
        'success': false,
        'error':
            'Update blocked: Active update-eligible software license required.',
      };
    }

    final downloadUrl = (updateInfo['download_url'] ?? '').toString().trim();
    final expectedSha256 =
        (updateInfo['sha256'] ?? '').toString().trim().toLowerCase();
    final latestVersion =
        (updateInfo['latest_version'] ?? 'latest').toString().trim();

    final uri = Uri.tryParse(downloadUrl);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        !_isSecureUpdateUri(uri)) {
      return {
        'success': false,
        'error':
            'Invalid or insecure download_url in manifest (HTTPS required).',
      };
    }

    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedSha256)) {
      return {
        'success': false,
        'error':
            'SHA-256 verification failed! Manifest is missing a valid 64-character SHA-256 digest. Update aborted.',
      };
    }

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final resp = await client.get(uri).timeout(const Duration(minutes: 5));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return {
          'success': false,
          'error': 'Failed downloading update (HTTP ${resp.statusCode}).',
        };
      }

      final bytes = resp.bodyBytes;
      if (bytes.length < 2 || bytes[0] != 0x4D || bytes[1] != 0x5A) {
        return {
          'success': false,
          'error':
              'Downloaded file is not a valid Windows executable (missing MZ header). Update aborted safely.',
        };
      }

      final actualSha256 = sha256.convert(bytes).toString().toLowerCase();
      if (actualSha256 != expectedSha256) {
        return {
          'success': false,
          'error':
              'SHA-256 verification failed! Downloaded installer may be corrupted or tampered. Update aborted.',
        };
      }

      // Mandatory encrypted pre-update database backup BEFORE launching any installer
      final backupFile = await createBackup(
        customNote: 'pre_update_v$latestVersion',
        targetDir: backupDirOverride,
        dbPathOverride: dbPathOverride,
      );
      await enforceBackupRetention(
        keepCount: settings.backupRetentionCount > 0
            ? settings.backupRetentionCount
            : 10,
        targetDir: backupDirOverride,
      );

      final stagingDir = stagingDirOverride ??
          Directory(path.join(_getBaseDir(), 'SmartPOS', 'updates'));
      if (!stagingDir.existsSync()) {
        stagingDir.createSync(recursive: true);
      }
      final safeVer = latestVersion.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final installerFile = File(
        path.join(stagingDir.path, 'SmartPOS_Update_v$safeVer.exe'),
      );
      await installerFile.writeAsBytes(bytes, flush: true);

      return {
        'success': true,
        'installer_path': installerFile.path,
        'backup_path': backupFile.path,
        'sha256': actualSha256,
        'version': latestVersion,
      };
    } catch (e) {
      return {'success': false, 'error': 'Update download failed: $e'};
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Safely checkpoints SQLite WAL, stops embedded MySQL, and executes Inno Setup upgrade without touching database.
  Future<void> launchPreparedInstallerSafely(
    String installerPath, {
    bool exitApp = true,
  }) async {
    final openDb = DatabaseService.instanceOrNull;
    if (openDb != null && openDb.db.isOpen) {
      await openDb.checkpointWal();
      if (openDb.dbFilePath != null) {
        await DatabaseService.closeOpenInstanceIfPathMatches(
            openDb.dbFilePath!);
      }
    }
    if (EmbeddedDatabaseService.isRunning.value) {
      await EmbeddedDatabaseService.stopServer(
          port: EmbeddedDatabaseService.activePort);
    }
    await Process.start(
      installerPath,
      const [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
        '/MERGETASKS=!cleaninstall',
      ],
      mode: ProcessStartMode.detached,
    );
    if (exitApp) {
      exit(0);
    }
  }

  static String _sanitizeArchiveRelativePath(String rawName) {
    final normalized = rawName.replaceAll('\\', '/').trim();
    if (normalized.isEmpty) return '';
    if (normalized.startsWith('/') ||
        RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
      throw FormatException('Unsafe absolute path in update archive: $rawName');
    }
    final segments = normalized.split('/');
    if (segments.any((seg) => seg == '..')) {
      throw FormatException(
          'Path traversal detected in update archive: $rawName');
    }
    return segments.where((seg) => seg.isNotEmpty && seg != '.').join('/');
  }

  static bool _shouldSkipUpdatePayloadEntry(String relPath) {
    final lower = relPath.toLowerCase();
    if (lower.isEmpty || lower == 'smartpos_update.json') return true;
    if (lower.endsWith('.db') ||
        lower.endsWith('.db-wal') ||
        lower.endsWith('.db-shm') ||
        lower.endsWith('.sqlite') ||
        lower.endsWith('.sqlite3')) {
      return true;
    }
    if (lower.startsWith('backups/') ||
        lower.startsWith('logs/') ||
        lower.startsWith('smartposdata/')) {
      return true;
    }
    return false;
  }

  /// Creates a ZIP backup of the current application runtime binaries (`*.exe`,
  /// `*.dll`, `data/`) so a failed in-place update can always roll back cleanly
  /// without ever touching user databases or media.
  Future<File?> createAppDirectoryBackupZip({
    Directory? appDirOverride,
    Directory? targetDir,
    String customNote = 'pre_update',
  }) async {
    final resolvedDir =
        appDirOverride ?? File(Platform.resolvedExecutable).parent;
    if (!resolvedDir.existsSync()) return null;

    final exeCandidates = ['SmartPOS.exe', 'desktop_starter.exe'];
    final hasAppBinary = exeCandidates.any(
            (name) => File(path.join(resolvedDir.path, name)).existsSync()) ||
        Directory(path.join(resolvedDir.path, 'data')).existsSync();
    if (!hasAppBinary) return null;

    final backupDir = targetDir ?? await getBackupDirectory();
    if (!backupDir.existsSync()) {
      backupDir.createSync(recursive: true);
    }

    final archive = Archive();
    int added = 0;

    void addRuntimeDir(Directory dir, String prefix) {
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final rel = path.relative(entity.path, from: resolvedDir.path);
        final norm = rel.replaceAll('\\', '/');
        if (_shouldSkipUpdatePayloadEntry(norm)) continue;
        final bytes = entity.readAsBytesSync();
        archive.addFile(ArchiveFile.bytes(norm, bytes));
        added++;
      }
    }

    for (final entity in resolvedDir.listSync(followLinks: false)) {
      if (entity is File) {
        final name = path.basename(entity.path);
        final lower = name.toLowerCase();
        if (lower.endsWith('.exe') ||
            lower.endsWith('.dll') ||
            lower.endsWith('.bat') ||
            lower.endsWith('.json')) {
          archive.addFile(ArchiveFile.bytes(name, entity.readAsBytesSync()));
          added++;
        }
      } else if (entity is Directory) {
        final folder = path.basename(entity.path).toLowerCase();
        if (folder == 'data') {
          addRuntimeDir(entity, 'data');
        }
      }
    }

    if (added == 0) return null;

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final safeNote = customNote.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final outFile = File(
      path.join(backupDir.path, 'smartpos_app_files_${safeNote}_$stamp.zip'),
    );
    final zipBytes = ZipEncoder().encodeBytes(archive);
    await outFile.writeAsBytes(zipBytes, flush: true);
    return outFile;
  }

  /// Offline Package Verification, Mandatory Pre-Update DB + Files Backup,
  /// and Zero-Installer Portable Patch Staging/Application (`.zip` / `.spup`)
  /// or Safe Installer Launch (`.exe`).
  Future<Map<String, dynamic>> applyOfflineUpdatePackage(
    String packagePath, {
    bool launchExe = false,
    bool launchUpdater = false,
    String? expectedSha256,
    Directory? targetAppDirOverride,
    Directory? backupDirOverride,
    Directory? stagingDirOverride,
    String? dbPathOverride,
    Directory? productImagesDirOverride,
  }) async {
    final file = File(packagePath);
    if (!file.existsSync()) {
      return {
        'success': false,
        'error': 'Update package file not found at $packagePath',
      };
    }

    final cleanSha = (expectedSha256 ?? '').trim().toLowerCase();
    if (cleanSha.isNotEmpty) {
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(cleanSha)) {
        return {
          'success': false,
          'error':
              'SHA-256 verification failed: expected checksum must be a 64-character hex digest.',
        };
      }
      final pkgBytes = await file.readAsBytes();
      final actualSha = sha256.convert(pkgBytes).toString().toLowerCase();
      if (actualSha != cleanSha) {
        return {
          'success': false,
          'error':
              'SHA-256 verification failed! Offline update package digest mismatch ($actualSha != $cleanSha).',
        };
      }
    }

    final lowerPath = packagePath.toLowerCase();
    if (lowerPath.endsWith('.zip') || lowerPath.endsWith('.spup')) {
      return _applyOfflineZipUpdatePackage(
        file,
        launchUpdater: launchUpdater,
        targetAppDirOverride: targetAppDirOverride,
        backupDirOverride: backupDirOverride,
        stagingDirOverride: stagingDirOverride,
        dbPathOverride: dbPathOverride,
        productImagesDirOverride: productImagesDirOverride,
      );
    }

    // Create encrypted pre-update backup first so database is always recoverable
    final backup = await createBackup(
      customNote: 'pre_offline_update',
      targetDir: backupDirOverride,
      dbPathOverride: dbPathOverride,
    );

    if (lowerPath.endsWith('.exe')) {
      final bytes = await file
          .openRead(0, 2)
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
      if (bytes.length < 2 || bytes[0] != 0x4D || bytes[1] != 0x5A) {
        return {
          'success': false,
          'error': 'Selected .exe file is not a valid Windows installer.',
        };
      }
      if (launchExe) {
        await launchPreparedInstallerSafely(file.path);
      }
      return {
        'success': true,
        'launched_installer': launchExe,
        'backup_path': backup.path,
        'message':
            'Encrypted pre-update backup saved at ${backup.path}. Ready to upgrade without touching database.',
      };
    }

    final db = dbPathOverride != null
        ? await DatabaseService.initialize(customPath: dbPathOverride)
        : await DatabaseService.initialize();
    await db.ensureSchemaMigration();

    return {
      'success': true,
      'backup_path': backup.path,
      'message':
          'Pre-update backup saved at ${backup.path} and database schema migrated safely without data loss!',
      'migrated_tables': [
        'business_settings',
        'payment_transactions',
        'product_serials_batches',
        'product_bundles',
        'audit_logs',
        'sync_queue',
      ],
    };
  }

  Future<Map<String, dynamic>> _applyOfflineZipUpdatePackage(
    File zipFile, {
    required bool launchUpdater,
    Directory? targetAppDirOverride,
    Directory? backupDirOverride,
    Directory? stagingDirOverride,
    String? dbPathOverride,
    Directory? productImagesDirOverride,
  }) async {
    late final Archive archive;
    try {
      final rawBytes = await zipFile.readAsBytes();
      archive = ZipDecoder().decodeBytes(rawBytes);
    } catch (e) {
      return {
        'success': false,
        'error': 'Failed to read update ZIP archive: $e',
      };
    }

    final sanitizedEntries = <({String relPath, ArchiveFile file})>[];
    final nonEmptyRoots = <String>{};
    try {
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final clean = _sanitizeArchiveRelativePath(entry.name);
        if (clean.isEmpty) continue;
        final firstSeg = clean.split('/').first;
        nonEmptyRoots.add(firstSeg);
        sanitizedEntries.add((relPath: clean, file: entry));
      }
    } on FormatException catch (e) {
      return {
        'success': false,
        'error': e.message,
      };
    }

    if (sanitizedEntries.isEmpty) {
      return {
        'success': false,
        'error': 'Selected update archive is empty.',
      };
    }

    // Strip optional single top-level wrapper directory (e.g. SmartPOS_v1.3.2/)
    String? commonRootPrefix;
    if (nonEmptyRoots.length == 1) {
      final onlyRoot = nonEmptyRoots.first.toLowerCase();
      if (onlyRoot != 'data' &&
          onlyRoot != 'engine' &&
          !onlyRoot.endsWith('.exe') &&
          sanitizedEntries.every((e) => e.relPath.contains('/'))) {
        commonRootPrefix = '${nonEmptyRoots.first}/';
      }
    }

    final normalizedEntries = <({String relPath, ArchiveFile file})>[];
    String targetVersion = 'package';
    bool hasMainExe = false;
    bool hasFlutterAssets = false;

    for (final item in sanitizedEntries) {
      var rel = item.relPath;
      if (commonRootPrefix != null && rel.startsWith(commonRootPrefix)) {
        rel = rel.substring(commonRootPrefix.length);
      }
      if (rel.isEmpty) continue;
      final lowerRel = rel.toLowerCase();
      if (lowerRel == 'smartpos_update.json') {
        try {
          final meta = jsonDecode(utf8.decode(item.file.content as List<int>));
          if (meta is Map && meta['version'] != null) {
            targetVersion = meta['version'].toString().trim();
          }
        } catch (_) {}
      }
      if (lowerRel == 'smartpos.exe' || lowerRel == 'desktop_starter.exe') {
        rel = 'SmartPOS.exe';
        hasMainExe = true;
      }
      if (lowerRel.startsWith('data/flutter_assets/')) {
        hasFlutterAssets = true;
      }
      normalizedEntries.add((relPath: rel, file: item.file));
    }

    if (!hasMainExe || !hasFlutterAssets) {
      return {
        'success': false,
        'error':
            'Invalid update package: ZIP must contain SmartPOS.exe and data/flutter_assets/. No changes were made.',
      };
    }

    // MANDATORY SAFETY STEP: Back up BOTH Database+Media AND current App Files BEFORE staging/swapping
    final safeVerNote =
        targetVersion.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final fullDbAndMediaBackup = await createFullBackupWithImages(
      customNote: 'pre_update_v$safeVerNote',
      targetDir: backupDirOverride,
      dbPathOverride: dbPathOverride,
      productImagesDirOverride: productImagesDirOverride,
    );
    if (!fullDbAndMediaBackup.existsSync() ||
        fullDbAndMediaBackup.lengthSync() <= 0) {
      return {
        'success': false,
        'error':
            'Pre-update database/media backup failed; update aborted safely.',
      };
    }

    final resolvedAppDir =
        targetAppDirOverride ?? File(Platform.resolvedExecutable).parent;
    final appBackupZip = await createAppDirectoryBackupZip(
      appDirOverride: resolvedAppDir,
      targetDir: backupDirOverride,
      customNote: 'v$safeVerNote',
    );

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final stagingRoot = stagingDirOverride ??
        Directory(path.join(_getBaseDir(), 'SmartPOS', 'updates'));
    final stagedPatchDir =
        Directory(path.join(stagingRoot.path, 'patch_$stamp'));
    await stagedPatchDir.create(recursive: true);

    int extractedCount = 0;
    for (final item in normalizedEntries) {
      if (_shouldSkipUpdatePayloadEntry(item.relPath)) continue;
      final outPath = path.join(stagedPatchDir.path, item.relPath);
      final outFile = File(outPath);
      await outFile.parent.create(recursive: true);
      await outFile.writeAsBytes(item.file.content as List<int>, flush: true);
      extractedCount++;
    }

    // Write detached zero-installer atomic swap + rollback PowerShell script
    final rollbackDir =
        Directory(path.join(stagingRoot.path, 'rollback_$stamp'));
    final scriptFile =
        File(path.join(stagingRoot.path, 'apply_update_$stamp.ps1'));
    String psEscape(String v) => v.replaceAll("'", "''");
    final scriptContent = '''
\$ErrorActionPreference = "Stop"
\$TargetPid = $pid
\$AppDir = '${psEscape(resolvedAppDir.path)}'
\$StagedDir = '${psEscape(stagedPatchDir.path)}'
\$RollbackDir = '${psEscape(rollbackDir.path)}'

# 1. Wait cleanly for running SmartPOS.exe PID to close (up to 30 seconds)
for (\$i = 0; \$i -lt 60; \$i++) {
  if (-not (Get-Process -Id \$TargetPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 500
}

# 2. Snapshot replaceable runtime binaries for instant automatic rollback
New-Item -ItemType Directory -Path \$RollbackDir -Force | Out-Null
Get-ChildItem -Path \$AppDir -File -ErrorAction SilentlyContinue | Where-Object {
  \$_.Extension -in @('.exe', '.dll', '.bat', '.json')
} | ForEach-Object {
  Copy-Item \$_.FullName (Join-Path \$RollbackDir \$_.Name) -Force
}
if (Test-Path (Join-Path \$AppDir 'data')) {
  Copy-Item (Join-Path \$AppDir 'data') (Join-Path \$RollbackDir 'data') -Recurse -Force
}

# 3. Copy staged update files without ever touching user database/backups/logs
try {
  Get-ChildItem -Path \$StagedDir -Recurse -File | ForEach-Object {
    \$rel = \$_.FullName.Substring(\$StagedDir.Length).TrimStart('\\', '/')
    \$dest = Join-Path \$AppDir \$rel
    \$destParent = Split-Path -Path \$dest -Parent
    if (-not (Test-Path \$destParent)) {
      New-Item -ItemType Directory -Path \$destParent -Force | Out-Null
    }
    Copy-Item -Path \$_.FullName -Destination \$dest -Force
  }
} catch {
  # Automatic rollback on any copy failure
  Get-ChildItem -Path \$RollbackDir -Recurse -File | ForEach-Object {
    \$rel = \$_.FullName.Substring(\$RollbackDir.Length).TrimStart('\\', '/')
    \$dest = Join-Path \$AppDir \$rel
    \$destParent = Split-Path -Path \$dest -Parent
    if (-not (Test-Path \$destParent)) {
      New-Item -ItemType Directory -Path \$destParent -Force | Out-Null
    }
    Copy-Item -Path \$_.FullName -Destination \$dest -Force
  }
  exit 1
}

# 4. Launch updated SmartPOS.exe (onOpen automatically runs DB migrations)
\$ExeToLaunch = Join-Path \$AppDir 'SmartPOS.exe'
if (Test-Path \$ExeToLaunch) {
  Start-Process -FilePath \$ExeToLaunch -WorkingDirectory \$AppDir
}
''';
    await scriptFile.writeAsString(scriptContent, flush: true);

    if (launchUpdater && Platform.isWindows) {
      final openDb = DatabaseService.instanceOrNull;
      if (openDb != null && openDb.db.isOpen) {
        await openDb.checkpointWal();
        if (openDb.dbFilePath != null) {
          await DatabaseService.closeOpenInstanceIfPathMatches(
              openDb.dbFilePath!);
        }
      }
      if (EmbeddedDatabaseService.isRunning.value) {
        await EmbeddedDatabaseService.stopServer(
            port: EmbeddedDatabaseService.activePort);
      }
      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          scriptFile.path,
        ],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }

    return {
      'success': true,
      'mode': 'portable_zip',
      'target_version': targetVersion,
      'backup_path': fullDbAndMediaBackup.path,
      'app_backup_path': appBackupZip?.path ?? '',
      'staged_dir': stagedPatchDir.path,
      'script_path': scriptFile.path,
      'file_count': extractedCount,
      'message':
          'Full backup saved (${fullDbAndMediaBackup.path}) & $extractedCount update files verified for v$targetVersion. Ready to swap without running installer.',
    };
  }
}
