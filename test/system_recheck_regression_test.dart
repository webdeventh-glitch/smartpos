import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/screens/finance/cheque_management_screen.dart';
import 'package:desktop_starter/screens/pos/pos_terminal_screen.dart';
import 'package:desktop_starter/screens/settings/settings_screen.dart';
import 'package:desktop_starter/screens/users/user_management_screen.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_encryption_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/services/localization_service.dart';
import 'package:desktop_starter/services/theme_service.dart';
import 'package:desktop_starter/services/windows_credential_store.dart';
import 'package:desktop_starter/services/print_service.dart';
import 'package:desktop_starter/widgets/app_toast.dart';
import 'package:desktop_starter/widgets/universal_print_preview_dialog.dart';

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
    tempDir = Directory.systemTemp.createTempSync('smartpos_recheck_');
    db = await DatabaseService.initialize(
      customPath: p.join(tempDir.path, 'test.db'),
    );
  });

  tearDown(() async {
    AuthService.currentUserNotifier.value = null;
    PosLocalization.setActiveSettings(null);
    await db.db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'PosLocalization.setActiveSettings during child initState does not throw markNeedsBuild during build',
      (tester) async {
    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    final settings = BusinessSettings(
      businessName: 'Build Safety Test',
      primaryLanguage: 'en',
    );
    final userNotifier = ValueNotifier<User?>(null);
    addTearDown(userNotifier.dispose);

    await tester.pumpWidget(
      ValueListenableBuilder<BusinessSettings?>(
        valueListenable: PosLocalization.settingsNotifier,
        builder: (context, active, _) {
          return MaterialApp(
            home: ValueListenableBuilder<User?>(
              valueListenable: userNotifier,
              builder: (context, user, _) {
                if (user == null) {
                  return const Scaffold(body: Text('Logged out'));
                }
                return _ChildCallingSetActiveSettings(settings: settings);
              },
            ),
          );
        },
      ),
    );

    userNotifier.value = User(
      id: 1,
      name: 'Admin',
      username: 'admin',
      password: '',
      role: 'Admin',
      canAccessSettings: true,
      canManageUsers: true,
    );
    await tester.pumpAndSettle();

    FlutterError.onError = prevOnError;
    expect(errors, isEmpty);
  });

  testWidgets(
      'ThemeService light and dark themes render horizontal SingleChildScrollView without Scrollbar ScrollPosition error',
      (tester) async {
    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    for (final theme in [ThemeService.lightTheme, ThemeService.darkTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: 2000, height: 100),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(errors, isEmpty);
  });

  testWidgets(
      'SettingsScreen enforces authorization and renders tabs without overflow at 1024x720',
      (tester) async {
    tester.view.physicalSize = const Size(1024, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    final settings = BusinessSettings(
      businessName: 'Settings QA Store',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    // 1. Cashier without settings permission sees Access Denied
    AuthService.currentUserNotifier.value = User(
      id: 2,
      name: 'Cashier',
      username: 'cashier1',
      password: '',
      role: 'Cashier',
      canAccessSettings: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: SettingsScreen(
          settings: settings,
          onSettingsUpdated: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Access Denied'), findsOneWidget);

    // 2. Admin can open SettingsScreen and switch tabs with zero errors
    AuthService.currentUserNotifier.value = User(
      id: 1,
      name: 'Admin',
      username: 'admin',
      password: '',
      role: 'Admin',
      canAccessSettings: true,
      canManageUsers: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: SettingsScreen(
          settings: settings,
          onSettingsUpdated: (_) {},
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    // Switch to Tax Rates tab if visible
    final taxTab = find.textContaining('Tax Rates');
    if (taxTab.evaluate().isNotEmpty) {
      await tester.ensureVisible(taxTab.first);
      await tester.tap(taxTab.first);
      await tester.pumpAndSettle();
    }

    FlutterError.onError = prevOnError;
    expect(errors, isEmpty);
  });

  testWidgets(
      'UserManagementScreen role permissions and ChequeManagementScreen render without ListTile/DecoratedBox errors',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d);
    addTearDown(() => FlutterError.onError = prevOnError);

    AuthService.currentUserNotifier.value = User(
      id: 1,
      name: 'Admin',
      username: 'admin',
      password: '',
      role: 'Admin',
      canAccessSettings: true,
      canManageUsers: true,
    );

    final settings = BusinessSettings(
      businessName: 'RBAC QA Store',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: UserManagementScreen(settings: settings),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    // Switch to Roles & Permissions tab and open Edit Role dialog
    final rolesTab = find.textContaining('Roles');
    if (rolesTab.evaluate().isNotEmpty) {
      await tester.tap(rolesTab.first);
      await tester.pumpAndSettle();
    }

    final editButtons = find.byIcon(Icons.edit_outlined);
    if (editButtons.evaluate().isNotEmpty) {
      await tester.tap(editButtons.first);
      await tester.pumpAndSettle();
    }

    // Also pump ChequeManagementScreen
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeService.lightTheme,
        home: ChequeManagementScreen(settings: settings),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();

    FlutterError.onError = prevOnError;
    expect(errors, isEmpty);
  });

  testWidgets(
      'AppToast.of renders notifications at top-right and closes when X is tapped',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  AppToast.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Cash Register opened with Rs 50000.00'),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                },
                child: const Text('Trigger'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    final msgFinder = find.text('Cash Register opened with Rs 50000.00');
    expect(msgFinder, findsOneWidget);

    final pos = tester.getTopRight(msgFinder);
    expect(pos.dx, greaterThan(800));
    expect(pos.dy, lessThan(120));

    final closeFinder = find.byIcon(Icons.close);
    expect(closeFinder, findsOneWidget);
    await tester.tap(closeFinder);
    await tester.pumpAndSettle();

    expect(msgFinder, findsNothing);
  });

  testWidgets(
      'PosTerminalScreen always selects Walk-in Customer by default even when other customers exist',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(() async {
      await db.addContact(
        Contact(
          type: 'customer',
          name: 'Ijaz Ahmed',
          phone: '03475845483',
        ),
      );
    });

    final settings = BusinessSettings(
      businessName: 'Walk-in Default Test',
      currencySymbol: 'Rs',
      isConfigured: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PosTerminalScreen(settings: settings),
          ),
        ),
      ),
    );

    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
      if (find.text('Walk-in Customer').evaluate().isNotEmpty) {
        break;
      }
    }

    expect(find.text('Walk-in Customer'), findsWidgets);
    expect(find.text('Ijaz Ahmed'), findsNothing);
  });

  testWidgets(
      'UniversalPrintPreviewDialog renders readable preview text when only htmlContent is provided (Demand Sheet)',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = BusinessSettings(
      businessName: 'Alhamdullilah Solar Agency',
      currencySymbol: 'Rs',
      isConfigured: true,
    );
    final html = PrintService.generateDemandReorderSheetHtml(
      settings: settings,
      products: [
        Product(
          name: 'Logni Himo10x A Grade 750W',
          sku: 'PRD-5763',
          barcode: 'PRD-2026',
          purchasePrice: 20000,
          sellingPrice: 22500,
          stockQuantity: 0,
          alertQuantity: 5,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UniversalPrintPreviewDialog(
            title: 'Stock Reorder & Demand Sheet',
            htmlContent: html,
            defaultPaperSize: 'a4',
            settings: settings,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Logni Himo10x A Grade 750W'), findsOneWidget);
    expect(find.textContaining('PRD-5763'), findsOneWidget);
  });
}

class _ChildCallingSetActiveSettings extends StatefulWidget {
  final BusinessSettings settings;
  const _ChildCallingSetActiveSettings({required this.settings});

  @override
  State<_ChildCallingSetActiveSettings> createState() =>
      _ChildCallingSetActiveSettingsState();
}

class _ChildCallingSetActiveSettingsState
    extends State<_ChildCallingSetActiveSettings> {
  @override
  void initState() {
    super.initState();
    PosLocalization.setActiveSettings(widget.settings);
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Text('Active'));
  }
}
