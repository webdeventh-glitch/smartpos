import 'dart:convert';
import 'dart:io';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/navigation/app_routes.dart';
import 'package:desktop_starter/screens/dashboard/dashboard_screen.dart';
import 'package:desktop_starter/screens/main_shell.dart';
import 'package:desktop_starter/screens/settings/module_settings_screen.dart';
import 'package:desktop_starter/screens/setup/setup_wizard_screen.dart';
import 'package:desktop_starter/providers/providers.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/backup_update_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/lan_realtime_service.dart';
import 'package:desktop_starter/services/localization_service.dart';
import 'package:desktop_starter/services/qulop_service.dart';
import 'package:desktop_starter/services/urdu_font_service.dart';
import 'package:desktop_starter/services/urdu_keyboard_service.dart';
import 'package:desktop_starter/services/vendor_license_registry_service.dart';
import 'package:desktop_starter/utils/input_validators.dart';
import 'package:desktop_starter/widgets/record_contact_payment_dialog.dart';
import 'package:desktop_starter/widgets/smart_app_bar.dart';
import 'package:desktop_starter/widgets/smart_sidebar.dart';
import 'package:desktop_starter/widgets/status_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  tearDown(() {
    QulopService.qulopNotifier.value = null;
    QulopService.resetRemoteLocksForTest();
    QulopService.lockStoragePathOverride = null;
    BusinessSettings.licenseFeatureGate = null;
    BusinessSettings.licenseAllowsMultiLanguageProvider = null;
    BusinessSettings.licensedPrimaryLanguageProvider = null;
    AuthService.logout();
  });

  group('License-Driven Module, Currency, Language & Hybrid Enforcement', () {
    test(
        '1. Offline key with multi_currency, multi_language, hybrid, and expenses OFF enforces all restrictions',
        () async {
      final mac = await QulopService.getDeviceMacAddress();
      final restrictedKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Restricted Client',
        tierCode: 'YRL',
        accessMode: 'offline',
        packageTier: QulopService.pkgCustom,
        enabledFeatures: const [
          BusinessSettings.moduleReturns,
          BusinessSettings.modulePrintLabels,
          BusinessSettings.moduleReporting,
        ],
        primaryLanguage: 'ur',
      );

      final status = await QulopService.verifyQulopKey(restrictedKey);
      expect(status.isValid, isTrue);
      expect(status.allowsHybridSync, isFalse);
      expect(status.allowsMultiLanguage, isFalse);
      expect(status.lockedPrimaryLanguage, equals('ur'));
      expect(
          status.isFeatureLicensed(BusinessSettings.moduleExpenses), isFalse);
      expect(status.isFeatureLicensed(BusinessSettings.moduleMultiCurrency),
          isFalse);
      expect(status.isFeatureLicensed(BusinessSettings.moduleMultiLanguage),
          isFalse);
      expect(
          status.isFeatureLicensed(BusinessSettings.moduleCloudSync), isFalse);
      expect(status.isFeatureLicensed(BusinessSettings.moduleReturns), isTrue);

      final rawSettings = BusinessSettings(
        businessName: 'Restricted Client',
        businessType: 'general_store',
        isConfigured: true,
        purchaseKey: restrictedKey,
        multiCurrencyEnabled: true,
        primaryLanguage: 'en',
        enableSecondaryLanguage: true,
        secondaryLanguage: 'ur',
        syncMode: 'hybrid',
        deploymentMode: 'cloud_hybrid',
        enableTax: true,
        enabledModules: [
          BusinessSettings.moduleExpenses,
          BusinessSettings.moduleMultiCurrency,
          BusinessSettings.moduleMultiLanguage,
          BusinessSettings.moduleCloudSync,
          BusinessSettings.moduleReturns,
          BusinessSettings.moduleReporting,
        ].join(','),
      );

      await QulopService.checkCurrentQulop(rawSettings);
      final enforced = QulopService.applyLicenseToSettings(rawSettings, status);

      expect(enforced.multiCurrencyEnabled, isFalse);
      expect(enforced.isMultiCurrencyActive, isFalse);
      expect(enforced.primaryLanguage, equals('ur'));
      expect(enforced.activePrimaryLanguage, equals('ur'));
      expect(enforced.enableSecondaryLanguage, isFalse);
      expect(enforced.isSecondaryLanguageAllowed, isFalse);
      expect(enforced.hasEffectiveSecondaryLanguage, isFalse);
      expect(enforced.syncMode, equals('offline'));
      expect(enforced.deploymentMode, equals('offline_server'));
      expect(enforced.enableTax, isFalse);
      expect(
          enforced.isModuleEnabled(BusinessSettings.moduleExpenses), isFalse);
      expect(enforced.isModuleEnabled(BusinessSettings.moduleMultiCurrency),
          isFalse);
      expect(
          enforced.isModuleEnabled(BusinessSettings.moduleCloudSync), isFalse);
      expect(enforced.isModuleEnabled(BusinessSettings.moduleReturns), isTrue);

      final admin = User(
        id: 1,
        name: 'Owner',
        username: 'owner',
        password: 'x',
        role: 'superadmin',
      );
      expect(
          RoutePermissions.canAccess(admin, AppRoute.expenses,
              settings: enforced),
          isFalse);
      expect(
          RoutePermissions.canAccess(admin, AppRoute.cloudSync,
              settings: enforced),
          isFalse);
      expect(
          RoutePermissions.canAccess(admin, AppRoute.salesReturn,
              settings: enforced),
          isTrue);
    });

    test(
        '2. Single-language English license blocks secondary language even when primary is en',
        () async {
      final mac = await QulopService.getDeviceMacAddress();
      final englishOnlyKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'English Only Store',
        tierCode: 'YRL',
        accessMode: 'offline',
        packageTier: QulopService.pkgCustom,
        enabledFeatures: const [BusinessSettings.moduleExpenses],
        primaryLanguage: 'en',
      );

      final settings = BusinessSettings(
        businessName: 'English Only Store',
        isConfigured: true,
        purchaseKey: englishOnlyKey,
        primaryLanguage: 'en',
        enableSecondaryLanguage: true,
        secondaryLanguage: 'ur',
      );

      final status = await QulopService.checkCurrentQulop(settings);
      final enforced = QulopService.applyLicenseToSettings(settings, status);

      expect(status.allowsMultiLanguage, isFalse);
      expect(status.lockedPrimaryLanguage, equals('en'));
      expect(enforced.isSecondaryLanguageAllowed, isFalse);
      expect(enforced.hasEffectiveSecondaryLanguage, isFalse);
      expect(PosLocalization.tr('Customer', settings: enforced),
          equals('Customer'));
    });

    testWidgets(
        '3. SetupWizardScreen hides disabled license modules, language selector, and hybrid mode',
        (tester) async {
      await tester.runAsync(() async {
        await DatabaseService.initialize(customPath: inMemoryDatabasePath);
      });

      final hwid = await QulopService.getHardwareId();
      final restrictedKey = QulopService.generateHardwareBoundKey(
        clientName: 'Wizard Test Store',
        hardwareId: hwid,
        tierCode: 'YRL',
        accessMode: 'offline',
        packageTier: QulopService.pkgCustom,
        enabledFeatures: const [
          BusinessSettings.moduleReturns,
          BusinessSettings.moduleReporting,
        ],
        primaryLanguage: 'ur',
      );

      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: SetupWizardScreen(
            settings: BusinessSettings(purchaseKey: restrictedKey),
            onSetupComplete: (_) {},
          ),
        ),
      );

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      // Advance from Step 1 to Step 2 (button text is already translated to licensed Urdu!)
      final nextBtnLabel = PosLocalization.tr(
        'Continue to Next Step',
        primaryOverride: 'ur',
        enableSecondaryOverride: false,
      );
      final nextBtn = find.text(nextBtnLabel);
      expect(nextBtn, findsOneWidget);
      await tester.ensureVisible(nextBtn);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      // Step 2: Disabled modules must NOT appear, language must be locked to Urdu
      expect(find.text('Expenses Tracker'), findsNothing);
      expect(find.text('Multi-Currency FX'), findsNothing);
      expect(find.text('Multi-Language & Bilingual UI'), findsNothing);
      expect(find.text('Cloud Hybrid Sync'), findsNothing);
      expect(find.text('Enable Secondary Language (Optional)'), findsNothing);
      expect(find.textContaining('Single-language license'), findsOneWidget);
      expect(find.textContaining('Urdu'), findsWidgets);
      expect(find.text('Sales & Purchase Returns'), findsOneWidget);

      // Advance from Step 2 to Step 3
      final nextBtn2 = find.text(nextBtnLabel);
      await tester.ensureVisible(nextBtn2);
      await tester.tap(nextBtn2);
      await tester.pumpAndSettle();

      // Step 3: Hybrid / Cloud mode must NOT appear
      expect(find.text('Mode 1: Offline Primary Server'), findsOneWidget);
      expect(find.textContaining('Hybrid'), findsNothing);
    });

    testWidgets(
        '4. DashboardScreen and SmartAppBar hide Expenses, Returns, and Cloud Sync when disabled by license',
        (tester) async {
      await tester.runAsync(() async {
        await DatabaseService.initialize(customPath: inMemoryDatabasePath);
      });

      final mac = await QulopService.getDeviceMacAddress();
      final restrictedKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Minimal Mart',
        tierCode: 'YRL',
        accessMode: 'offline',
        packageTier: QulopService.pkgCustom,
        enabledFeatures: const [BusinessSettings.moduleReporting],
        primaryLanguage: 'en',
      );

      final admin = User(
        id: 1,
        name: 'Admin User',
        username: 'admin',
        password: 'x',
        role: 'superadmin',
      );
      AuthService.switchUser(admin);

      final rawSettings = BusinessSettings(
        businessName: 'Minimal Mart',
        businessType: 'general_store',
        isConfigured: true,
        purchaseKey: restrictedKey,
        enabledModules: BusinessSettings.moduleReporting,
      );
      final status = await QulopService.checkCurrentQulop(rawSettings);
      final settings = QulopService.applyLicenseToSettings(rawSettings, status);

      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              appBar: SmartAppBar(
                onOpenPos: () {},
                onOpenRegisterDetails: () {},
                onToggleSidebar: () {},
                settings: settings,
              ),
              body: DashboardScreen(
                settings: settings,
                onNavigateToPos: () {},
                onNavigateToRoute: (_) {},
              ),
            ),
          ),
        ),
      );

      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      expect(find.text('Expense'), findsNothing);
      expect(find.text('Total Sell Return'), findsNothing);
      expect(find.text('Total Purchase Return'), findsNothing);
      expect(find.text('Sales Orders'), findsNothing);
      expect(find.text('Offline'), findsNothing);
      expect(find.text('Total Sales'), findsNothing);
      expect(find.text('Net'), findsNothing);
      expect(find.text('Total purchase'), findsNothing);
      expect(find.text('Total Customers'), findsOneWidget);
      expect(find.text('Total Products'), findsOneWidget);
    });

    test(
        '5. Renewing/upgrading from a restricted license to Full-Featured unlocks newly purchased modules cleanly',
        () async {
      final db = await DatabaseService.initialize(
        customPath: inMemoryDatabasePath,
      );
      final mac = await QulopService.getDeviceMacAddress();

      final starterKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Upgrade Client',
        tierCode: 'QTR',
        businessType: 'general_store',
        accessMode: 'offline',
        packageTier: QulopService.pkgCustom,
        enabledFeatures: const [BusinessSettings.moduleReturns],
        primaryLanguage: 'ur',
      );

      final existing = await db.getBusinessSettings();
      await db.updateBusinessSettings(
        existing.copyWith(
          businessName: 'Upgrade Client',
          businessType: 'general_store',
          isConfigured: false,
        ),
      );

      await db.activateSoftwareLicense(purchaseKey: starterKey);
      var current = await db.getBusinessSettings();
      await QulopService.checkCurrentQulop(current);
      expect(current.businessName, equals('Upgrade Client'));
      expect(current.multiCurrencyEnabled, isFalse);
      expect(current.primaryLanguage, equals('ur'));
      expect(current.syncMode, equals('offline'));
      expect(current.isModuleEnabled(BusinessSettings.moduleExpenses), isFalse);
      expect(
          current.isModuleEnabled(BusinessSettings.moduleCloudSync), isFalse);

      // Client later purchases a Full-Featured Hybrid renewed license
      final fullFeaturedKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Upgrade Client',
        tierCode: 'YRL',
        businessType: 'general_store',
        accessMode: 'hybrid',
        packageTier: QulopService.pkgEnterprise,
        enabledFeatures: const ['*'],
      );

      await db.activateSoftwareLicense(purchaseKey: fullFeaturedKey);
      current = await db.getBusinessSettings();
      final upgradedStatus = await QulopService.checkCurrentQulop(current);

      expect(upgradedStatus.isValid, isTrue);
      expect(upgradedStatus.isFullFeatured, isTrue);
      expect(upgradedStatus.allowsHybridSync, isTrue);
      expect(upgradedStatus.allowsMultiLanguage, isTrue);
      expect(current.businessName, equals('Upgrade Client'));
      expect(current.multiCurrencyEnabled, isTrue);
      expect(current.isMultiCurrencyActive, isTrue);
      expect(current.isModuleEnabled(BusinessSettings.moduleExpenses), isTrue);
      expect(current.isModuleEnabled(BusinessSettings.moduleCloudSync), isTrue);
      expect(current.isModuleEnabled(BusinessSettings.moduleMultiLanguage),
          isTrue);
    });

    test(
        '6. Vendor SQLite registry tracks renewal count, per-renewal license numbers, features, company details, and revocations',
        () async {
      final tmpDir =
          await Directory.systemTemp.createTemp('vendor_sqlite_ledger_');
      try {
        final registry = VendorLicenseRegistryService(
          registryFileOverride:
              File(p.join(tmpDir.path, 'vendor_licenses.json')),
          configFileOverride:
              File(p.join(tmpDir.path, 'vendor_sync_config.json')),
          dbFileOverride: File(p.join(tmpDir.path, 'vendor_registry.db')),
        );
        final mac = await QulopService.getDeviceMacAddress();

        final licNo0 = VendorLicenseRegistryService.nextLicenseNumber(
          existingRecords: const [],
          now: DateTime(2026, 12, 4),
        );
        expect(licNo0, equals('LIC-20261204-0001'));

        final key0 = QulopService.generatePurchaseKey(
          clientName: 'Al-Noor Traders',
          macAddress: mac,
          tierCode: 'QTR',
          licenseNumber: licNo0,
          systemRole: 'primary',
          packageTier: QulopService.pkgCustom,
          enabledFeatures: const [BusinessSettings.moduleLanMultiPc],
        );

        final issueRes = await registry.issueOrRenewLicense(
          accountId: 'acc_1',
          licenseNumber: licNo0,
          clientName: 'Al-Noor Traders',
          businessType: 'wholesale',
          accessMode: 'offline',
          packageTier: QulopService.pkgCustom,
          enabledFeatures: const [BusinessSettings.moduleLanMultiPc],
          primaryLanguage: 'en',
          contactInfo: '+92 300 1234567',
          companyEmail: 'sales@alnoor.pk',
          companyAddress: 'Shah Alam Market, Lahore',
          systemRole: 'primary',
          machineId: mac,
          tierCode: 'QTR',
          tierLabel: 'Quarterly (3 Months)',
          generatedAt: '2026-12-04',
          nextRenewalDate: '2027-03-04',
          allowUpdates: true,
          licenseKey: key0,
        );
        expect(issueRes.record.renewalCount, equals(0));
        expect(issueRes.record.renewals.length, equals(1));

        // Renewal #1 (upgrade to Yearly + add Expenses & Returns)
        final licNo1 = VendorLicenseRegistryService.nextLicenseNumber(
          existingAccount: issueRes.record,
          existingRecords: issueRes.allRecords,
        );
        expect(licNo1, equals('LIC-20261204-0001-R1'));
        final renewRes1 = await registry.issueOrRenewLicense(
          existingAccount: issueRes.record,
          accountId: 'acc_1',
          licenseNumber: licNo1,
          clientName: 'Al-Noor Traders',
          businessType: 'wholesale',
          accessMode: 'offline',
          packageTier: QulopService.pkgCustom,
          enabledFeatures: const [
            BusinessSettings.moduleLanMultiPc,
            BusinessSettings.moduleExpenses,
            BusinessSettings.moduleReturns,
          ],
          primaryLanguage: 'en',
          contactInfo: '+92 300 1234567',
          companyEmail: 'sales@alnoor.pk',
          companyAddress: 'Shah Alam Market, Lahore',
          systemRole: 'primary',
          machineId: mac,
          tierCode: 'YRL',
          tierLabel: 'Yearly (12 Months)',
          generatedAt: '2027-03-04',
          nextRenewalDate: '2028-03-04',
          allowUpdates: true,
          licenseKey: 'QULOP-YRL-R1-$licNo1',
        );
        expect(renewRes1.record.renewalCount, equals(1));
        expect(renewRes1.record.renewals.length, equals(2));

        // Add paired Secondary Terminal linked to Primary license number
        await registry.issueOrRenewLicense(
          accountId: 'acc_sec_1',
          licenseNumber: 'LIC-20261204-0002',
          clientName: 'Al-Noor Traders (Counter 2)',
          businessType: 'wholesale',
          accessMode: 'offline',
          packageTier: QulopService.pkgEnterprise,
          enabledFeatures: const ['*'],
          primaryLanguage: 'en',
          contactInfo: '+92 300 1234567',
          systemRole: 'secondary',
          parentLicenseNumber: licNo1,
          machineId: 'ANY',
          tierCode: 'YRL',
          tierLabel: 'Yearly (12 Months)',
          generatedAt: '2027-03-05',
          nextRenewalDate: '2028-03-04',
          allowUpdates: true,
          licenseKey: 'QULOP-YRL-SEC-0002',
        );

        // Revoking Primary propagates to historical renewals AND paired secondary tokens
        final afterRevoke = await registry.updateSecurityFlags(
          'acc_1',
          isRevoked: true,
          revokeReason: 'Unpaid invoice',
        );
        final revokedTokens =
            VendorLicenseRegistryService.collectRevokedTokens(afterRevoke);
        expect(revokedTokens, contains(licNo0));
        expect(revokedTokens, contains(licNo1));
        expect(revokedTokens, contains('LIC-20261204-0002'));
      } finally {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      }
    });

    test(
        '7. Secondary license inherits Primary Server restrictions and locks without active Primary',
        () async {
      final mac = await QulopService.getDeviceMacAddress();
      final secondaryKey = QulopService.generatePurchaseKey(
        clientName: 'Branch Counter 2',
        macAddress: mac,
        tierCode: 'YRL',
        licenseNumber: 'LIC-SEC-100',
        systemRole: 'secondary',
        parentLicenseNumber: 'LIC-PRI-100',
        packageTier: QulopService.pkgEnterprise,
        enabledFeatures: const ['*'],
      );

      final verified = await QulopService.verifyQulopKey(secondaryKey);
      expect(verified.isValid, isTrue);
      expect(verified.isSecondaryLicense, isTrue);
      expect(verified.licenseNumber, equals('LIC-SEC-100'));
      expect(verified.parentLicenseNumber, equals('LIC-PRI-100'));

      // Offline / unreachable Primary -> Secondary cannot operate commercial features
      QulopService.primaryAuthorityNotifier.value =
          const PrimaryServerLicenseState(
        isReachable: false,
        errorMessage: 'Primary server offline',
      );
      expect(
          verified.isFeatureLicensed(BusinessSettings.moduleExpenses), isFalse);

      // Connected Primary where expenses, multi_currency, multi_language are OFF
      QulopService.primaryAuthorityNotifier.value =
          const PrimaryServerLicenseState(
        isReachable: true,
        primaryValid: true,
        primaryRevoked: false,
        allowLanTerminals: true,
        licenseNumber: 'LIC-PRI-100',
        activeLicensedFeatures: {
          BusinessSettings.moduleLanMultiPc,
          BusinessSettings.moduleReturns,
          BusinessSettings.moduleReporting,
        },
        multiCurrencyEnabled: false,
        enableTax: false,
        primaryLanguage: 'ur',
        allowsMultiLanguage: false,
      );
      QulopService.qulopNotifier.value = verified;
      QulopService.syncLicenseFeatureGate();

      final enforced = QulopService.applyLicenseToSettings(
        BusinessSettings(
          businessName: 'Branch Counter 2',
          isConfigured: true,
          purchaseKey: secondaryKey,
          multiCurrencyEnabled: true,
          enableTax: true,
          primaryLanguage: 'en',
          enableSecondaryLanguage: true,
          deploymentMode: 'offline_server',
          enabledModules: [
            BusinessSettings.moduleExpenses,
            BusinessSettings.moduleMultiCurrency,
            BusinessSettings.moduleMultiLanguage,
            BusinessSettings.moduleReturns,
          ].join(','),
        ),
        verified,
      );

      expect(enforced.deploymentMode, equals('lan_secondary'));
      expect(enforced.multiCurrencyEnabled, isFalse);
      expect(enforced.enableTax, isFalse);
      expect(enforced.primaryLanguage, equals('ur'));
      expect(enforced.enableSecondaryLanguage, isFalse);
      expect(
          enforced.isModuleEnabled(BusinessSettings.moduleExpenses), isFalse);
      expect(enforced.isModuleEnabled(BusinessSettings.moduleReturns), isTrue);
    });

    test(
        '8. Update check locks revoked licenses and multi-system duplicate licenses across all machines',
        () async {
      final tmpDir =
          await Directory.systemTemp.createTemp('qulop_remote_lock_');
      try {
        QulopService.lockStoragePathOverride =
            p.join(tmpDir.path, '.qulop_locks.json');
        final mac = await QulopService.getDeviceMacAddress();

        final keyRevoked = QulopService.generatePurchaseKey(
          clientName: 'Revoked Client',
          macAddress: mac,
          tierCode: 'YRL',
          licenseNumber: 'LIC-REV-999',
        );

        final revokeClient = MockClient((req) async {
          return http.Response(
            jsonEncode({
              'version': '1.2.1',
              'build': 5,
              'download_url': 'https://updates.example.com/setup.exe',
              'sha256': 'abcd',
              'revoked_licenses': ['LIC-REV-999'],
            }),
            200,
          );
        });

        final resRev = await BackupUpdateService.instance.checkOnlineUpdate(
          settings: BusinessSettings(
            businessName: 'Revoked Client',
            purchaseKey: keyRevoked,
          ),
          feedUrlOverride: 'https://updates.example.com/version.json',
          httpClient: revokeClient,
        );
        expect(resRev['software_locked'], isTrue);
        expect(resRev['lock_type'], equals('revoked'));
        expect(QulopService.qulopNotifier.value?.isValid, isFalse);

        // Even offline / next restart, keyRevoked stays permanently locked
        final recheckRevoked = await QulopService.verifyQulopKey(keyRevoked);
        expect(recheckRevoked.isValid, isFalse);
        expect(recheckRevoked.tierLabel, contains('Revoked'));

        // Duplicate license detected on remote server -> locks software immediately
        QulopService.resetRemoteLocksForTest();
        QulopService.lockStoragePathOverride =
            p.join(tmpDir.path, '.qulop_locks.json');
        final keyDup = QulopService.generatePurchaseKey(
          clientName: 'Shared Key Store',
          macAddress: 'ANY',
          tierCode: 'YRL',
          licenseNumber: 'LIC-DUP-555',
        );
        final dupClient = MockClient((req) async {
          if (req.url.path.endsWith('version.json')) {
            return http.Response(
              jsonEncode({
                'version': '1.2.1',
                'build': 5,
                'download_url': 'https://updates.example.com/setup.exe',
                'sha256': 'abcd',
                'license_verify_url': 'https://updates.example.com/verify',
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'allow_update': false,
              'duplicate_detected': true,
              'active_machines': 2,
              'message':
                  'Same license active on 2 systems. Locked on all machines.',
            }),
            200,
          );
        });

        final resDup = await BackupUpdateService.instance.checkOnlineUpdate(
          settings: BusinessSettings(
            businessName: 'Shared Key Store',
            purchaseKey: keyDup,
          ),
          feedUrlOverride: 'https://updates.example.com/version.json',
          httpClient: dupClient,
        );
        expect(resDup['software_locked'], isTrue);
        expect(resDup['lock_type'], equals('duplicate'));
        final recheckDup = await QulopService.verifyQulopKey(keyDup);
        expect(recheckDup.isValid, isFalse);
        expect(recheckDup.tierLabel, contains('Duplicate'));

        // New replacement key activates cleanly
        final freshKey = QulopService.generatePurchaseKey(
          clientName: 'Shared Key Store',
          macAddress: mac,
          tierCode: 'YRL',
          licenseNumber: 'LIC-NEW-777',
        );
        final recheckFresh = await QulopService.verifyQulopKey(freshKey);
        expect(recheckFresh.isValid, isTrue);
      } finally {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      }
    });

    test(
        '9. LanRealtimeService fetches Primary entitlements and detects duplicate key conflict',
        () async {
      final mac = await QulopService.getDeviceMacAddress();
      final secKey = QulopService.generatePurchaseKey(
        clientName: 'LAN Terminal',
        macAddress: mac,
        tierCode: 'YRL',
        licenseNumber: 'LIC-LAN-2',
        systemRole: 'secondary',
        parentLicenseNumber: 'LIC-LAN-1',
      );
      QulopService.qulopNotifier.value =
          await QulopService.verifyQulopKey(secKey);

      final okClient = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'primary_valid': true,
            'primary_revoked': false,
            'allow_lan_terminals': true,
            'license_number': 'LIC-LAN-1',
            'active_licensed_features': [
              BusinessSettings.moduleLanMultiPc,
              BusinessSettings.moduleReturns,
            ],
            'multi_currency_enabled': false,
            'enable_tax': false,
            'primary_language': 'ur',
            'allows_multi_language': false,
          }),
          200,
        );
      });

      final state =
          await LanRealtimeService.instance.fetchPrimaryLicenseEntitlements(
        settings: BusinessSettings(
          purchaseKey: secKey,
          deploymentMode: 'lan_secondary',
          serverHost: '192.168.1.50',
          serverPort: 8080,
          syncApiKey: 'test-key',
        ),
        httpClient: okClient,
      );
      expect(state.isOperational, isTrue);
      expect(state.licenseNumber, equals('LIC-LAN-1'));
      expect(state.multiCurrencyEnabled, isFalse);
      expect(state.primaryLanguage, equals('ur'));
      expect(
          QulopService.qulopNotifier.value!
              .isFeatureLicensed(BusinessSettings.moduleExpenses),
          isFalse);
      expect(
          QulopService.qulopNotifier.value!
              .isFeatureLicensed(BusinessSettings.moduleReturns),
          isTrue);
    });

    testWidgets(
        '10. Superadmin password lock protects Reports, Cash & Bank Accounts, and Accounting & Ledgers in MainShell',
        (tester) async {
      AuthService.resetSecurityStateForTest();
      await tester.runAsync(() async {
        final db = await DatabaseService.initialize(
          customPath: inMemoryDatabasePath,
        );

        final superadmin = User(
          id: 1,
          name: 'Root Owner',
          username: 'rootadmin',
          password: AuthService.hashPassword('SuperSecret99'),
          role: 'superadmin',
        );
        AuthService.switchUser(superadmin);
        await db.addUser(superadmin, replaceExisting: true);
        await db.addUser(
          User(
            name: 'Cashier Bob',
            username: 'bob',
            password: AuthService.hashPassword('CashierPass1'),
            role: 'cashier',
          ),
          replaceExisting: true,
        );

        final wrongRes = await AuthService.verifySuperadminPassword(
          'CashierPass1',
          sectionName: 'Reports',
        );
        expect(wrongRes.authorized, isFalse);

        final okRes = await AuthService.verifySuperadminPassword(
          'SuperSecret99',
          sectionName: 'Reports',
        );
        expect(okRes.authorized, isTrue);
        expect(okRes.superadminName, equals('Root Owner'));
      });

      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = BusinessSettings(
        businessName: 'Locked Vault Store',
        businessType: 'general_store',
        isConfigured: true,
        enabledModules: [
          BusinessSettings.moduleReporting,
          BusinessSettings.moduleAccountingCrm,
          BusinessSettings.moduleExpenses,
        ].join(','),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MainShell(initialSettings: settings),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      });
      await tester.pump();

      for (final lockedRoute in const [
        AppRoute.reports,
        AppRoute.paymentAccounts,
        AppRoute.accountingCrm,
      ]) {
        container.read(navigationProvider.notifier).goTo(lockedRoute);
        await tester.pump();
        expect(
          find.text('Unlock with Superadmin Password'),
          findsOneWidget,
          reason: '$lockedRoute must require Superadmin unlock before viewing',
        );
      }

      // Unlock Accounting & Ledgers through SuperadminLockDialog.
      await tester.tap(find.text('Unlock with Superadmin Password'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Superadmin Password Required'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'SuperSecret99');
      await tester.tap(find.text('Unlock'));
      await tester.pump();
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        if (find.text('Unlock with Superadmin Password').evaluate().isEmpty) {
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Unlock with Superadmin Password'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    test(
        '11. Setup-disabled modules stay permanently disabled even after license upgrade',
        () async {
      final mac = await QulopService.getDeviceMacAddress();
      final fullKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Install Locked Client',
        tierCode: 'LIF',
        accessMode: 'offline',
        packageTier: QulopService.pkgEnterprise,
      );
      final status = await QulopService.verifyQulopKey(fullKey);
      QulopService.qulopNotifier.value = status;
      QulopService.syncLicenseFeatureGate();

      final rawSettings = BusinessSettings(
        businessName: 'Install Locked Client',
        businessType: 'general_store',
        isConfigured: true,
        purchaseKey: fullKey,
        enabledModules: [
          BusinessSettings.moduleExpenses,
          BusinessSettings.moduleWooCommerce,
        ].join(','),
        setupDisabledModules: BusinessSettings.moduleWooCommerce,
      );

      expect(
        rawSettings.isModuleDisabledAtInstallation(
          BusinessSettings.moduleWooCommerce,
        ),
        isTrue,
      );
      expect(
        rawSettings.isModuleEnabled(BusinessSettings.moduleWooCommerce),
        isFalse,
      );
      expect(
        rawSettings.isModuleEnabled(BusinessSettings.moduleExpenses),
        isTrue,
      );

      final upgraded = QulopService.applyLicenseToSettings(
        rawSettings,
        status,
        unlockNewlyLicensedFeatures: true,
      );
      expect(
        upgraded.isModuleEnabled(BusinessSettings.moduleWooCommerce),
        isFalse,
      );
      expect(
        upgraded.isModuleEnabled(BusinessSettings.moduleHrm),
        isTrue,
      );
    });

    testWidgets(
        '12. ModuleSettingsScreen shows locked non-toggleable switches for license-locked and install-disabled modules, while letting admin toggle licensed modules',
        (tester) async {
      final mac = await QulopService.getDeviceMacAddress();
      final partialKey = QulopService.generatePurchaseKey(
        macAddress: mac,
        clientName: 'Module Settings Store',
        tierCode: 'YRL',
        accessMode: 'offline',
        packageTier: QulopService.pkgCustom,
        enabledFeatures: const [
          BusinessSettings.moduleHrm,
          BusinessSettings.moduleAccountingCrm,
          BusinessSettings.moduleExpenses,
          BusinessSettings.moduleReturns,
        ],
        primaryLanguage: 'en',
      );
      final status = await QulopService.verifyQulopKey(partialKey);
      QulopService.qulopNotifier.value = status;
      QulopService.syncLicenseFeatureGate();

      final settings = BusinessSettings(
        businessName: 'Module Settings Store',
        businessType: 'general_store',
        isConfigured: true,
        purchaseKey: partialKey,
        enabledModules: [
          BusinessSettings.moduleHrm,
          BusinessSettings.moduleExpenses,
        ].join(','),
        setupDisabledModules: BusinessSettings.moduleAccountingCrm,
      );

      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: ModuleSettingsScreen(settings: settings),
        ),
      );
      await tester.pump();

      // License-locked module (WooCommerce) & install-disabled (Accounting) must be visible with non-toggleable Switches.
      expect(find.text('LICENSE LOCKED'), findsWidgets);
      expect(find.text('DISABLED AT INSTALL'), findsOneWidget);

      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      final disabledSwitches =
          switches.where((s) => s.onChanged == null).length;
      final enabledSwitches = switches.where((s) => s.onChanged != null).length;
      expect(disabledSwitches, greaterThanOrEqualTo(2));
      expect(enabledSwitches, greaterThanOrEqualTo(2));

      // Admin can toggle licensed HR module OFF freely.
      final hrTitle = find.text('HR & Employee Management');
      await tester.ensureVisible(hrTitle);
      final hrCard =
          find.ancestor(of: hrTitle, matching: find.byType(Container)).first;
      final hrSwitchFinder =
          find.descendant(of: hrCard, matching: find.byType(Switch));
      final hrSwitchBefore = tester.widget<Switch>(hrSwitchFinder);
      expect(hrSwitchBefore.onChanged, isNotNull);
      expect(hrSwitchBefore.value, isTrue);

      await tester.tap(hrSwitchFinder);
      await tester.pump();
      expect(tester.widget<Switch>(hrSwitchFinder).value, isFalse);
    });

    test(
        '13. Business Khata bills & payments persist and surface Party Salesman / Cashier name for audit',
        () async {
      final db = await DatabaseService.initialize(
        customPath: inMemoryDatabasePath,
      );
      final admin = User(
        id: 1,
        name: 'Audit Owner',
        username: 'auditowner',
        password: AuthService.hashPassword('Pass123!'),
        role: 'superadmin',
      );
      AuthService.switchUser(admin);

      final custId = await db.addContact(
        Contact(
          name: 'Al-Madina Traders',
          type: 'customer',
          phone: '03001112233',
        ),
      );
      final productModel = Product(
        name: 'Solar Panel 550W',
        sku: 'SOL-550',
        barcode: '8901234560550',
        purchasePrice: 18000,
        sellingPrice: 21000,
        stockQuantity: 50,
        manageStock: true,
      );
      final prodId = await db.addProduct(productModel);
      final savedProd = Product(
        id: prodId,
        name: productModel.name,
        sku: productModel.sku,
        barcode: productModel.barcode,
        purchasePrice: productModel.purchasePrice,
        sellingPrice: productModel.sellingPrice,
        stockQuantity: productModel.stockQuantity,
        manageStock: true,
      );

      final createdSale = await db.createSale(
        sale: Sale(
          invoiceNo: 'INV-REP-1001',
          customerId: custId,
          customerName: 'Al-Madina Traders',
          subtotal: 21000,
          totalAmount: 21000,
          paidAmount: 0,
          paymentMethod: 'credit',
          paymentStatus: 'due',
          saleStatus: 'final',
          createdAt: '2026-12-04 12:00:00',
          representativeName: 'Bilal Salesman',
        ),
        items: [
          CartItem(
            product: savedProd,
            quantity: 1,
            unitPrice: 21000,
          ),
        ],
      );

      expect(createdSale.representativeName, equals('Bilal Salesman'));

      final searchByRep = await db.getSales(search: 'Bilal');
      expect(searchByRep.length, equals(1));
      expect(searchByRep.first.invoiceNo, equals('INV-REP-1001'));
      expect(searchByRep.first.representativeName, equals('Bilal Salesman'));

      await db.addContactPayment(
        ContactPayment(
          contactId: custId,
          contactName: 'Al-Madina Traders',
          paymentType: 'receive',
          amount: 10000,
          paymentMethod: 'cash',
          date: '2026-12-04 13:00:00',
          refNo: 'PAY-REP-01',
          note: 'Partial cash collection',
          representativeName: 'Tariq Cashier',
        ),
      );

      final ledger = await db.getContactLedger(
        contactId: custId,
        contactType: 'customer',
      );
      final entries = ledger['entries'] as List<LedgerEntry>;
      final descs = entries.map((e) => e.description).join('\n');
      expect(descs, contains('Salesman / Handover: Bilal Salesman'));
      expect(descs, contains('Received from: Tariq Cashier'));
    });
  });

  group('Walk-in Due Guard, Urdu Localization/Keyboard & Print Studio', () {
    test('Walk-in contacts are detected and blocked from due payment modal',
        () async {
      expect(Contact.isWalkInName(null), isTrue);
      expect(Contact.isWalkInName(''), isTrue);
      expect(Contact.isWalkInName('Walk-in Customer'), isTrue);
      expect(Contact.isWalkInName('walk in customer'), isTrue);
      expect(Contact.isWalkInName('Al-Madina Pharmacy'), isFalse);

      final walkIn = Contact(
        id: 1,
        name: 'Walk-in Customer',
        type: 'customer',
        balance: 0,
      );
      expect(walkIn.isWalkIn, isTrue);

      final regular = Contact(
        id: 2,
        name: 'Tariq Electronics',
        type: 'customer',
        balance: 2500,
      );
      expect(regular.isWalkIn, isFalse);
    });

    testWidgets('RecordContactPaymentDialog.show blocks Walk-in customers',
        (tester) async {
      bool? dialogResult;
      final walkIn = Contact(
        id: 1,
        name: 'Walk-in Customer',
        type: 'customer',
        balance: 0,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  dialogResult = await RecordContactPaymentDialog.show(
                    ctx,
                    contact: walkIn,
                    contactType: 'customer',
                    settings: BusinessSettings(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(dialogResult, isFalse);
      expect(find.byType(Dialog), findsNothing);
    });

    test('Urdu phonetic input formatter types Urdu when autoUrduKeyboard is on',
        () {
      final urSettings = BusinessSettings(
        primaryLanguage: 'ur',
        autoUrduKeyboard: true,
        urduFontFamily: UrduFontService.fontNotoNaskh,
      );
      PosLocalization.setActiveSettings(urSettings);
      UrduKeyboardService.phoneticModeOverrideNotifier.value = true;

      if (!UrduKeyboardService.isOsUrduLayoutActive) {
        final formatted = InputValidators.titleCaseFormatter.formatEditUpdate(
          const TextEditingValue(text: ''),
          const TextEditingValue(
            text: 'p',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );
        expect(formatted.text, equals('پ'));
      }

      UrduKeyboardService.phoneticModeOverrideNotifier.value = false;
      final latin = InputValidators.titleCaseFormatter.formatEditUpdate(
        const TextEditingValue(text: ''),
        const TextEditingValue(
          text: 'p',
          selection: TextSelection.collapsed(offset: 1),
        ),
      );
      expect(latin.text, equals('P'));
    });

    test('Urdu translations are clean without mixed English fragments', () {
      final urSettings = BusinessSettings(primaryLanguage: 'ur');
      final checks = <String>[
        'Payment Method',
        'No cheque records found.',
        'Paid on',
        'Choose File',
        'No file chosen',
        'Save Payment & Update Khata',
        'System Settings',
        'Stock Transfers',
        'Deposit',
        'Transfer',
        'Statement',
        'Adjust',
        'Pending Cheques',
        'No sales orders found.',
        'Total Customers',
        'Total Products',
      ];
      for (final key in checks) {
        final out = PosLocalization.tr(key, settings: urSettings);
        expect(out, isNotEmpty, reason: 'Empty translation for "$key"');
        expect(out, isNot(equals(key)), reason: 'Untranslated key "$key"');
        expect(
          RegExp(r'[A-Za-z]{3,}').hasMatch(out),
          isFalse,
          reason: 'Mixed English fragment in Urdu for "$key": "$out"',
        );
      }
    });

    testWidgets('Secondary language text renders smaller when bilingual is on',
        (tester) async {
      final biSettings = BusinessSettings(
        primaryLanguage: 'en',
        enableSecondaryLanguage: true,
        secondaryLanguage: 'ur',
        secondaryFontScale: 0.75,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PosLocalization.richText(
              'Payment Method',
              settings: biSettings,
              style: const TextStyle(fontSize: 16),
            ),
          ),
        ),
      );

      final rich = tester.widget<Text>(find.byType(Text));
      final span = rich.textSpan as TextSpan;
      final children = span.children!.cast<TextSpan>();
      expect(span.text, equals('Payment Method'));
      expect(children.length, equals(1));
      expect(children.single.text, contains('ادائیگی کا طریقہ'));
      expect(children.single.style?.fontSize, closeTo(12.0, 0.01));
    });

    test('PrintDocumentConfig round-trips per-doc customization cleanly', () {
      const cfg = PrintDocumentConfig(
        baseFontSize: 11.5,
        marginMm: 10.0,
        accentColorHex: '#4F46E5',
        headerAlignment: 'left',
        logoSize: 'large',
        showRepresentativeName: false,
        showSignatureLine: true,
        signatureLabel: 'Checked By Manager',
        headingsByType: {
          'quotation': 'OFFICIAL SOLAR ESTIMATE',
          'ledger': 'KHATA STATEMENT',
        },
        footersByType: {
          'quotation': 'Valid for 10 days.',
        },
        paperSizeByType: {
          'sale': '58mm',
          'quotation': 'a5',
        },
      );
      final parsed = PrintDocumentConfig.fromJson(cfg.toJson());
      final baseSettings = BusinessSettings(receiptPaperSize: '80mm');
      expect(parsed.baseFontSize, equals(11.5));
      expect(parsed.marginMm, equals(10.0));
      expect(parsed.accentColorHex, equals('#4F46E5'));
      expect(parsed.headerAlignment, equals('left'));
      expect(parsed.logoSize, equals('large'));
      expect(parsed.showRepresentativeName, isFalse);
      expect(parsed.signatureLabel, equals('Checked By Manager'));
      expect(
        parsed.headingFor(PrintableDocType.quotation, baseSettings),
        equals('OFFICIAL SOLAR ESTIMATE'),
      );
      expect(
        parsed.footerFor(PrintableDocType.quotation, baseSettings),
        equals('Valid for 10 days.'),
      );
      expect(
        parsed.paperSizeFor(PrintableDocType.sale, baseSettings),
        equals('58mm'),
      );
      expect(
        parsed.paperSizeFor(PrintableDocType.quotation, baseSettings),
        equals('a5'),
      );
    });

    test(
        'All tooltips, StatusPill badges, and remaining screens translate into Urdu',
        () {
      final urSettings = BusinessSettings(primaryLanguage: 'ur');
      final prevSettings = PosLocalization.currentSettings;
      PosLocalization.currentSettings = urSettings;
      try {
        final requiredKeys = <String>[
          'Back to Dashboard',
          'Cash Register Details [F10]',
          'Refresh live dashboard data',
          'Hide Product Panel (Full-Width Cart + Barcode)',
          'Show Product Grid / List Panel',
          'Previous Page',
          'Next Page',
          'Auto-generate SKU',
          'Clear',
          'Fast Price & Stock Checker',
          'Unlock',
          'Customer Facing Display',
          'Reset / Clear Cart',
          'List POS',
          'Column Visibility',
          'Export PDF',
          'Convert to Invoice',
          'Resume in POS',
          'Purchase Orders',
          'Total Payables Due',
          'Expense Records',
          'Credit Limit Exceeded',
          'Total Overdue Receivables',
          'User Management & Authorization Control Center',
          'Add Staff Member',
          'Roles & Permissions Matrix',
          'TOTAL SALES REVENUE',
          'NET PROFIT / LOSS',
          'INVENTORY ASSET VALUE',
          'SUPERADMIN',
          'LOW_STOCK',
          'OUT_OF_STOCK',
          'IN_STOCK',
          'Restock',
        ];
        for (final key in requiredKeys) {
          final translated = PosLocalization.tr(key, settings: urSettings);
          expect(translated, isNotEmpty, reason: 'Empty for "$key"');
          expect(translated, isNot(equals(key)), reason: 'Untranslated "$key"');
        }
        expect(
          PosLocalization.trParams('{qty} left', {'qty': '4'},
              settings: urSettings),
          equals('4 باقی'),
        );
      } finally {
        PosLocalization.currentSettings = prevSettings;
      }
    });

    testWidgets(
        'StatusPill and collapsed SmartSidebar tooltips render Urdu text when primaryLanguage is ur',
        (tester) async {
      final urSettings = BusinessSettings(primaryLanguage: 'ur');
      final prevSettings = PosLocalization.currentSettings;
      final prevUser = AuthService.currentUserNotifier.value;
      PosLocalization.currentSettings = urSettings;
      AuthService.currentUserNotifier.value = User(
        id: 1,
        name: 'Owner',
        username: 'owner',
        password: 'x',
        role: 'superadmin',
        status: 'active',
      );
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 68,
                    height: 600,
                    child: SmartSidebar(
                      selectedRoute: AppRoute.dashboard,
                      settings: urSettings,
                      isCollapsed: true,
                      onSelect: (_) {},
                    ),
                  ),
                  const Expanded(
                    child: Column(
                      children: [
                        StatusPill(status: 'low_stock'),
                        StatusPill(status: 'out_of_stock'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('کم اسٹاک'), findsOneWidget);
        expect(find.text('اسٹاک ختم'), findsOneWidget);
        expect(
          find.byTooltip(
              PosLocalization.trPrimary('Home', settings: urSettings)),
          findsWidgets,
        );
        expect(
          find.byTooltip(
              PosLocalization.trPrimary('Products', settings: urSettings)),
          findsWidgets,
        );
        expect(find.byTooltip('Home'), findsNothing);
        expect(find.byTooltip('Products'), findsNothing);
      } finally {
        AuthService.currentUserNotifier.value = prevUser;
        PosLocalization.currentSettings = prevSettings;
      }
    });
  });
}
