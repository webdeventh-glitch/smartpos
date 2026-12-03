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

    test(
        'Custom backup folder & full ZIP backup/restore with product images and store logo',
        () async {
      // 1. Set custom backup folder in BusinessSettings
      final customBackupDir =
          Directory(p.join(tempDir.path, 'USB_Drive_Backups'));
      final curSettings = await db.getBusinessSettings();
      final srcLogoDir = Directory(p.join(tempDir.path, 'src_logos'))
        ..createSync(recursive: true);
      final srcLogoFile = File(p.join(srcLogoDir.path, 'store_logo.png'));
      final logoBytes = List<int>.generate(64, (i) => (i * 3) & 0xff);
      await srcLogoFile.writeAsBytes(logoBytes, flush: true);

      await db.updateBusinessSettings(
        curSettings.copyWith(
          businessName: 'Backup QA Store',
          customBackupDir: customBackupDir.path,
          logoPath: srcLogoFile.path,
        ),
      );

      final resolvedDir =
          await BackupUpdateService.instance.getBackupDirectory();
      expect(p.equals(resolvedDir.path, customBackupDir.path), isTrue);

      // 2. Create a product with an image in source product_images folder
      final srcImgDir = Directory(p.join(tempDir.path, 'src_product_images'))
        ..createSync(recursive: true);
      final srcProdImg = File(p.join(srcImgDir.path, 'solar_panel_450w.jpg'));
      final prodImgBytes = List<int>.generate(128, (i) => (255 - i) & 0xff);
      await srcProdImg.writeAsBytes(prodImgBytes, flush: true);

      await db.addProduct(Product(
        name: 'Solar Panel 450W',
        sku: 'SOL-450',
        barcode: 'SOL450001',
        purchasePrice: 12000,
        sellingPrice: 15000,
        stockQuantity: 10,
        imagePath: srcProdImg.path,
      ));

      // 3. Create portable passphrase-protected Full ZIP Backup into custom folder
      final zipFile =
          await BackupUpdateService.instance.createFullBackupWithImages(
        passphrase: 'Portable#Zip2026!',
        productImagesDirOverride: srcImgDir,
      );
      expect(zipFile.existsSync(), isTrue);
      expect(zipFile.path.toLowerCase().endsWith('.zip'), isTrue);
      expect(p.isWithin(customBackupDir.path, zipFile.path), isTrue);

      final listed = await BackupUpdateService.instance.listBackups();
      expect(listed.any((f) => p.equals(f.path, zipFile.path)), isTrue);
      expect(
        await BackupUpdateService.instance.isBackupPassphraseRequired(zipFile),
        isTrue,
      );

      // 4. Delete product and wipe images to simulate disaster / fresh PC
      await db.db.delete('products', where: 'sku = ?', whereArgs: ['SOL-450']);
      await srcProdImg.delete();
      await srcLogoFile.delete();

      // Wrong passphrase must fail safely without breaking DB
      final wrongPassOk = await BackupUpdateService.instance.restoreFromBackup(
        zipFile.path,
        dbPathOverride: db.dbFilePath!,
        passphrase: 'WrongPassword!',
      );
      expect(wrongPassOk, isFalse);

      // 5. Restore to a new local product_images directory on "new PC"
      final restoredImgDir =
          Directory(p.join(tempDir.path, 'restored_product_images'));
      BusinessSettings? callbackSettings;
      final restoreOk = await BackupUpdateService.instance.restoreFromBackup(
        zipFile.path,
        dbPathOverride: db.dbFilePath!,
        passphrase: 'Portable#Zip2026!',
        productImagesDirOverride: restoredImgDir,
        onSettingsReloaded: (s) => callbackSettings = s,
      );
      expect(restoreOk, isTrue);
      db = DatabaseService.instance;

      // Verify restored DB record & remapped image path
      final restoredProducts = await db.getProducts();
      final restoredSolar =
          restoredProducts.firstWhere((prod) => prod.sku == 'SOL-450');
      expect(restoredSolar.name, 'Solar Panel 450W');
      expect(restoredSolar.imagePath, isNotNull);
      expect(
        p.dirname(restoredSolar.imagePath!),
        equals(restoredImgDir.path),
      );
      final restoredImgFile = File(restoredSolar.imagePath!);
      expect(restoredImgFile.existsSync(), isTrue);
      expect(await restoredImgFile.readAsBytes(), equals(prodImgBytes));

      // Verify restored store logo path & bytes
      expect(callbackSettings, isNotNull);
      final restoredLogoFile = File(callbackSettings!.logoPath);
      expect(restoredLogoFile.existsSync(), isTrue);
      expect(await restoredLogoFile.readAsBytes(), equals(logoBytes));
    });
  });
}
