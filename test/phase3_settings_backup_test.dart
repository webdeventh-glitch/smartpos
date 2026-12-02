import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/settings/components/receipt_settings_controller.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/backup_update_service.dart';
import 'package:desktop_starter/services/currency_rate_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;
  late DatabaseService db;

  setUpAll(() {
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() async {
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    AuthService.resetSecurityStateForTest();
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase3_');
    ThemeService.prefsFilePathOverride = p.join(tempDir.path, 'ui_prefs.json');
    ThemeService.setMode(ThemeMode.light);
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    ThemeService.prefsFilePathOverride = null;
    ThemeService.themeModeNotifier.value = ThemeMode.light;
    AuthService.currentUserNotifier.value = null;
    if (db.db.isOpen) {
      await db.db.close();
    }
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Phase 3: Settings Persistence, Backup/Restore & Installer', () {
    test('ThemeService persists Dark/Light mode and reloads on startup', () {
      ThemeService.setMode(ThemeMode.dark);
      expect(ThemeService.isDark, isTrue);

      // Simulate cold restart by resetting notifier in-memory then calling loadSavedTheme()
      ThemeService.themeModeNotifier.value = ThemeMode.light;
      expect(ThemeService.isDark, isFalse);

      ThemeService.loadSavedTheme();
      expect(ThemeService.isDark, isTrue);
    });

    test(
        'ReceiptSettingsController preserves totalInWordsLanguage, invoiceHeading, and empty strings on syncFrom',
        () {
      final initial = BusinessSettings(
        primaryLanguage: 'en',
        totalInWordsLanguage: 'ur',
        invoiceHeading: 'CASH MEMO',
        receiptHeaderTagline: 'My Tagline',
      );
      final ctrl = ReceiptSettingsController(initial);
      expect(ctrl.totalInWordsLanguage, 'ur');
      expect(ctrl.invoiceHeadingCtrl.text, 'CASH MEMO');

      ctrl.syncFrom(initial.copyWith(
        totalInWordsLanguage: 'ar',
        invoiceHeading: 'PROFORMA INVOICE',
        receiptHeaderTagline: '',
        receiptHeaderNote: '',
        receiptReturnPolicy: '',
      ));
      expect(ctrl.totalInWordsLanguage, 'ar');
      expect(ctrl.invoiceHeadingCtrl.text, 'PROFORMA INVOICE');
      expect(ctrl.taglineCtrl.text, '');
      expect(ctrl.noteCtrl.text, '');
      expect(ctrl.returnPolicyCtrl.text, '');
      ctrl.dispose();
    });

    test('CurrencyRate.copyWith(clearCustomRate: true) clears custom rate', () {
      const rate = CurrencyRate(
        code: 'USD',
        symbol: '\$',
        name: 'US Dollar',
        country: 'United States',
        liveRate: 278.5,
        customRate: 282.0,
      );
      expect(rate.effectiveRate, 282.0);

      final cleared = rate.copyWith(clearCustomRate: true);
      expect(cleared.customRate, isNull);
      expect(cleared.effectiveRate, 278.5);
    });

    test(
        'BackupUpdateService aligns active DB path, checkpoints WAL, and cleans pre_restore.bak',
        () async {
      final activePath = BackupUpdateService.instance.getActiveDatabasePath();
      expect(p.equals(activePath, db.dbFilePath!), isTrue);

      final backupDir = Directory(p.join(tempDir.path, 'backups'));
      final preMig =
          await BackupUpdateService.instance.createPreMigrationBackupIfNeeded(
        dbPath: db.dbFilePath!,
        oldVersion: 25,
        newVersion: 26,
        targetDir: backupDir,
      );
      expect(preMig, isNotNull);
      expect(preMig!.existsSync(), isTrue);

      final ok = await BackupUpdateService.instance.restoreFromBackup(
        preMig.path,
        dbPathOverride: db.dbFilePath!,
      );
      expect(ok, isTrue);
      // pre_restore.bak must be cleaned up on successful restore
      expect(File('${db.dbFilePath!}.pre_restore.bak').existsSync(), isFalse);
      // Re-bind db reference for clean tearDown
      db = DatabaseService.instance;
    });

    test('Windows installer is consolidated and has no broken --setup shortcut',
        () {
      expect(
          File('windows/installer/smart_pos_setup.iss').existsSync(), isFalse);
      final iss = File('installer/smartpos_setup.iss').readAsStringSync();
      expect(iss, isNot(contains('--setup')));
      expect(iss, contains('Check: IsAdminInstallMode'));
      expect(iss, contains('SmartPOS_Enterprise_Setup_v{#MyAppVersion}'));
    });
  });
}
