import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/navigation/app_routes.dart';
import 'package:desktop_starter/repositories/base_repository.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/mysql_service.dart';
import 'package:desktop_starter/services/qulop_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';

void main() {
  late Directory tempDir;
  late DatabaseService db;

  setUpAll(() {
    BaseRepository.enforceAccountBalanceGuard = false;
    addTearDown(() => BaseRepository.enforceAccountBalanceGuard = true);
    sqfliteFfiInit();
    WindowsCredentialStore.useInMemoryForTest = true;
  });

  setUp(() async {
    WindowsCredentialStore.clearTestStore();
    DatabaseEncryptionService.clearKeyCache();
    AuthService.resetSecurityStateForTest();
    QulopService.resetClockGuardForTest();
    QulopService.qulopNotifier.value = null;
    BaseRepository.enforceStrictUnauthenticatedRbac = false;
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase2_');
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    BaseRepository.enforceStrictUnauthenticatedRbac = false;
    BusinessSettings.licenseFeatureGate = null;
    QulopService.qulopNotifier.value = null;
    QulopService.resetClockGuardForTest();
    await db.db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  User makeUser({
    int id = 10,
    String username = 'cashier1',
    String role = 'cashier',
    List<String> perms = const ['pos.sell'],
    int branchId = 0,
    String branchName = '',
  }) {
    return User(
      id: id,
      name: username,
      username: username,
      password: AuthService.hashPassword('StrongPass#2026'),
      role: role,
      status: 'active',
      permissions: ['__rbac__', ...perms].join(','),
      branchId: branchId,
      branchName: branchName,
    );
  }

  group('Phase 2.1: RBAC Privilege Escalation & Repository Guards', () {
    test('user.manage alone CANNOT saveRole, setRolePermissions, or deleteRole',
        () async {
      AuthService.currentUserNotifier.value = makeUser(
        username: 'hr_manager',
        role: 'manager',
        perms: const ['user.manage'],
      );

      const customRole = AppRole(
        name: 'custom_elevated',
        displayName: 'Custom Elevated',
        permissions: ['settings.manage', 'role.manage'],
      );

      await expectLater(
        () => db.authRepo.saveRole(customRole),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.authRepo.setRolePermissions(1, const ['settings.manage']),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.authRepo.deleteRole(1),
        throwsA(isA<StateError>()),
      );
    });

    test('deleteRole fails closed when unauthenticated under strict RBAC',
        () async {
      AuthService.currentUserNotifier.value = null;
      BaseRepository.enforceStrictUnauthenticatedRbac = true;
      await expectLater(
        () => db.authRepo.deleteRole(999),
        throwsA(isA<StateError>()),
      );
    });

    test('Cashier without user.manage cannot addUser or updateUser', () async {
      AuthService.currentUserNotifier.value = makeUser(
        username: 'cashier_only',
        role: 'cashier',
        perms: const ['pos.sell'],
      );

      final target = makeUser(id: 99, username: 'new_staff', role: 'cashier');
      await expectLater(
        () => db.authRepo.addUser(target),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.authRepo.updateUser(target),
        throwsA(isA<StateError>()),
      );
    });

    test('Cashier cannot invoke destructive seeder/reset/settings/finance ops',
        () async {
      AuthService.currentUserNotifier.value = makeUser(
        username: 'cashier_restricted',
        role: 'cashier',
        perms: const ['pos.sell'],
      );

      await expectLater(
        () => db.seederRepo.purgeAllBusinessData(),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.seederRepo.factoryResetForNewBusiness(),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.seederRepo.resetToFreshInstallation(),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.accountingRepo.depositToAccount(
          accountId: 1,
          amount: 500,
          note: 'Unauthorized topup',
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.settingsRepo.addTaxRate(TaxRate(name: 'Fake Tax', amount: 5)),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.settingsRepo.deletePrinter(1),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.settingsRepo.deleteInvoiceLayout(1),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.inventoryRepo.deleteStockTransfer(1),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.inventoryRepo.saveBundleItems(1, const []),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        () => db.contactsRepo.deletePaymentTransaction(1),
        throwsA(isA<StateError>()),
      );
    });

    test('updateExpense accepts expense.edit permission', () async {
      final expId = await db.expenseRepo.addExpense(Expense(
        refNo: 'EXP-TEST-1',
        title: 'Tea',
        category: 'Misc',
        amount: 100,
        paidAmount: 100,
        paymentStatus: 'paid',
        paymentMethod: 'cash',
        date: DateTime.now().toIso8601String(),
      ));

      AuthService.currentUserNotifier.value = makeUser(
        username: 'expense_editor',
        role: 'accountant',
        perms: const ['expense.edit'],
      );

      await db.expenseRepo.updateExpense(Expense(
        id: expId,
        refNo: 'EXP-TEST-1',
        title: 'Tea & Snacks',
        category: 'Misc',
        amount: 120,
        paidAmount: 120,
        paymentStatus: 'paid',
        paymentMethod: 'cash',
        date: DateTime.now().toIso8601String(),
      ));

      AuthService.currentUserNotifier.value = makeUser(
        username: 'no_exp_perm',
        role: 'cashier',
        perms: const ['pos.sell'],
      );

      await expectLater(
        () => db.expenseRepo.updateExpense(Expense(
          id: expId,
          refNo: 'EXP-TEST-1',
          title: 'Blocked',
          category: 'Misc',
          amount: 120,
          paidAmount: 120,
          paymentStatus: 'paid',
          paymentMethod: 'cash',
          date: DateTime.now().toIso8601String(),
        )),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Phase 2.2: Branch Scoping & Supervisor Override', () {
    test('Non-admin user with branchId is locked to assigned branch', () {
      final locs = [
        BusinessLocation(id: 1, name: 'Main Branch HQ'),
        BusinessLocation(id: 2, name: 'Lahore Branch'),
        BusinessLocation(id: 3, name: 'Karachi Branch'),
      ];

      final branchCashier = makeUser(
        username: 'lhr_cashier',
        role: 'cashier',
        perms: const ['pos.sell'],
        branchId: 2,
        branchName: 'Lahore Branch',
      );
      expect(AuthService.canSwitchBranches(branchCashier), isFalse);
      final scoped = AuthService.filterAccessibleLocations(branchCashier, locs);
      expect(scoped.length, 1);
      expect(scoped.first.id, 2);

      final transferManager = makeUser(
        username: 'inv_mgr',
        role: 'manager',
        perms: const ['inventory.transfer'],
        branchId: 2,
      );
      expect(AuthService.canSwitchBranches(transferManager), isTrue);
      expect(
        AuthService.filterAccessibleLocations(transferManager, locs).length,
        3,
      );

      final admin = makeUser(
        username: 'admin',
        role: 'admin',
        perms: const [],
        branchId: 2,
      );
      expect(AuthService.canSwitchBranches(admin), isTrue);
    });

    test('Supervisor override rejects cashier with pos.give_discount',
        () async {
      const cashierPin = 'Cashier#9876!';
      const mgrPin = 'Manager#9876!';

      await db.authRepo.addUser(User(
        name: 'Discount Cashier',
        username: 'disc_cashier',
        password: AuthService.hashPassword(cashierPin),
        role: 'cashier',
        status: 'active',
        permissions: '+pos.give_discount,+pos.edit_price',
      ));
      await db.authRepo.addUser(User(
        name: 'Store Manager',
        username: 'store_mgr',
        password: AuthService.hashPassword(mgrPin),
        role: 'manager',
        status: 'active',
      ));

      final cashierAttempt = await AuthService.verifySupervisorOverride(
        cashierPin,
        username: 'disc_cashier',
      );
      expect(cashierAttempt.authorized, isFalse);

      final mgrAttempt = await AuthService.verifySupervisorOverride(
        mgrPin,
        username: 'store_mgr',
      );
      expect(mgrAttempt.authorized, isTrue);
      expect(mgrAttempt.supervisorName, 'Store Manager');
    });
  });

  group('Phase 2.3: Crypto, Token Encryption, Licensing & MySQL Hardening', () {
    test('Argon2id uses OWASP 19 MiB and rejects out-of-bounds DoS hashes', () {
      final hash = AuthService.hashPassword('MySecure#Pass2026');
      expect(hash, contains('m=19456,t=2,p=1'));
      expect(AuthService.verifyPassword('MySecure#Pass2026', hash), isTrue);
      expect(AuthService.verifyPassword('WrongPass', hash), isFalse);

      // Crafted DoS hash with excessive memory/iterations must be rejected immediately
      const dosHash =
          'argon2id\$v=19\$m=9999999,t=99,p=16\$AAAAAAAAAAAAAAAAAAAAAA==\$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
      expect(AuthService.verifyPassword('anything', dosHash), isFalse);
    });

    test('whatsapp_cloud_token is encrypted at rest and decrypted on read',
        () async {
      final current = await db.settingsRepo.getBusinessSettings();
      await db.settingsRepo.updateBusinessSettings(
        current.copyWith(whatsappCloudToken: 'EAAG-secret-whatsapp-token-123'),
      );

      final rawRows = await db.db.query('business_settings', limit: 1);
      final rawStored = rawRows.first['whatsapp_cloud_token'] as String? ?? '';
      expect(rawStored, isNotEmpty);
      expect(rawStored, isNot('EAAG-secret-whatsapp-token-123'));

      final reloaded = await db.settingsRepo.getBusinessSettings();
      expect(reloaded.whatsappCloudToken, 'EAAG-secret-whatsapp-token-123');
    });

    test('activateSoftwareLicense rejects forged/invalid license keys',
        () async {
      await expectLater(
        () => db.settingsRepo.activateSoftwareLicense(
          purchaseKey: 'QULOP-LFT-FORGEDSIG-eyJjIjoiRmFrZSJ9',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('syncLicenseFeatureGate fails closed when status is null', () {
      QulopService.qulopNotifier.value = null;
      QulopService.syncLicenseFeatureGate();
      expect(
        BusinessSettings.licenseFeatureGate
            ?.call(BusinessSettings.moduleCloudBackup),
        isFalse,
      );
    });

    test('Monotonic last_seen_at blocks trial clock rollback', () async {
      final start = DateTime(2026, 12, 1);
      final day10 = DateTime(2026, 12, 11);
      final rolledBackDay2 = DateTime(2026, 12, 3);

      final settings = BusinessSettings(
        businessName: 'Test Shop',
        trialStartDate: start.toIso8601String(),
      );

      QulopService.nowProvider = () => day10;
      final validStatus = await QulopService.checkCurrentQulop(settings);
      expect(validStatus.isValid, isTrue);

      // Roll clock backward after day 10 -> must be detected even though day 3 > trialStartDate
      QulopService.nowProvider = () => rolledBackDay2;
      final rollbackStatus = await QulopService.checkCurrentQulop(settings);
      expect(rollbackStatus.isValid, isFalse);
      expect(rollbackStatus.tierLabel, 'Clock Rollback Detected');
    });

    test('MySqlService.sanitizeDbIdentifier blocks SQL injection', () {
      expect(MySqlService.sanitizeDbIdentifier('smartpos_prod_1'),
          'smartpos_prod_1');
      expect(
        () =>
            MySqlService.sanitizeDbIdentifier('smartpos; DROP TABLE sales;--'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => MySqlService.sanitizeDbIdentifier('smart`pos'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Phase 2.4: Unified Staff/HR, Login Toggle & SuperAdmin-Only Guards',
      () {
    test(
        'Cashier, Manager and non-SuperAdmin Admin cannot access User Management, HRM or modify salaries/logins',
        () async {
      final settings = BusinessSettings(
        businessName: 'Sec Store',
        enabledModules: ModuleRegistry.allModules.join(','),
        isConfigured: true,
      );

      for (final roleName in ['cashier', 'salesman', 'manager', 'admin']) {
        final actor = makeUser(
          id: 50,
          username: 'actor_$roleName',
          role: roleName,
          perms: const [
            'pos.access',
            'expense.add',
            'user.manage',
            'role.manage',
          ],
        );
        expect(
          RoutePermissions.canAccess(actor, AppRoute.userManagement,
              settings: settings),
          isFalse,
          reason: '$roleName must not access User Management',
        );
        expect(
          RoutePermissions.canAccess(actor, AppRoute.hrmEmployee,
              settings: settings),
          isFalse,
          reason: '$roleName must not access HR & Payroll',
        );

        AuthService.currentUserNotifier.value = actor;
        await expectLater(
          () => db.saveHrmStaffWithOptionalLogin(
            name: 'Unauthorized Staff',
            designation: 'Guard',
            salary: 99999,
          ),
          throwsA(isA<StateError>()),
        );
        await expectLater(
          () => db.saveModuleRecord(
            moduleKey: 'hrm',
            recordType: 'employee',
            title: 'EMP-99 • Hack',
            data: {'empId': 'EMP-99', 'name': 'Hack', 'salary': 900000},
          ),
          throwsA(isA<StateError>()),
        );
        await expectLater(
          () => db.addUser(makeUser(id: 99, username: 'hack_$roleName')),
          throwsA(isA<StateError>()),
        );
      }

      final superAdmin = makeUser(
        id: 999,
        username: 'owner_root',
        role: 'superadmin',
      );
      expect(
        RoutePermissions.canAccess(superAdmin, AppRoute.userManagement,
            settings: settings),
        isTrue,
      );
      expect(
        RoutePermissions.canAccess(superAdmin, AppRoute.hrmEmployee,
            settings: settings),
        isTrue,
      );
    });

    test(
        'Security Guard without login -> toggle login ON -> toggle OFF -> suspend/terminate lifecycle',
        () async {
      AuthService.currentUserNotifier.value = makeUser(
        id: 999,
        username: 'owner_root',
        role: 'superadmin',
      );

      // 1. Add Security Guard with allowLogin: false
      final guard = await db.saveHrmStaffWithOptionalLogin(
        name: 'Akram Khan',
        designation: 'Security Guard',
        phone: '03001112233',
        salary: 28000,
        allowLogin: false,
      );
      expect(guard['userId'], isNull);
      expect(guard['hasLogin'], isFalse);
      expect(guard['salary'], 28000.0);
      expect(guard['staffStatus'], 'active');

      // 2. Grant POS login later by toggling login ON with credentials
      final withLogin = await db.saveHrmStaffWithOptionalLogin(
        hrmDbId: (guard['_dbId'] as num).toInt(),
        empId: guard['empId'] as String,
        name: 'Akram Khan',
        designation: 'Security Guard',
        phone: '03001112233',
        salary: 30000,
        staffStatus: 'active',
        allowLogin: true,
        username: 'akram_guard',
        rawPassword: 'Guard#Pass2026!',
        loginRole: 'cashier',
      );
      expect(withLogin['userId'], isNotNull);
      expect(withLogin['hasLogin'], isTrue);
      expect(withLogin['salary'], 30000.0);

      // Verify guard CAN sign in now
      final loginOk =
          await AuthService.loginDetailed('akram_guard', 'Guard#Pass2026!');
      expect(loginOk.success, isTrue);

      // Restore superadmin actor for admin action
      AuthService.currentUserNotifier.value = makeUser(
        id: 999,
        username: 'owner_root',
        role: 'superadmin',
      );

      // 3. Quick-toggle POS login OFF -> login immediately rejected, employee still active
      final toggledOff = await db.toggleHrmEmployeeLogin(
        employee: withLogin,
        enable: false,
      );
      expect(toggledOff['hasLogin'], isFalse);

      final loginBlocked =
          await AuthService.loginDetailed('akram_guard', 'Guard#Pass2026!');
      expect(loginBlocked.success, isFalse);

      // 4. Quick-toggle POS login ON again -> existing credentials work immediately
      AuthService.currentUserNotifier.value = makeUser(
        id: 999,
        username: 'owner_root',
        role: 'superadmin',
      );
      final toggledOn = await db.toggleHrmEmployeeLogin(
        employee: toggledOff,
        enable: true,
      );
      expect(toggledOn['hasLogin'], isTrue);
      final loginRestored =
          await AuthService.loginDetailed('akram_guard', 'Guard#Pass2026!');
      expect(loginRestored.success, isTrue);

      // 5. Terminate via User Management deleteUser -> HR record updated to terminated
      AuthService.currentUserNotifier.value = makeUser(
        id: 999,
        username: 'owner_root',
        role: 'superadmin',
      );
      final uid = (toggledOn['userId'] as num).toInt();
      await db.deleteUser(uid);
      final hrmRows = await db.getModuleRecords('hrm', recordType: 'employee');
      final terminatedRec =
          hrmRows.firstWhere((r) => r['empId'] == guard['empId']);
      expect(terminatedRec['staffStatus'], 'terminated');
      expect(terminatedRec['hasLogin'], isFalse);

      final loginAfterDelete =
          await AuthService.loginDetailed('akram_guard', 'Guard#Pass2026!');
      expect(loginAfterDelete.success, isFalse);
    });
  });
}
