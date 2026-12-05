import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:desktop_starter/models/models.dart';
import 'package:desktop_starter/services/auth_service.dart';
import 'package:desktop_starter/services/database_service.dart';
import 'package:desktop_starter/screens/main_shell.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  testWidgets('MainShell renders Smart POS header, sidebar and dashboard',
      (tester) async {
    AuthService.switchUser(User(
      id: 1,
      name: 'Admin User',
      username: 'admin',
      password: 'x',
      role: 'Superadmin',
    ));
    addTearDown(AuthService.logout);
    // Initialize in-memory database in runAsync
    await tester.runAsync(() async {
      await DatabaseService.initialize(customPath: inMemoryDatabasePath);
    });

    tester.view.physicalSize = const Size(1440, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = BusinessSettings(
      businessName: 'Smart POS Superstore',
      branchName: 'Main Branch',
      enableCardPayment: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(useMaterial3: true),
          home: MainShell(initialSettings: settings),
        ),
      ),
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump();

    // Verify Header Elements (Store name and POS button)
    expect(find.textContaining('Smart POS Superstore'), findsWidgets);
    expect(find.text('POS'), findsOneWidget);

    // Verify Navigation Sidebar Items (Screenshots 1-4)
    expect(find.text('Search menu...'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Products'), findsOneWidget);
    expect(find.text('Sell'), findsOneWidget);
    expect(find.text('Purchases'), findsOneWidget);
    expect(find.textContaining('Contacts'), findsWidgets);
    expect(find.text('Stock Transfers'), findsOneWidget);
    expect(find.text('Expenses'), findsOneWidget);
    expect(find.text('Reports'), findsWidgets);
    expect(find.text('Settings'), findsOneWidget);

    // Verify Dashboard Content (Privacy-first operational metrics)
    expect(find.textContaining('(Admin)'), findsOneWidget);
    expect(find.textContaining('Total Stock Quantity'), findsWidgets);
    expect(find.textContaining('Low Stock Products'), findsWidgets);
    expect(find.textContaining('Sales Last 30 Days'), findsWidgets);

    // Click on POS button in Header (navigates to POS terminal Screenshot 2)
    await tester.tap(find.text('POS'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pump();

    // Verify POS Terminal rendered (Screenshot 2)
    expect(find.textContaining('Cash'), findsWidgets);
    expect(find.textContaining('Multiple Pay'), findsOneWidget);
    expect(find.textContaining('Card'), findsWidgets);
    expect(find.text('TOTAL PAYABLE'), findsOneWidget);
  });
}
