import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/screens/settings/components/database_purge_tab.dart';
import 'package:desktop_starter/screens/settings/components/software_update_backup_tab.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/backup_update_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/qulop_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    BaseRepository.enforceStrictUnauthenticatedRbac = false;
    AuthService.resetSecurityStateForTest();
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    BackupUpdateService.availableUpdateNotifier.value = null;
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase3_');
  });

  tearDown(() async {
    BackupUpdateService.availableUpdateNotifier.value = null;
    try {
      final inst = DatabaseService.instanceOrNull;
      if (inst != null &&
          inst.db.isOpen &&
          inst.dbFilePath != null &&
          inst.dbFilePath!.startsWith(tempDir.path)) {
        await DatabaseService.closeOpenInstanceIfPathMatches(inst.dbFilePath!);
      }
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 3: Auto-Update, Backup & Database Engine UI', () {
    test(
        'loadUpdateFeedUrl defaults to webpixels.net and respects custom saved URL',
        () async {
      final service = BackupUpdateService.instance;
      final defaultUrl =
          await service.loadUpdateFeedUrl(baseDirOverride: tempDir);
      expect(defaultUrl, 'https://webpixels.net/updates/smartpos/version.json');

      await service.saveUpdateFeedUrl(
        'https://custom.example.com/version.json',
        baseDirOverride: tempDir,
      );
      final savedUrl =
          await service.loadUpdateFeedUrl(baseDirOverride: tempDir);
      expect(savedUrl, 'https://custom.example.com/version.json');
    });

    test(
        'checkForUpdatesInBackground populates availableUpdateNotifier for newer licensed releases and clears when up to date',
        () async {
      final mac = await QulopService.getDeviceMacAddress();
      final validKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Phase 3 Client',
        tierCode: 'YRL',
        allowUpdates: true,
      );
      final settings = BusinessSettings(
        businessName: 'Phase 3 Client',
        purchaseKey: validKey,
      );

      final newerClient = MockClient((_) async => http.Response(
            jsonEncode({
              'version': '9.9.9',
              'build': 999,
              'download_url':
                  'https://webpixels.net/updates/smartpos/setup.exe',
              'sha256': 'a' * 64,
              'release_notes': 'Phase 3 upgrade',
            }),
            200,
          ));

      final found =
          await BackupUpdateService.instance.checkForUpdatesInBackground(
        settings: settings,
        feedUrlOverride: BackupUpdateService.defaultUpdateFeedUrl,
        httpClient: newerClient,
        baseDirOverride: tempDir,
        allowInTest: true,
      );
      expect(found, isNotNull);
      expect(
          BackupUpdateService.availableUpdateNotifier.value?['latest_version'],
          '9.9.9');

      final currentClient = MockClient((_) async => http.Response(
            jsonEncode({
              'version': BackupUpdateService.currentAppVersion,
              'build': BackupUpdateService.currentBuildNumber,
              'download_url':
                  'https://webpixels.net/updates/smartpos/setup.exe',
              'sha256': 'a' * 64,
            }),
            200,
          ));
      final cleared =
          await BackupUpdateService.instance.checkForUpdatesInBackground(
        settings: settings,
        feedUrlOverride: BackupUpdateService.defaultUpdateFeedUrl,
        httpClient: currentClient,
        baseDirOverride: tempDir,
        allowInTest: true,
      );
      expect(cleared, isNull);
      expect(BackupUpdateService.availableUpdateNotifier.value, isNull);
    });

    test(
        'applyOfflineUpdatePackage validates optional expectedSha256 before restoring',
        () async {
      final dbPath = p.join(tempDir.path, 'offline_sha.db');
      await DatabaseService.initialize(customPath: dbPath);

      final fakePkg = File(p.join(tempDir.path, 'patch.pkg'));
      final bytes = utf8.encode('Offline SmartPOS upgrade payload bytes');
      await fakePkg.writeAsBytes(bytes, flush: true);
      final actualHash = sha256.convert(bytes).toString();

      final badRes =
          await BackupUpdateService.instance.applyOfflineUpdatePackage(
        fakePkg.path,
        expectedSha256: 'f' * 64,
        backupDirOverride: Directory(p.join(tempDir.path, 'bak_bad')),
        dbPathOverride: dbPath,
      );
      expect(badRes['success'], isFalse);
      expect(badRes['error'], contains('SHA-256'));

      final okRes =
          await BackupUpdateService.instance.applyOfflineUpdatePackage(
        fakePkg.path,
        expectedSha256: actualHash,
        backupDirOverride: Directory(p.join(tempDir.path, 'bak_ok')),
        dbPathOverride: dbPath,
      );
      expect(okRes['success'], isTrue);
    });

    testWidgets(
        'DatabasePurgeTab shows Coming Soon (Phase 7) on PostgreSQL Server card',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DatabasePurgeTab(
                settings: BusinessSettings(),
                onSettingsUpdated: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('PostgreSQL Server'), findsOneWidget);
      expect(find.text('Coming Soon (Phase 7)'), findsOneWidget);
      expect(find.text('Port 5432 • Coming Soon (Phase 7)'), findsOneWidget);
    });

    testWidgets(
        'SoftwareUpdateBackupTab loads default webpixels.net feed and formats Backup Now dialog for MySQL',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mysqlSettings = BusinessSettings(
        primaryDbType: 'mysql',
        dbHost: '127.0.0.1',
        dbPort: 3307,
        dbName: 'smartpos',
        dbUser: 'root',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SoftwareUpdateBackupTab(
                settings: mysqlSettings,
                onSettingsUpdated: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('https://webpixels.net/updates/smartpos/version.json'),
          findsAtLeastNWidgets(1));

      await tester.tap(find.text('Backup Now'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      expect(
          find.text('Export MySQL Database SQL Dump (.sql)'), findsOneWidget);
      expect(find.text('Create MySQL Dump (.sql)'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
