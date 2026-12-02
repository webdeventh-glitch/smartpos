import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';
import 'package:desktop_starter/utils/input_validators.dart';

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
    tempDir = Directory.systemTemp.createTempSync('smartpos_phase4_');
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    if (db.db.isOpen) {
      await db.db.close();
    }
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Phase 4: InputValidators & Password/SKU/User Validation', () {
    test(
        'InputValidators percentage, positiveMoney, integerInRange, host, port, url, dateRange, chequeDetails',
        () {
      expect(InputValidators.percentage('0'), isNull);
      expect(InputValidators.percentage('100'), isNull);
      expect(InputValidators.percentage('-1'), isNotNull);
      expect(InputValidators.percentage('101'), isNotNull);

      expect(InputValidators.positiveMoney('50.5', max: 100), isNull);
      expect(InputValidators.positiveMoney('0'), isNotNull);
      expect(InputValidators.positiveMoney('150', max: 100), isNotNull);

      expect(InputValidators.integerInRange('2', min: 0, max: 4), isNull);
      expect(InputValidators.integerInRange('5', min: 0, max: 4), isNotNull);

      expect(InputValidators.hostOrIp('192.168.1.10'), isNull);
      expect(InputValidators.hostOrIp('bad host!'), isNotNull);

      expect(InputValidators.portNumber('3307'), isNull);
      expect(InputValidators.portNumber('70000'), isNotNull);

      expect(InputValidators.url('https://api.example.com'), isNull);
      expect(InputValidators.url('ftp://bad.example.com'), isNotNull);

      expect(
        InputValidators.dateRange(DateTime(2026, 1, 1), DateTime(2026, 1, 10)),
        isNull,
      );
      expect(
        InputValidators.dateRange(DateTime(2026, 2, 1), DateTime(2026, 1, 10)),
        isNotNull,
      );

      expect(
        InputValidators.chequeDetails(
          chequeNumber: '',
          bankName: 'HBL',
        ),
        isNotNull,
      );
      expect(
        InputValidators.chequeDetails(
          chequeNumber: 'CHQ-1001',
          bankName: 'HBL',
          dueDate: '2026-12-31',
        ),
        isNull,
      );
    });

    test(
        'AuthService.validatePasswordStrength blocks username-in-password and common weak defaults',
        () {
      expect(
        AuthService.validatePasswordStrength('smartpos123'),
        isNotNull,
      );
      expect(
        AuthService.validatePasswordStrength('MyAliRaza99!',
            username: 'aliraza'),
        isNotNull,
      );
      expect(
        AuthService.validatePasswordStrength('Strong#2026!Pos',
            username: 'aliraza'),
        isNull,
      );
    });

    test(
        'AuthRepository.updateUser blocks duplicate username and empty full name',
        () async {
      final id1 = await db.authRepo.addUser(User(
        name: 'Cashier One',
        username: 'cashier_one',
        password: AuthService.hashPassword('Strong#2026!1'),
        role: 'cashier',
      ));
      final id2 = await db.authRepo.addUser(User(
        name: 'Cashier Two',
        username: 'cashier_two',
        password: AuthService.hashPassword('Strong#2026!2'),
        role: 'cashier',
      ));

      await expectLater(
        () => db.authRepo.updateUser(User(
          id: id2,
          name: 'Cashier Two',
          username: 'cashier_one',
          password: AuthService.hashPassword('Strong#2026!2'),
          role: 'cashier',
        )),
        throwsA(isA<StateError>()),
      );

      await expectLater(
        () => db.authRepo.updateUser(User(
          id: id1,
          name: '   ',
          username: 'cashier_one',
          password: AuthService.hashPassword('Strong#2026!1'),
          role: 'cashier',
        )),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
        'ProductRepository.addProduct rejects duplicate SKU cleanly instead of silently overwriting',
        () async {
      await db.productRepo.addProduct(Product(
        name: 'Original Soap',
        sku: 'SOAP-001',
        barcode: 'BC-SOAP-001',
        purchasePrice: 50,
        sellingPrice: 80,
        stockQuantity: 10,
      ));

      await expectLater(
        () => db.productRepo.addProduct(Product(
          name: 'Duplicate Soap',
          sku: 'SOAP-001',
          barcode: 'BC-SOAP-002',
          purchasePrice: 55,
          sellingPrice: 85,
          stockQuantity: 10,
        )),
        throwsA(isA<StateError>()),
      );
    });
  });
}
