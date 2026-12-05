import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' hide Category;
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:path/path.dart' as p;
import '../models/models.dart';
import 'app_logger.dart';
import 'database_service.dart';
import 'embedded_database_service.dart';

class MySqlService {
  static final ValueNotifier<bool> isMySqlOnline = ValueNotifier<bool>(false);
  static final ValueNotifier<String> connectionStatus =
      ValueNotifier<String>('Disconnected');
  static bool _isFlushing = false;

  /// Strictly validates a MySQL database/schema identifier to block SQL injection.
  static String sanitizeDbIdentifier(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'smartpos';
    if (!RegExp(r'^[a-zA-Z0-9_]{1,64}$').hasMatch(trimmed)) {
      throw FormatException(
        'Invalid MySQL database name "$trimmed". Only letters, digits, and underscores (max 64 chars) are allowed.',
      );
    }
    return trimmed;
  }

  static Future<bool> _databaseExists(
      MySQLConnection conn, String dbName) async {
    final safe = sanitizeDbIdentifier(dbName);
    final res = await conn.execute(
      'SELECT SCHEMA_NAME FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME = :dbName LIMIT 1',
      {'dbName': safe},
    );
    return res.rows.isNotEmpty;
  }

  static Future<void> _closeQuietly(
      MySQLConnection? conn, String context) async {
    if (conn == null) return;
    try {
      await conn.close();
    } catch (e, st) {
      AppLogger.warning(
          'MySqlService', 'Failed closing connection ($context)', e, st);
    }
  }

  static Future<void> _addMySqlColumnIfMissing(
    MySQLConnection conn,
    String table,
    String column,
    String columnDef,
  ) async {
    try {
      final safeTable = sanitizeDbIdentifier(table);
      final safeCol = sanitizeDbIdentifier(column);
      final cols =
          await conn.execute("SHOW COLUMNS FROM `$safeTable` LIKE '$safeCol'");
      if (cols.rows.isEmpty) {
        await conn.execute(
            "ALTER TABLE `$safeTable` ADD COLUMN `$safeCol` $columnDef");
        AppLogger.info(
            'MySqlService', 'Added MySQL column $safeTable.$safeCol');
      }
    } catch (e, st) {
      AppLogger.warning(
          'MySqlService', 'Failed ensuring MySQL column $table.$column', e, st);
    }
  }

  /// Normalizes host address so that 'localhost' or empty strings resolve directly to '127.0.0.1' on Windows
  static String normalizeHost(String host) {
    final h = host.trim();
    if (h.isEmpty || h.toLowerCase() == 'localhost') {
      return '127.0.0.1';
    }
    return h;
  }

  /// Scans all local drives (C:, D:, E:, F:, etc.) for Laragon, XAMPP, or standalone MySQL installations
  /// and automatically launches mysqld if it is not currently responding on port 3306.
  static Future<bool> tryAutoStartLocalMySql() async {
    if (!Platform.isWindows) return false;

    // 1. Quick probe to see if port 3306 is already actively listening
    try {
      final socket = await Socket.connect('127.0.0.1', 3306,
          timeout: const Duration(milliseconds: 350));
      await socket.close();
      return true; // MySQL is already online and responding!
    } catch (e) {
      // 3306 is not listening, proceed to scan all drives
      AppLogger.debug('MySqlService', 'Port 3306 not listening yet: $e');
    }

    const driveLetters = ['C', 'D', 'E', 'F', 'G'];
    final candidateDirs = <Directory>[];

    for (final drive in driveLetters) {
      // 1. Laragon MySQL bin folders (e.g. C:\laragon\bin\mysql\mysql-8.0.30-winx64, D:\laragon\bin\mysql\...)
      final laragonMysql = Directory('$drive:\\laragon\\bin\\mysql');
      if (laragonMysql.existsSync()) {
        try {
          for (final entity in laragonMysql.listSync()) {
            if (entity is Directory) {
              candidateDirs.add(entity);
            }
          }
        } catch (e, st) {
          AppLogger.warning(
              'MySqlService', 'Error scanning ${laragonMysql.path}', e, st);
        }
      }

      // 2. XAMPP MySQL bin folder
      final xamppMysql = Directory('$drive:\\xampp\\mysql');
      if (xamppMysql.existsSync()) {
        candidateDirs.add(xamppMysql);
      }

      // 3. Official MySQL Server in Program Files
      final progFiles = Directory('$drive:\\Program Files\\MySQL');
      if (progFiles.existsSync()) {
        try {
          for (final entity in progFiles.listSync()) {
            if (entity is Directory &&
                entity.path.toLowerCase().contains('server')) {
              candidateDirs.add(entity);
            }
          }
        } catch (e, st) {
          AppLogger.warning(
              'MySqlService', 'Error scanning ${progFiles.path}', e, st);
        }
      }

      // 4. Standalone drive-root mysql (e.g. C:\mysql, D:\mysql)
      final rootMysql = Directory('$drive:\\mysql');
      if (rootMysql.existsSync()) {
        candidateDirs.add(rootMysql);
      }
    }

    // Try starting mysqld from candidates
    for (final dir in candidateDirs) {
      final mysqld = File(p.join(dir.path, 'bin', 'mysqld.exe'));
      if (mysqld.existsSync()) {
        final myIni = File(p.join(dir.path, 'my.ini'));
        final args = <String>[];
        if (myIni.existsSync()) {
          args.add('--defaults-file=${myIni.path}');
        }
        args.add('--standalone');

        try {
          debugPrint(
              '[SmartPOS] Auto-starting MySQL engine from ${mysqld.path}...');
          await Process.start(
            mysqld.path,
            args,
            mode: ProcessStartMode.detached,
          );

          // Wait up to 3.5 seconds for MySQL port to open
          for (int i = 0; i < 7; i++) {
            await Future.delayed(const Duration(milliseconds: 500));
            try {
              final testSocket = await Socket.connect('127.0.0.1', 3306,
                  timeout: const Duration(milliseconds: 400));
              await testSocket.close();
              debugPrint(
                  '[SmartPOS] MySQL successfully started and responding on port 3306!');
              return true;
            } catch (e) {
              AppLogger.debug('MySqlService',
                  'Waiting for mysqld on 3306 (attempt ${i + 1}): $e');
            }
          }
        } catch (e) {
          debugPrint('[SmartPOS] Error launching mysqld: $e');
        }
      }
    }

    return false;
  }

  /// Ensures the appropriate local MySQL engine is running for [port]:
  /// - Port != 3306 (default 3307): starts SmartPOS's built-in EmbeddedDatabaseService.
  /// - Port == 3306: checks/starts external Laragon/XAMPP MySQL installation.
  static Future<bool> ensureLocalServerForPort(
    int port, {
    bool allowLanAccess = false,
  }) async {
    if (!Platform.isWindows) return false;
    if (port != 3306) {
      return EmbeddedDatabaseService.startServer(
        port: port,
        allowLanAccess: allowLanAccess,
      );
    }
    return tryAutoStartLocalMySql();
  }

  /// Test connection to MySQL server with authentication credentials
  static Future<Map<String, dynamic>> testConnection({
    required String host,
    required int port,
    required String user,
    required String password,
    String? databaseName,
  }) async {
    MySQLConnection? conn;
    try {
      final sw = Stopwatch()..start();
      final targetHost = normalizeHost(host);
      if (targetHost == '127.0.0.1') {
        await ensureLocalServerForPort(port);
      }

      final candidateCredentials = await _buildCredentialCandidates(
        targetHost: targetHost,
        port: port,
        user: user,
        password: password,
      );

      final sanitizedDb =
          (databaseName != null && databaseName.trim().isNotEmpty)
              ? sanitizeDbIdentifier(databaseName)
              : null;

      dynamic firstAuthError;
      dynamic lastAuthError;
      for (int i = 0; i < candidateCredentials.length; i++) {
        final cred = candidateCredentials[i];
        final currUser = cred['user']!;
        final currPass = cred['password']!;
        try {
          conn = await _connectMysql(
            host: targetHost,
            port: port,
            userName: currUser,
            password: currPass,
            databaseName: sanitizedDb,
          );
          sw.stop();
          isMySqlOnline.value = true;
          connectionStatus.value = 'Connected ($host:$port)';
          final usedStoredSecret = i > 0;
          final extraNote = usedStoredSecret
              ? ' (Authenticated via secured Embedded MySQL Credential Store)'
              : '';
          return {
            'success': true,
            'latencyMs': sw.elapsedMilliseconds,
            'resolvedUser': currUser,
            'resolvedPassword': currPass,
            'message':
                'Connected to MySQL server successfully (${sw.elapsedMilliseconds}ms)!$extraNote',
          };
        } catch (e) {
          if (i == 0) firstAuthError = e;
          lastAuthError = e;
          await _closeQuietly(conn, 'retry-cleanup');
          // If error is not auth access denied (1045), don't keep trying passwords
          if (!e.toString().contains('1045')) {
            break;
          }
        }
      }

      throw firstAuthError ?? lastAuthError ?? Exception('Connection failed');
    } catch (e) {
      isMySqlOnline.value = false;
      connectionStatus.value = 'Offline ($e)';
      String errorMsg = e.toString();
      if (errorMsg.contains('1045')) {
        if (password.isNotEmpty) {
          errorMsg +=
              '\nHint: Incorrect password for user "$user" on port $port. If using Built-in MySQL (port 3307), leave DB Password empty.';
        } else if (port == 3306) {
          errorMsg +=
              '\nHint: Laragon/XAMPP "root" has an empty password, which this MySQL client library cannot authenticate over TCP (it sends a non-empty auth token). Use Built-in MySQL on port 3307 (recommended), or set a password on Laragon (e.g. user "smartpos" / "smartpos123").';
        } else {
          errorMsg +=
              '\nHint: Built-in MySQL on port $port rejected the Credential Store password. Leave DB Password empty or enter the custom root password if you changed it.';
        }
      }
      return {
        'success': false,
        'latencyMs': 0,
        'message': 'MySQL Connection Failed: $errorMsg',
      };
    } finally {
      await _closeQuietly(conn, 'finally-cleanup');
    }
  }

  /// Automatically provisions the MySQL database and creates all required enterprise tables
  static Future<Map<String, dynamic>> initializeDatabaseAndTables({
    required String host,
    required int port,
    required String user,
    required String password,
    required String databaseName,
    BusinessSettings? initialSettings,
    User? initialAdminUser,
  }) async {
    MySQLConnection? conn;
    try {
      final safeDbName = sanitizeDbIdentifier(databaseName);
      final targetHost = normalizeHost(host);
      if (targetHost == '127.0.0.1') {
        await ensureLocalServerForPort(
          port,
          allowLanAccess: initialSettings?.isPrimaryServer ?? false,
        );
      }

      final candidateCredentials = await _buildCredentialCandidates(
        targetHost: targetHost,
        port: port,
        user: user,
        password: password,
      );

      String activeUser = user;
      String activePassword = password;
      bool connected = false;
      dynamic firstAuthError;
      dynamic lastAuthError;

      // Step 1: Connect to server without database to create target DB if missing
      for (int i = 0; i < candidateCredentials.length; i++) {
        final cred = candidateCredentials[i];
        try {
          conn = await _connectMysql(
            host: targetHost,
            port: port,
            userName: cred['user']!,
            password: cred['password']!,
          );
          activeUser = cred['user']!;
          activePassword = cred['password']!;
          connected = true;
          break;
        } catch (e) {
          if (i == 0) firstAuthError = e;
          lastAuthError = e;
          await _closeQuietly(conn, 'retry-cleanup');
          if (!e.toString().contains('1045')) {
            break;
          }
        }
      }

      if (!connected) {
        throw firstAuthError ??
            lastAuthError ??
            Exception('Could not connect to MySQL server');
      }

      await conn!.execute(
        'CREATE DATABASE IF NOT EXISTS `$safeDbName` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci',
      );
      await conn.close();

      // Step 2: Connect directly to the newly created / existing database
      conn = await _connectMysql(
        host: targetHost,
        port: port,
        userName: activeUser,
        password: activePassword,
        databaseName: safeDbName,
      );

      // Step 3: Run table migrations
      await _createTables(conn);

      // Step 4: Seed initial business settings and admin user if provided
      if (initialSettings != null) {
        final syncedSettings = initialSettings.copyWith(
          dbUser: activeUser,
          dbPassword: activePassword,
        );
        await _seedSettings(conn, syncedSettings);
      }
      if (initialAdminUser != null) {
        await _seedAdminUser(conn, initialAdminUser);
      }

      isMySqlOnline.value = true;
      connectionStatus.value = 'Active ($safeDbName @ $host:$port)';

      return {
        'success': true,
        'resolvedUser': activeUser,
        'resolvedPassword': activePassword,
        'message':
            'Database "$safeDbName" and all tables successfully initialized in MySQL!',
      };
    } catch (e) {
      isMySqlOnline.value = false;
      connectionStatus.value = 'Failed ($e)';
      debugPrint('MySqlService initializeDatabaseAndTables error: $e');
      String errorMsg = e.toString();
      if (errorMsg.contains('1045')) {
        if (password.isNotEmpty) {
          errorMsg +=
              '\nHint: Incorrect password for user "$user" on port $port. If using Built-in MySQL (port 3307), leave DB Password empty.';
        } else if (port == 3306) {
          errorMsg +=
              '\nHint: Laragon/XAMPP "root" has an empty password, which this MySQL client library cannot authenticate over TCP (it sends a non-empty auth token). Use Built-in MySQL on port 3307 (recommended), or set a password on Laragon (e.g. user "smartpos" / "smartpos123").';
        } else {
          errorMsg +=
              '\nHint: Built-in MySQL on port $port rejected the Credential Store password. Leave DB Password empty or enter the custom root password if you changed it.';
        }
      }
      return {
        'success': false,
        'message': 'MySQL Initialization Failed: $errorMsg',
      };
    } finally {
      await _closeQuietly(conn, 'finally-cleanup');
    }
  }

  static bool _isLoopbackHost(String host) {
    final h = host.trim().toLowerCase();
    return h == '127.0.0.1' || h == 'localhost' || h == '::1';
  }

  static Future<List<Map<String, String>>> _buildCredentialCandidates({
    required String targetHost,
    required int port,
    required String user,
    required String password,
  }) async {
    final cleanUser = user.isNotEmpty ? user : 'root';
    // For local built-in MySQL (e.g. port 3307) when UI password field is blank,
    // prioritize the CSPRNG secret managed by WindowsCredentialStore first so it
    // connects on the first handshake without triggering a 1045 retry.
    if (_isLoopbackHost(targetHost) &&
        port != 3306 &&
        cleanUser.toLowerCase() == 'root' &&
        password.isEmpty) {
      final stored = await EmbeddedDatabaseService.getStoredRootPassword();
      if (stored != null && stored.isNotEmpty) {
        return <Map<String, String>>[
          {'user': 'root', 'password': stored},
          {'user': cleanUser, 'password': ''},
        ];
      }
    }
    return <Map<String, String>>[
      {'user': cleanUser, 'password': password},
    ];
  }

  /// Opens a MySQL connection, preferring TLS on non-loopback hosts and falling back
  /// only when the remote LAN server does not support TLS handshakes.
  static Future<MySQLConnection> _connectMysql({
    required String host,
    required int port,
    required String userName,
    required String password,
    String? databaseName,
  }) async {
    final targetHost = normalizeHost(host);
    final sanitizedDb = (databaseName != null && databaseName.trim().isNotEmpty)
        ? sanitizeDbIdentifier(databaseName)
        : null;
    final preferTls = !_isLoopbackHost(targetHost);

    Future<MySQLConnection> attempt(bool secure) async {
      final conn = await MySQLConnection.createConnection(
        host: targetHost,
        port: port,
        userName: userName,
        password: password,
        databaseName: sanitizedDb,
        secure: secure,
      );
      await conn.connect();
      return conn;
    }

    if (!preferTls) {
      return attempt(false);
    }

    try {
      return await attempt(true);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      // Do not retry auth failures without TLS
      if (msg.contains('1045') || msg.contains('access denied')) {
        rethrow;
      }
      AppLogger.warning(
        'MySqlService',
        'TLS connection to $targetHost:$port failed ($e); falling back to plaintext LAN mode.',
      );
      return attempt(false);
    }
  }

  /// Connects to MySQL using explicit credentials or the local Credential Store secret.
  static Future<MySQLConnection> _connectWithFallback({
    required String host,
    required int port,
    required String user,
    required String password,
    String? databaseName,
  }) async {
    final targetHost = normalizeHost(host);
    if (targetHost == '127.0.0.1') {
      await ensureLocalServerForPort(port);
    }
    final sanitizedDb = (databaseName != null && databaseName.trim().isNotEmpty)
        ? sanitizeDbIdentifier(databaseName)
        : null;
    final candidateCreds = await _buildCredentialCandidates(
      targetHost: targetHost,
      port: port,
      user: user,
      password: password,
    );

    dynamic lastError;
    for (final cred in candidateCreds) {
      try {
        return await _connectMysql(
          host: targetHost,
          port: port,
          userName: cred['user']!,
          password: cred['password']!,
          databaseName: sanitizedDb,
        );
      } catch (e) {
        lastError = e;
        if (!e.toString().contains('1045')) {
          break;
        }
      }
    }
    throw lastError ?? Exception('Could not connect to MySQL');
  }

  /// Connect and synchronize pending offline SQLite records into MySQL
  static Future<void> connectAndSync({
    required BusinessSettings settings,
    required DatabaseService localDb,
  }) async {
    if (!settings.isMySql) return;

    final targetHost = normalizeHost(settings.dbHost);
    final resolvedPort = settings.dbPort > 0 ? settings.dbPort : 3307;
    if (targetHost == '127.0.0.1') {
      await ensureLocalServerForPort(
        resolvedPort,
        allowLanAccess: settings.isPrimaryServer,
      );
    }

    MySQLConnection? conn;
    try {
      final safeDbName = sanitizeDbIdentifier(settings.dbName);
      conn = await _connectWithFallback(
        host: targetHost,
        port: resolvedPort,
        user: settings.dbUser,
        password: settings.dbPassword,
      );
      isMySqlOnline.value = true;

      // Select database or alias safely
      String activeDb = safeDbName;
      if (!await _databaseExists(conn, safeDbName)) {
        final alias = safeDbName == 'smartpos' ? 'smart_pos_db' : 'smartpos';
        if (await _databaseExists(conn, alias)) {
          activeDb = alias;
        }
      }
      final safeActiveDb = sanitizeDbIdentifier(activeDb);
      await conn.execute('USE `$safeActiveDb`');
      connectionStatus.value = 'Connected ($activeDb)';

      // Auto-flush pending sync queue
      await flushPendingQueue(conn, localDb);
    } catch (e) {
      isMySqlOnline.value = false;
      connectionStatus.value = 'Offline ($e)';
      debugPrint('MySqlService background connectAndSync notice: $e');
    } finally {
      await _closeQuietly(conn, 'finally-cleanup');
    }
  }

  /// Checks whether the selected MySQL database has been provisioned and configured.
  /// If tables are dropped (e.g. by user in phpMyAdmin), this returns false so the app
  /// immediately detects the uninitialized state and triggers the setup wizard.
  static Future<bool> isMySqlDatabaseConfigured(
      BusinessSettings settings) async {
    if (!settings.isMySql) return true;

    final targetHost = normalizeHost(settings.dbHost);
    final resolvedPort = settings.dbPort > 0 ? settings.dbPort : 3307;
    if (targetHost == '127.0.0.1') {
      await ensureLocalServerForPort(
        resolvedPort,
        allowLanAccess: settings.isPrimaryServer,
      );
    }

    MySQLConnection? conn;
    try {
      final safeDbName = sanitizeDbIdentifier(settings.dbName);
      // Connect to server without database first so missing DB doesn't trigger handshake error
      conn = await _connectWithFallback(
        host: targetHost,
        port: resolvedPort,
        user: settings.dbUser,
        password: settings.dbPassword,
      );
      isMySqlOnline.value = true;

      // Check if target database or alias exists via parameterized INFORMATION_SCHEMA lookup
      String activeDb = safeDbName;
      if (!await _databaseExists(conn, safeDbName)) {
        final alias = safeDbName == 'smartpos' ? 'smart_pos_db' : 'smartpos';
        if (await _databaseExists(conn, alias)) {
          activeDb = alias;
        } else {
          connectionStatus.value =
              'Uninitialized (Database $safeDbName missing)';
          return false;
        }
      }

      final safeActiveDb = sanitizeDbIdentifier(activeDb);
      await conn.execute('USE `$safeActiveDb`');

      // Check if business_settings table exists
      final res = await conn.execute("SHOW TABLES LIKE 'business_settings'");
      if (res.rows.isEmpty) {
        connectionStatus.value = 'Uninitialized (0 tables in $activeDb)';
        return false;
      }

      final countRows =
          await conn.execute("SELECT id FROM `business_settings` LIMIT 1");
      if (countRows.rows.isEmpty) {
        return false;
      }

      connectionStatus.value = 'Active ($activeDb @ ${settings.dbHost})';
      return true;
    } catch (e) {
      debugPrint('MySqlService isMySqlDatabaseConfigured notice: $e');
      isMySqlOnline.value = false;
      connectionStatus.value = 'Offline ($e)';
      return false;
    } finally {
      await _closeQuietly(conn, 'finally-cleanup');
    }
  }

  /// Pulls all active records from MySQL into local SQLite database so that local cache
  /// is an exact mirror of the authoritative MySQL database.
  static Future<void> pullDataFromMySql({
    required BusinessSettings settings,
    required DatabaseService localDb,
  }) async {
    if (!settings.isMySql) return;

    final targetHost = normalizeHost(settings.dbHost);
    final resolvedPort = settings.dbPort > 0 ? settings.dbPort : 3307;
    if (targetHost == '127.0.0.1') {
      await ensureLocalServerForPort(
        resolvedPort,
        allowLanAccess: settings.isPrimaryServer,
      );
    }

    MySQLConnection? conn;
    await DatabaseService.runWithSyncSuppressed(() async {
      try {
        final safeDbName = sanitizeDbIdentifier(settings.dbName);
        conn = await _connectWithFallback(
          host: targetHost,
          port: resolvedPort,
          user: settings.dbUser,
          password: settings.dbPassword,
        );

        String activeDb = safeDbName;
        if (!await _databaseExists(conn!, safeDbName)) {
          final alias = safeDbName == 'smartpos' ? 'smart_pos_db' : 'smartpos';
          if (await _databaseExists(conn!, alias)) {
            activeDb = alias;
          }
        }
        final safeActiveDb = sanitizeDbIdentifier(activeDb);
        await conn!.execute('USE `$safeActiveDb`');

        final pendingSyncCount = await localDb.getPendingSyncCount();
        final isLocalPrimaryServer =
            settings.isPrimaryServer && _isLoopbackHost(targetHost);

        // Pull products (protecting local stock when pending local mutations exist
        // or when this machine is the primary local server with an embedded MySQL mirror)
        try {
          final prodRes = await conn!.execute("SELECT * FROM `products`");
          for (final row in prodRes.rows) {
            final m = row.assoc();
            final sku = (m['sku'] ?? '').toString().trim();
            final barcode = (m['barcode'] ?? '').toString().trim();
            if (sku.isEmpty && barcode.isEmpty) continue;

            final existing =
                await localDb.getProductByCode(sku.isNotEmpty ? sku : barcode);
            if (existing == null) {
              final p = Product(
                sku: sku,
                barcode: barcode.isNotEmpty ? barcode : sku,
                name: m['name'] ?? '',
                categoryName: m['category_name'] ?? 'General',
                brandName: m['brand_name'] ?? 'Standard',
                unit: m['unit'] ?? 'Pc',
                purchasePrice:
                    double.tryParse(m['purchase_price']?.toString() ?? '0') ??
                        0.0,
                sellingPrice:
                    double.tryParse(m['selling_price']?.toString() ?? '0') ??
                        0.0,
                stockQuantity:
                    double.tryParse(m['stock_quantity']?.toString() ?? '0') ??
                        0.0,
                alertQuantity:
                    double.tryParse(m['alert_quantity']?.toString() ?? '5') ??
                        5.0,
                batchNumber: m['batch_number'] ?? '',
                expiryDate: m['expiry_date'] ?? '',
                packSize:
                    double.tryParse(m['pack_size']?.toString() ?? '1') ?? 1.0,
                bonusMinQty:
                    double.tryParse(m['bonus_min_qty']?.toString() ?? '1') ??
                        1.0,
                bonusQty:
                    double.tryParse(m['bonus_qty']?.toString() ?? '0') ?? 0.0,
              );
              await localDb.addProduct(p);
            } else if (isLocalPrimaryServer) {
              // On the primary local server, SQLite holds the full multi-branch &
              // transactional ledger (purchases, product_locations, variations, batches).
              // Never overwrite local stock/prices with stale MySQL mirror rows; instead
              // reconcile MySQL to match local SQLite if drifted.
              final remoteStock =
                  double.tryParse(m['stock_quantity']?.toString() ?? '') ??
                      existing.stockQuantity;
              final remotePurchase =
                  double.tryParse(m['purchase_price']?.toString() ?? '') ??
                      existing.purchasePrice;
              final remoteSelling =
                  double.tryParse(m['selling_price']?.toString() ?? '') ??
                      existing.sellingPrice;
              if ((remoteStock - existing.stockQuantity).abs() > 0.0001 ||
                  (remotePurchase - existing.purchasePrice).abs() > 0.009 ||
                  (remoteSelling - existing.sellingPrice).abs() > 0.009) {
                await _applyPayloadToMySql(
                  conn!,
                  'product',
                  existing.toMap(),
                  action: 'update',
                );
              }
            } else if (pendingSyncCount == 0) {
              // Secondary LAN / remote terminal with clean local outbox: accept
              // authoritative server updates from MySQL.
              final p = existing.copyWith(
                sku: sku.isNotEmpty ? sku : existing.sku,
                barcode: barcode.isNotEmpty ? barcode : existing.barcode,
                name: m['name'] ?? existing.name,
                categoryName: m['category_name'] ?? existing.categoryName,
                brandName: m['brand_name'] ?? existing.brandName,
                unit: m['unit'] ?? existing.unit,
                purchasePrice:
                    double.tryParse(m['purchase_price']?.toString() ?? '') ??
                        existing.purchasePrice,
                sellingPrice:
                    double.tryParse(m['selling_price']?.toString() ?? '') ??
                        existing.sellingPrice,
                stockQuantity:
                    double.tryParse(m['stock_quantity']?.toString() ?? '') ??
                        existing.stockQuantity,
                alertQuantity:
                    double.tryParse(m['alert_quantity']?.toString() ?? '') ??
                        existing.alertQuantity,
                batchNumber: m['batch_number'] ?? existing.batchNumber,
                expiryDate: m['expiry_date'] ?? existing.expiryDate,
                packSize: double.tryParse(m['pack_size']?.toString() ?? '') ??
                    existing.packSize,
                bonusMinQty:
                    double.tryParse(m['bonus_min_qty']?.toString() ?? '') ??
                        existing.bonusMinQty,
                bonusQty: double.tryParse(m['bonus_qty']?.toString() ?? '') ??
                    existing.bonusQty,
              );
              await localDb.updateProduct(p);
            }
          }
        } catch (e, st) {
          AppLogger.warning(
              'MySqlService', 'Failed pulling products from MySQL', e, st);
        }

        // Pull contacts
        try {
          final contactRes = await conn!.execute("SELECT * FROM `contacts`");
          final existingContacts = await localDb.getContacts();
          for (final row in contactRes.rows) {
            final m = row.assoc();
            final name = (m['name'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            final type = (m['type'] ?? 'customer').toString();
            final match = existingContacts
                .where((c) =>
                    c.name.toLowerCase() == name.toLowerCase() &&
                    c.type == type)
                .firstOrNull;
            if (match == null) {
              final created = Contact(
                name: name,
                type: type,
                businessName: m['business_name']?.toString(),
                phone: (m['phone'] ?? '').toString(),
                email: (m['email'] ?? '').toString(),
                address: (m['address'] ?? '').toString(),
                balance:
                    double.tryParse(m['balance']?.toString() ?? '0') ?? 0.0,
              );
              await localDb.addContact(created);
              existingContacts.add(created);
            } else if (!isLocalPrimaryServer && pendingSyncCount == 0) {
              final updated = Contact.fromMap({
                ...match.toMap(),
                'customer_group_name': match.customerGroupName,
                'business_name':
                    m['business_name']?.toString() ?? match.businessName,
                'phone': (m['phone']?.toString().trim().isNotEmpty == true)
                    ? m['phone'].toString()
                    : match.phone,
                'email': (m['email']?.toString().trim().isNotEmpty == true)
                    ? m['email'].toString()
                    : match.email,
                'address': (m['address']?.toString().trim().isNotEmpty == true)
                    ? m['address'].toString()
                    : match.address,
                'balance': double.tryParse(m['balance']?.toString() ?? '') ??
                    match.balance,
              });
              await localDb.updateContact(updated);
            }
          }
        } catch (e, st) {
          AppLogger.warning(
              'MySqlService', 'Failed pulling contacts from MySQL', e, st);
        }

        // Pull categories
        try {
          final catRes = await conn!.execute("SELECT * FROM `categories`");
          final existingCats = await localDb.getCategories();
          for (final row in catRes.rows) {
            final m = row.assoc();
            final name = (m['name'] ?? '').toString().trim();
            if (name.isNotEmpty &&
                !existingCats
                    .any((c) => c.name.toLowerCase() == name.toLowerCase())) {
              final cat = Category(
                name: name,
                code: m['code'] ?? '',
                description: m['description'] ?? '',
              );
              await localDb.addCategory(cat);
              existingCats.add(cat);
            }
          }
        } catch (e, st) {
          AppLogger.warning(
              'MySqlService', 'Failed pulling categories from MySQL', e, st);
        }

        // Pull users
        try {
          final userRes = await conn!.execute("SELECT * FROM `users`");
          final existingUsers = await localDb.getUsers();
          for (final row in userRes.rows) {
            final m = row.assoc();
            final username = (m['username'] ?? '').toString().trim();
            if (username.isEmpty) continue;
            final match = existingUsers
                .where(
                    (u) => u.username.toLowerCase() == username.toLowerCase())
                .firstOrNull;
            if (match == null) {
              final created = User(
                name: m['name'] ?? 'User',
                username: username,
                password: m['password'] ?? '',
                email: m['email'] ?? '',
                phone: m['phone'] ?? '',
                role: m['role'] ?? 'cashier',
                status: m['status'] ?? 'active',
                branchId: int.tryParse(m['branch_id']?.toString() ?? '1') ?? 1,
                branchName: m['branch_name'] ?? 'Main Branch',
              );
              await localDb.addUser(created);
              existingUsers.add(created);
            } else if (!isLocalPrimaryServer && pendingSyncCount == 0) {
              final remotePass = (m['password'] ?? '').toString();
              final updated = match.copyWith(
                name: (m['name']?.toString().trim().isNotEmpty == true)
                    ? m['name'].toString()
                    : match.name,
                password: remotePass.isNotEmpty ? remotePass : match.password,
                email: m['email']?.toString() ?? match.email,
                phone: m['phone']?.toString() ?? match.phone,
                role: (m['role']?.toString().trim().isNotEmpty == true)
                    ? m['role'].toString()
                    : match.role,
                status: (m['status']?.toString().trim().isNotEmpty == true)
                    ? m['status'].toString()
                    : match.status,
              );
              await localDb.updateUser(updated);
            }
          }
        } catch (e, st) {
          AppLogger.warning(
              'MySqlService', 'Failed pulling users from MySQL', e, st);
        }
      } catch (e) {
        debugPrint('MySqlService pullDataFromMySql error: $e');
      } finally {
        await _closeQuietly(conn, 'finally-cleanup');
      }
    });
  }

  /// Pushes any pending sync queue items from SQLite into MySQL (serialized via mutex)
  static Future<int> flushPendingQueue(
      MySQLConnection conn, DatabaseService localDb) async {
    if (_isFlushing) return 0;
    _isFlushing = true;
    int totalSynced = 0;
    try {
      final settings = await localDb.getBusinessSettings();
      final preserveForCloud = settings.hasOnlineSync;
      for (int batchIdx = 0; batchIdx < 50; batchIdx++) {
        final pendingItems = await localDb.getPendingSyncItems(limit: 100);
        if (pendingItems.isEmpty) break;

        final syncedIds = <int>[];
        for (final item in pendingItems) {
          final id = item['id'] as int;
          try {
            final entityType = item['entity_type'] as String;
            final action = (item['action'] as String?) ?? 'create';
            final payloadJson = item['payload_json'] as String? ?? '{}';
            final payload = jsonDecode(payloadJson) as Map<String, dynamic>;

            await _applyPayloadToMySql(
              conn,
              entityType,
              payload,
              action: action,
            );
            syncedIds.add(id);
          } catch (e) {
            debugPrint('Failed to sync item $id to MySQL: $e');
            await localDb.syncRepo.recordSyncAttemptFailure([id], e.toString());
          }
        }

        if (syncedIds.isNotEmpty) {
          if (preserveForCloud) {
            await localDb.syncRepo.markSyncItemsMySqlSynced(syncedIds);
          } else {
            await localDb.markSyncItemsDone(syncedIds);
          }
          totalSynced += syncedIds.length;
        } else {
          // Avoid infinite loop if every item in this batch failed transiently
          break;
        }
        if (pendingItems.length < 100) break;
      }
      return totalSynced;
    } finally {
      _isFlushing = false;
    }
  }

  /// Push a live single entity change directly to MySQL, or leave it in SQLite queue
  static Future<void> pushSingleEntity({
    required BusinessSettings settings,
    required String entityType,
    required Map<String, dynamic> payload,
    String action = 'create',
  }) async {
    if (!settings.isMySql) return;

    MySQLConnection? conn;
    try {
      final safeDbName = sanitizeDbIdentifier(settings.dbName);
      conn = await _connectWithFallback(
        host: normalizeHost(settings.dbHost),
        port: settings.dbPort > 0 ? settings.dbPort : 3307,
        user: settings.dbUser,
        password: settings.dbPassword,
        databaseName: safeDbName,
      );
      await _applyPayloadToMySql(conn, entityType, payload, action: action);
      isMySqlOnline.value = true;
    } catch (e) {
      debugPrint(
          'Direct MySQL push for $entityType queued to offline buffer: $e');
      isMySqlOnline.value = false;
    } finally {
      await _closeQuietly(conn, 'finally-cleanup');
    }
  }

  static Future<void> _applyPayloadToMySql(
    MySQLConnection conn,
    String entityType,
    Map<String, dynamic> payload, {
    String action = 'create',
  }) async {
    switch (entityType) {
      case 'product':
        final sku = (payload['sku'] ?? '').toString();
        if (action == 'delete') {
          if (sku.isNotEmpty) {
            await conn.execute(
              'DELETE FROM `products` WHERE `sku` = :sku',
              {'sku': sku},
            );
          }
          break;
        }
        await conn.execute('''
          INSERT INTO `products` (
            `sku`, `barcode`, `name`, `category_name`, `brand_name`, `unit`,
            `purchase_price`, `selling_price`, `stock_quantity`, `alert_quantity`,
            `batch_number`, `expiry_date`, `pack_size`, `bonus_min_qty`, `bonus_qty`
          ) VALUES (
            :sku, :barcode, :name, :category, :brand, :unit,
            :purchasePrice, :sellingPrice, :stockQty, :alertQty,
            :batch, :expiry, :packSize, :bonusMinQty, :bonusQty
          ) ON DUPLICATE KEY UPDATE
            `barcode` = VALUES(`barcode`),
            `category_name` = VALUES(`category_name`),
            `brand_name` = VALUES(`brand_name`),
            `unit` = VALUES(`unit`),
            `name` = VALUES(`name`),
            `purchase_price` = VALUES(`purchase_price`),
            `selling_price` = VALUES(`selling_price`),
            `stock_quantity` = VALUES(`stock_quantity`),
            `alert_quantity` = VALUES(`alert_quantity`),
            `batch_number` = VALUES(`batch_number`),
            `expiry_date` = VALUES(`expiry_date`),
            `pack_size` = VALUES(`pack_size`),
            `bonus_min_qty` = VALUES(`bonus_min_qty`),
            `bonus_qty` = VALUES(`bonus_qty`),
            `updated_at` = NOW();
        ''', {
          'sku': sku,
          'barcode': payload['barcode'] ?? '',
          'name': payload['name'] ?? '',
          'category': payload['category_name'] ?? 'General',
          'brand': payload['brand_name'] ?? 'Standard',
          'unit': payload['unit'] ?? 'Pc',
          'purchasePrice':
              (payload['purchase_price'] as num?)?.toDouble() ?? 0.0,
          'sellingPrice': (payload['selling_price'] as num?)?.toDouble() ?? 0.0,
          'stockQty': (payload['stock_quantity'] as num?)?.toDouble() ?? 0.0,
          'alertQty': (payload['alert_quantity'] as num?)?.toDouble() ?? 5.0,
          'batch': payload['batch_number'] ?? '',
          'expiry': payload['expiry_date'] ?? '',
          'packSize': (payload['pack_size'] as num?)?.toDouble() ?? 1.0,
          'bonusMinQty': (payload['bonus_min_qty'] as num?)?.toDouble() ?? 1.0,
          'bonusQty': (payload['bonus_qty'] as num?)?.toDouble() ?? 0.0,
        });
        break;

      case 'sale':
        final saleData = payload['sale'] as Map<String, dynamic>? ?? payload;
        final invNo = (saleData['invoice_no'] ?? '').toString();
        if (invNo.isEmpty) break;

        final existingRes = await conn.execute(
          'SELECT `id` FROM `sales` WHERE `invoice_no` = :invNo LIMIT 1',
          {'invNo': invNo},
        );
        final alreadyExisted = existingRes.rows.isNotEmpty;

        if (action == 'delete') {
          if (alreadyExisted) {
            final existingId =
                int.tryParse(existingRes.rows.first.colAt(0) ?? '0') ?? 0;
            if (existingId > 0) {
              await conn.execute(
                'DELETE FROM `sale_items` WHERE `sale_id` = :saleId',
                {'saleId': existingId},
              );
              await conn.execute(
                'DELETE FROM `sales` WHERE `id` = :saleId',
                {'saleId': existingId},
              );
            }
          }
          break;
        }

        final res = await conn.execute('''
          INSERT INTO `sales` (
            `invoice_no`, `customer_name`, `subtotal`, `discount`, `tax_amount`,
            `total_amount`, `paid_amount`, `payment_method`, `payment_status`, `sale_status`, `note`
          ) VALUES (
            :invNo, :custName, :subtotal, :discount, :tax,
            :total, :paid, :payMethod, :payStatus, :saleStatus, :note
          ) ON DUPLICATE KEY UPDATE
            `customer_name` = VALUES(`customer_name`),
            `subtotal` = VALUES(`subtotal`),
            `discount` = VALUES(`discount`),
            `tax_amount` = VALUES(`tax_amount`),
            `total_amount` = VALUES(`total_amount`),
            `paid_amount` = VALUES(`paid_amount`),
            `payment_method` = VALUES(`payment_method`),
            `payment_status` = VALUES(`payment_status`),
            `sale_status` = VALUES(`sale_status`),
            `note` = VALUES(`note`),
            `updated_at` = NOW();
        ''', {
          'invNo': invNo,
          'custName': saleData['customer_name'] ?? 'Walk-in Customer',
          'subtotal': (saleData['subtotal'] as num?)?.toDouble() ?? 0.0,
          'discount': (saleData['discount'] as num?)?.toDouble() ?? 0.0,
          'tax': (saleData['tax_amount'] as num?)?.toDouble() ?? 0.0,
          'total': (saleData['total_amount'] as num?)?.toDouble() ?? 0.0,
          'paid': (saleData['paid_amount'] as num?)?.toDouble() ?? 0.0,
          'payMethod': saleData['payment_method'] ?? 'cash',
          'payStatus': saleData['payment_status'] ?? 'paid',
          'saleStatus': saleData['sale_status'] ?? 'final',
          'note': saleData['note'] ?? '',
        });

        int saleId = 0;
        if (alreadyExisted) {
          saleId = int.tryParse(existingRes.rows.first.colAt(0) ?? '0') ?? 0;
        } else if (res.lastInsertID > BigInt.zero) {
          saleId = res.lastInsertID.toInt();
        } else {
          final lookup = await conn.execute(
            'SELECT `id` FROM `sales` WHERE `invoice_no` = :invNo LIMIT 1',
            {'invNo': invNo},
          );
          if (lookup.rows.isNotEmpty) {
            saleId = int.tryParse(lookup.rows.first.colAt(0) ?? '0') ?? 0;
          }
        }

        final items = (payload['items'] ?? saleData['items']) as List<dynamic>?;
        if (saleId > 0 && items != null) {
          if (alreadyExisted) {
            await conn.execute(
              'DELETE FROM `sale_items` WHERE `sale_id` = :saleId',
              {'saleId': saleId},
            );
          }
          for (final rawItem in items) {
            final item = rawItem as Map<String, dynamic>;
            await conn.execute('''
              INSERT INTO `sale_items` (
                `sale_id`, `product_name`, `sku`, `batch_number`, `quantity`, `unit_price`, `subtotal`
              ) VALUES (
                :saleId, :pName, :sku, :batch, :qty, :price, :subtotal
              );
            ''', {
              'saleId': saleId,
              'pName': item['product_name'] ?? '',
              'sku': item['sku'] ?? '',
              'batch': item['batch_number'] ?? '',
              'qty': (item['quantity'] as num?)?.toDouble() ?? 1.0,
              'price': (item['unit_price'] as num?)?.toDouble() ?? 0.0,
              'subtotal': (item['subtotal'] as num?)?.toDouble() ?? 0.0,
            });

            // Only decrement MySQL stock once on initial final sale insert
            if (!alreadyExisted &&
                action == 'create' &&
                (saleData['sale_status'] ?? 'final') == 'final' &&
                item['sku'] != null &&
                (item['sku'] as String).isNotEmpty) {
              final rawQty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
              final bonusQty =
                  (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
              final unitMult =
                  (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
              final baseQty =
                  (rawQty + bonusQty) * (unitMult > 0 ? unitMult : 1.0);
              await conn.execute('''
                UPDATE `products` SET `stock_quantity` = `stock_quantity` - :qty WHERE `sku` = :sku;
              ''', {
                'qty': baseQty,
                'sku': item['sku'],
              });
            }
          }
        }
        break;

      case 'contact':
        if (action == 'delete') {
          final name = (payload['name'] ?? '').toString();
          if (name.isNotEmpty) {
            await conn.execute(
              'DELETE FROM `contacts` WHERE `name` = :name',
              {'name': name},
            );
          }
          break;
        }
        {
          final cType =
              (payload['type'] == 'supplier' || payload['type'] == 'both')
                  ? payload['type'].toString()
                  : 'customer';
          final cName = (payload['name'] ?? '').toString().trim();
          final cPhone = (payload['phone'] ?? '').toString().trim();
          final existing = await conn.execute(
            'SELECT `id` FROM `contacts` WHERE `name` = :name AND `type` = :type LIMIT 1',
            {'name': cName, 'type': cType},
          );
          if (existing.rows.isNotEmpty) {
            final existingId = existing.rows.first.assoc()['id'];
            await conn.execute('''
              UPDATE `contacts` SET
                `business_name` = :bizName,
                `phone` = :phone,
                `email` = :email,
                `address` = :addr,
                `balance` = :balance,
                `updated_at` = NOW()
              WHERE `id` = :id;
            ''', {
              'id': existingId,
              'bizName': payload['business_name'] ?? '',
              'phone': cPhone,
              'email': payload['email'] ?? '',
              'addr': payload['address'] ?? '',
              'balance': (payload['balance'] as num?)?.toDouble() ?? 0.0,
            });
          } else {
            await conn.execute('''
              INSERT INTO `contacts` (
                `type`, `name`, `business_name`, `phone`, `email`, `address`, `balance`
              ) VALUES (
                :type, :name, :bizName, :phone, :email, :addr, :balance
              );
            ''', {
              'type': cType,
              'name': cName,
              'bizName': payload['business_name'] ?? '',
              'phone': cPhone,
              'email': payload['email'] ?? '',
              'addr': payload['address'] ?? '',
              'balance': (payload['balance'] as num?)?.toDouble() ?? 0.0,
            });
          }
        }
        break;

      case 'purchase':
        final purchaseData =
            payload['purchase'] as Map<String, dynamic>? ?? payload;
        final refNo = (purchaseData['ref_no'] ?? payload['ref_no'] ?? '')
            .toString()
            .trim();
        if (refNo.isEmpty) break;
        if (action == 'delete') {
          await conn.execute(
            'DELETE FROM `purchases` WHERE `ref_no` = :refNo',
            {'refNo': refNo},
          );
          break;
        }
        if (action == 'update_status') {
          final nextStatus =
              (purchaseData['status'] ?? payload['status'] ?? 'received')
                  .toString()
                  .trim()
                  .toLowerCase();
          await conn.execute('''
            UPDATE `purchases`
            SET `status` = :status, `updated_at` = NOW()
            WHERE `ref_no` = :refNo;
          ''', {
            'status': nextStatus,
            'refNo': refNo,
          });
          break;
        }
        final existingPurRes = await conn.execute(
          'SELECT `id` FROM `purchases` WHERE `ref_no` = :refNo LIMIT 1',
          {'refNo': refNo},
        );
        final purchaseAlreadyExisted = existingPurRes.rows.isNotEmpty;
        final purchaseStatus = (purchaseData['status'] ?? 'received')
            .toString()
            .trim()
            .toLowerCase();
        await conn.execute('''
          INSERT INTO `purchases` (
            `ref_no`, `supplier_name`, `status`, `payment_status`, `total_amount`, `paid_amount`, `notes`
          ) VALUES (
            :refNo, :suppName, :status, :payStatus, :total, :paid, :notes
          ) ON DUPLICATE KEY UPDATE
            `status` = VALUES(`status`),
            `payment_status` = VALUES(`payment_status`),
            `total_amount` = VALUES(`total_amount`),
            `paid_amount` = VALUES(`paid_amount`),
            `notes` = VALUES(`notes`),
            `updated_at` = NOW();
        ''', {
          'refNo': refNo,
          'suppName': purchaseData['supplier_name'] ?? 'Supplier',
          'status': purchaseStatus,
          'payStatus': purchaseData['payment_status'] ?? 'paid',
          'total': (purchaseData['total_amount'] as num?)?.toDouble() ?? 0.0,
          'paid': (purchaseData['paid_amount'] as num?)?.toDouble() ?? 0.0,
          'notes': purchaseData['notes'] ?? purchaseData['note'] ?? '',
        });

        // Apply initial received stock & price update to MySQL products once per PO
        // (subsequent queued 'product' snapshots always enforce the exact authoritative values).
        if (!purchaseAlreadyExisted &&
            action == 'create' &&
            purchaseStatus == 'received' &&
            payload['items'] is List) {
          for (final rawItem in (payload['items'] as List)) {
            if (rawItem is! Map) continue;
            final item = Map<String, dynamic>.from(rawItem);
            final sku = (item['sku'] ?? '').toString().trim();
            if (sku.isEmpty) continue;
            final qty = (item['quantity'] as num?)?.toDouble() ?? 0.0;
            final bonusQty =
                (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
            final unitMult =
                (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
            final safeMult = unitMult > 0 ? unitMult : 1.0;
            final stockDelta = (qty + bonusQty) * safeMult;
            final unitCost = (item['purchase_price'] as num?)?.toDouble() ??
                (item['unit_cost'] as num?)?.toDouble();
            final baseCost = unitCost != null
                ? double.parse((unitCost / safeMult).toStringAsFixed(2))
                : null;
            final sellingPrice = (item['selling_price'] as num?)?.toDouble();
            if (stockDelta > 0 || baseCost != null || sellingPrice != null) {
              await conn.execute('''
                UPDATE `products`
                SET `stock_quantity` = `stock_quantity` + :delta,
                    `purchase_price` = CASE WHEN :baseCost > 0 THEN :baseCost ELSE `purchase_price` END,
                    `selling_price` = CASE WHEN :sellPrice > 0 THEN :sellPrice ELSE `selling_price` END,
                    `updated_at` = NOW()
                WHERE `sku` = :sku;
              ''', {
                'delta': stockDelta,
                'baseCost': baseCost ?? 0.0,
                'sellPrice': (sellingPrice != null && sellingPrice > 0)
                    ? sellingPrice
                    : 0.0,
                'sku': sku,
              });
            }
          }
        }
        break;

      case 'expense':
        final expData = payload['expense'] as Map<String, dynamic>? ?? payload;
        final expRef = (expData['ref_no'] ?? '').toString();
        if (action == 'delete') {
          if (expRef.isNotEmpty) {
            await conn.execute(
              'DELETE FROM `expenses` WHERE `ref_no` = :refNo',
              {'refNo': expRef},
            );
          }
          break;
        }
        if (expRef.isEmpty && (expData['category'] ?? '').toString().isEmpty) {
          break;
        }
        if (expRef.isNotEmpty) {
          await conn.execute(
            'DELETE FROM `expenses` WHERE `ref_no` = :refNo',
            {'refNo': expRef},
          );
        }
        await conn.execute('''
          INSERT INTO `expenses` (
            `location_id`, `title`, `payment_to`, `category`, `sub_category`,
            `amount`, `paid_amount`, `payment_status`, `ref_no`, `note`,
            `date`, `payment_method`, `expense_for_user`, `contact_id`,
            `contact_name`, `tax_rate`, `tax_name`, `document_path`,
            `is_refund`, `is_recurring`, `recurring_interval`, `recurring_unit`,
            `recurring_repetitions`
          ) VALUES (
            :locationId, :title, :paymentTo, :category, :subCategory,
            :amount, :paidAmount, :paymentStatus, :refNo, :note,
            :date, :paymentMethod, :expenseForUser, :contactId,
            :contactName, :taxRate, :taxName, :documentPath,
            :isRefund, :isRecurring, :recurringInterval, :recurringUnit,
            :recurringRepetitions
          );
        ''', {
          'locationId': (expData['location_id'] as num?)?.toInt() ?? 1,
          'title': expData['title'] ?? '',
          'paymentTo': expData['payment_to'] ?? '',
          'category': expData['category'] ?? 'General',
          'subCategory': expData['sub_category'] ?? '',
          'amount': (expData['amount'] as num?)?.toDouble() ?? 0.0,
          'paidAmount': (expData['paid_amount'] as num?)?.toDouble(),
          'paymentStatus': expData['payment_status'] ?? 'paid',
          'refNo': expRef.isNotEmpty ? expRef : null,
          'note': expData['note'] ?? '',
          'date': expData['date'] ?? DateTime.now().toIso8601String(),
          'paymentMethod': expData['payment_method'] ?? 'cash',
          'expenseForUser': expData['expense_for_user'] ?? '',
          'contactId': (expData['contact_id'] as num?)?.toInt(),
          'contactName': expData['contact_name'] ?? '',
          'taxRate': (expData['tax_rate'] as num?)?.toDouble() ?? 0.0,
          'taxName': expData['tax_name'] ?? '',
          'documentPath': expData['document_path'],
          'isRefund': (expData['is_refund'] as num?)?.toInt() ?? 0,
          'isRecurring': (expData['is_recurring'] as num?)?.toInt() ?? 0,
          'recurringInterval':
              (expData['recurring_interval'] as num?)?.toInt() ?? 0,
          'recurringUnit': expData['recurring_unit'] ?? 'Days',
          'recurringRepetitions':
              (expData['recurring_repetitions'] as num?)?.toInt(),
        });
        break;

      case 'sale_return':
        final retData = payload['return'] as Map<String, dynamic>? ?? payload;
        final retRef = (retData['ref_no'] ?? '').toString();
        if (retRef.isEmpty) break;
        final existingRet = await conn.execute(
          'SELECT `id` FROM `sale_returns` WHERE `ref_no` = :refNo LIMIT 1',
          {'refNo': retRef},
        );
        if (action == 'delete') {
          if (existingRet.rows.isNotEmpty) {
            final rid =
                int.tryParse(existingRet.rows.first.colAt(0) ?? '0') ?? 0;
            if (rid > 0) {
              await conn.execute(
                  'DELETE FROM `sale_return_items` WHERE `return_id` = :rid',
                  {'rid': rid});
              await conn.execute(
                  'DELETE FROM `sale_returns` WHERE `id` = :rid', {'rid': rid});
            }
          }
          break;
        }
        await conn.execute('''
          INSERT INTO `sale_returns` (
            `ref_no`, `sale_id`, `invoice_no`, `customer_id`, `customer_name`,
            `total_amount`, `refund_amount`, `refund_method`, `status`, `date`,
            `note`, `items_json`
          ) VALUES (
            :refNo, :saleId, :invoiceNo, :custId, :custName,
            :total, :refund, :refundMethod, :status, :date,
            :note, :itemsJson
          ) ON DUPLICATE KEY UPDATE
            `total_amount` = VALUES(`total_amount`),
            `refund_amount` = VALUES(`refund_amount`),
            `status` = VALUES(`status`),
            `note` = VALUES(`note`);
        ''', {
          'refNo': retRef,
          'saleId': (retData['sale_id'] as num?)?.toInt() ?? 0,
          'invoiceNo': retData['invoice_no'] ?? '',
          'custId': (retData['customer_id'] as num?)?.toInt(),
          'custName': retData['customer_name'] ?? 'Walk-in Customer',
          'total': (retData['total_amount'] as num?)?.toDouble() ?? 0.0,
          'refund': (retData['refund_amount'] as num?)?.toDouble() ?? 0.0,
          'refundMethod': retData['refund_method'] ?? 'cash',
          'status': retData['status'] ?? 'completed',
          'date': retData['date'] ?? DateTime.now().toIso8601String(),
          'note': retData['note'] ?? '',
          'itemsJson': retData['items_json'] ?? '[]',
        });
        break;

      case 'purchase_return':
        final prData = payload['return'] as Map<String, dynamic>? ?? payload;
        final prRef = (prData['ref_no'] ?? '').toString();
        if (prRef.isEmpty) break;
        final existingPr = await conn.execute(
          'SELECT `id` FROM `purchase_returns` WHERE `ref_no` = :refNo LIMIT 1',
          {'refNo': prRef},
        );
        if (action == 'delete') {
          if (existingPr.rows.isNotEmpty) {
            final rid =
                int.tryParse(existingPr.rows.first.colAt(0) ?? '0') ?? 0;
            if (rid > 0) {
              await conn.execute(
                  'DELETE FROM `purchase_return_items` WHERE `return_id` = :rid',
                  {'rid': rid});
              await conn.execute(
                  'DELETE FROM `purchase_returns` WHERE `id` = :rid',
                  {'rid': rid});
            }
          }
          break;
        }
        await conn.execute('''
          INSERT INTO `purchase_returns` (
            `ref_no`, `purchase_id`, `purchase_ref`, `supplier_id`, `supplier_name`,
            `total_amount`, `refund_amount`, `refund_method`, `status`, `date`,
            `note`, `items_json`
          ) VALUES (
            :refNo, :purchaseId, :purchaseRef, :suppId, :suppName,
            :total, :refund, :refundMethod, :status, :date,
            :note, :itemsJson
          ) ON DUPLICATE KEY UPDATE
            `total_amount` = VALUES(`total_amount`),
            `refund_amount` = VALUES(`refund_amount`),
            `status` = VALUES(`status`),
            `note` = VALUES(`note`);
        ''', {
          'refNo': prRef,
          'purchaseId': (prData['purchase_id'] as num?)?.toInt() ?? 0,
          'purchaseRef': prData['purchase_ref'] ?? '',
          'suppId': (prData['supplier_id'] as num?)?.toInt(),
          'suppName': prData['supplier_name'] ?? 'Supplier',
          'total': (prData['total_amount'] as num?)?.toDouble() ?? 0.0,
          'refund': (prData['refund_amount'] as num?)?.toDouble() ?? 0.0,
          'refundMethod': prData['refund_method'] ?? 'cash',
          'status': prData['status'] ?? 'completed',
          'date': prData['date'] ?? DateTime.now().toIso8601String(),
          'note': prData['note'] ?? '',
          'itemsJson': prData['items_json'] ?? '[]',
        });
        break;

      case 'payment_transaction':
        await _applyPaymentTransactionPayloadToMySql(conn, payload, action);
        break;

      case 'contact_payment':
        await _applyContactPaymentPayloadToMySql(conn, payload, action);
        break;

      case 'user':
        await _applyUserPayloadToMySql(conn, payload, action);
        break;

      case 'account_transaction':
        await _applyAccountTransactionPayloadToMySql(conn, payload, action);
        break;

      default:
        break;
    }
  }

  static Future<void> _applyPaymentTransactionPayloadToMySql(
    MySQLConnection conn,
    Map<String, dynamic> payload,
    String action,
  ) async {
    final txnType = (payload['transaction_type'] ?? 'sale').toString();
    final parentId = (payload['parent_id'] as num?)?.toInt();
    final contactId = (payload['contact_id'] as num?)?.toInt();
    final contactName = (payload['contact_name'] ?? '').toString();
    final paymentMethod = (payload['payment_method'] ?? 'cash').toString();
    final amount = (payload['amount'] as num?)?.toDouble() ?? 0.0;
    final txnDate = (payload['transaction_date'] ?? '').toString();
    final refNo = (payload['ref_no'] ?? '').toString();
    final chequeNum = (payload['cheque_number'] ?? '').toString();

    if (action == 'delete') {
      await conn.execute(
        '''DELETE FROM `payment_transactions`
           WHERE `transaction_type` = :txnType
             AND COALESCE(`parent_id`, -1) = :parentId
             AND `ref_no` = :refNo
             AND `transaction_date` = :txnDate''',
        {
          'txnType': txnType,
          'parentId': parentId ?? -1,
          'refNo': refNo,
          'txnDate': txnDate,
        },
      );
      return;
    }

    final existing = await conn.execute(
      '''SELECT `id` FROM `payment_transactions`
         WHERE `transaction_type` = :txnType
           AND COALESCE(`parent_id`, -1) = :parentId
           AND `ref_no` = :refNo
           AND `transaction_date` = :txnDate
           AND `cheque_number` = :chequeNum
         LIMIT 1''',
      {
        'txnType': txnType,
        'parentId': parentId ?? -1,
        'refNo': refNo,
        'txnDate': txnDate,
        'chequeNum': chequeNum,
      },
    );

    final params = <String, dynamic>{
      'txnType': txnType,
      'parentId': parentId,
      'contactId': contactId,
      'contactName': contactName,
      'paymentMethod': paymentMethod,
      'amount': amount,
      'accountId': (payload['account_id'] as num?)?.toInt(),
      'accountName': (payload['account_name'] ?? 'Cash Till').toString(),
      'txnDate': txnDate,
      'refNo': refNo,
      'note': (payload['note'] ?? '').toString(),
      'createdBy': (payload['created_by'] ?? 'Cashier').toString(),
      'createdAt': (payload['created_at'] ?? txnDate).toString(),
      'chequeNum': chequeNum,
      'bankName': (payload['bank_name'] ?? '').toString(),
      'chequeDueDate': (payload['cheque_due_date'] ?? '').toString(),
      'chequeStatus': (payload['cheque_status'] ?? '').toString(),
      'chequeClearedAt': (payload['cheque_cleared_at'] ?? '').toString(),
      'documentPath': (payload['document_path'] ?? '').toString(),
    };

    if (existing.rows.isNotEmpty) {
      final rowId = int.tryParse(existing.rows.first.colByName('id') ?? '');
      if (rowId != null) {
        params['rowId'] = rowId;
        await conn.execute('''
          UPDATE `payment_transactions` SET
            `contact_id` = :contactId,
            `contact_name` = :contactName,
            `payment_method` = :paymentMethod,
            `amount` = :amount,
            `account_id` = :accountId,
            `account_name` = :accountName,
            `note` = :note,
            `bank_name` = :bankName,
            `cheque_due_date` = :chequeDueDate,
            `cheque_status` = :chequeStatus,
            `cheque_cleared_at` = :chequeClearedAt,
            `document_path` = :documentPath
          WHERE `id` = :rowId
        ''', params);
        return;
      }
    }

    await conn.execute('''
      INSERT INTO `payment_transactions` (
        `transaction_type`, `parent_id`, `contact_id`, `contact_name`,
        `payment_method`, `amount`, `account_id`, `account_name`,
        `transaction_date`, `ref_no`, `note`, `created_by`, `created_at`,
        `cheque_number`, `bank_name`, `cheque_due_date`, `cheque_status`,
        `cheque_cleared_at`, `document_path`
      ) VALUES (
        :txnType, :parentId, :contactId, :contactName,
        :paymentMethod, :amount, :accountId, :accountName,
        :txnDate, :refNo, :note, :createdBy, :createdAt,
        :chequeNum, :bankName, :chequeDueDate, :chequeStatus,
        :chequeClearedAt, :documentPath
      )
    ''', params);
  }

  static Future<void> _applyContactPaymentPayloadToMySql(
    MySQLConnection conn,
    Map<String, dynamic> payload,
    String action,
  ) async {
    final contactId = (payload['contact_id'] as num?)?.toInt() ?? 0;
    final contactName = (payload['contact_name'] ?? '').toString();
    final paymentType = (payload['payment_type'] ?? 'receive').toString();
    final amount = (payload['amount'] as num?)?.toDouble() ?? 0.0;
    final date = (payload['date'] ?? '').toString();
    final refNo = (payload['ref_no'] ?? '').toString();

    if (action == 'delete') {
      await conn.execute(
        '''DELETE FROM `contact_payments`
           WHERE `contact_id` = :contactId
             AND `payment_type` = :paymentType
             AND `date` = :date
             AND `ref_no` = :refNo''',
        {
          'contactId': contactId,
          'paymentType': paymentType,
          'date': date,
          'refNo': refNo,
        },
      );
      return;
    }

    final existing = await conn.execute(
      '''SELECT `id` FROM `contact_payments`
         WHERE `contact_id` = :contactId
           AND `payment_type` = :paymentType
           AND `date` = :date
           AND `ref_no` = :refNo
           AND `amount` = :amount
         LIMIT 1''',
      {
        'contactId': contactId,
        'paymentType': paymentType,
        'date': date,
        'refNo': refNo,
        'amount': amount,
      },
    );

    final params = <String, dynamic>{
      'contactId': contactId,
      'contactName': contactName,
      'paymentType': paymentType,
      'amount': amount,
      'paymentMethod': (payload['payment_method'] ?? 'cash').toString(),
      'date': date,
      'refNo': refNo,
      'note': (payload['note'] ?? '').toString(),
      'repName': (payload['representative_name'] ?? '').toString(),
      'documentPath': (payload['document_path'] ?? '').toString(),
      'chequeNum': (payload['cheque_number'] ?? '').toString(),
      'bankName': (payload['bank_name'] ?? '').toString(),
      'chequeDueDate': (payload['cheque_due_date'] ?? '').toString(),
      'chequeStatus': (payload['cheque_status'] ?? '').toString(),
    };

    if (existing.rows.isNotEmpty) {
      final rowId = int.tryParse(existing.rows.first.colByName('id') ?? '');
      if (rowId != null) {
        params['rowId'] = rowId;
        await conn.execute('''
          UPDATE `contact_payments` SET
            `contact_name` = :contactName,
            `payment_method` = :paymentMethod,
            `note` = :note,
            `representative_name` = :repName,
            `document_path` = :documentPath,
            `cheque_number` = :chequeNum,
            `bank_name` = :bankName,
            `cheque_due_date` = :chequeDueDate,
            `cheque_status` = :chequeStatus
          WHERE `id` = :rowId
        ''', params);
        return;
      }
    }

    await conn.execute('''
      INSERT INTO `contact_payments` (
        `contact_id`, `contact_name`, `payment_type`, `amount`,
        `payment_method`, `date`, `ref_no`, `note`, `representative_name`,
        `document_path`, `cheque_number`, `bank_name`,
        `cheque_due_date`, `cheque_status`
      ) VALUES (
        :contactId, :contactName, :paymentType, :amount,
        :paymentMethod, :date, :refNo, :note, :repName,
        :documentPath, :chequeNum, :bankName,
        :chequeDueDate, :chequeStatus
      )
    ''', params);
  }

  static Future<void> _applyUserPayloadToMySql(
    MySQLConnection conn,
    Map<String, dynamic> payload,
    String action,
  ) async {
    final username = (payload['username'] ?? '').toString().trim();
    final userId = (payload['id'] as num?)?.toInt();

    if (action == 'delete') {
      if (username.isNotEmpty) {
        await conn.execute(
          'DELETE FROM `users` WHERE `username` = :username',
          {'username': username},
        );
      } else if (userId != null) {
        await conn.execute(
          'DELETE FROM `users` WHERE `id` = :id',
          {'id': userId},
        );
      }
      return;
    }

    if (username.isEmpty) return;

    int toIntFlag(dynamic v, {int fallback = 0}) {
      if (v is bool) return v ? 1 : 0;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '') ?? fallback;
    }

    await conn.execute('''
      INSERT INTO `users` (
        `name`, `username`, `password`, `email`, `role`, `role_id`, `status`,
        `branch_id`, `branch_name`, `phone`, `can_edit_price`, `can_give_discount`,
        `max_discount_percent`, `can_view_cost_price`, `can_delete_sale`,
        `can_process_return`, `can_access_khata`, `can_access_inventory`,
        `can_access_reports`, `can_access_settings`, `can_manage_users`,
        `permissions`, `must_change_password`, `failed_login_attempts`,
        `locked_until`, `password_changed_at`
      ) VALUES (
        :name, :username, :password, :email, :role, :roleId, :status,
        :branchId, :branchName, :phone, :canEditPrice, :canGiveDiscount,
        :maxDiscountPercent, :canViewCostPrice, :canDeleteSale,
        :canProcessReturn, :canAccessKhata, :canAccessInventory,
        :canAccessReports, :canAccessSettings, :canManageUsers,
        :permissions, :mustChangePassword, :failedLoginAttempts,
        :lockedUntil, :passwordChangedAt
      ) ON DUPLICATE KEY UPDATE
        `name` = VALUES(`name`),
        `password` = COALESCE(NULLIF(VALUES(`password`), ''), `password`),
        `email` = VALUES(`email`),
        `role` = VALUES(`role`),
        `role_id` = VALUES(`role_id`),
        `status` = VALUES(`status`),
        `branch_id` = VALUES(`branch_id`),
        `branch_name` = VALUES(`branch_name`),
        `phone` = VALUES(`phone`),
        `can_edit_price` = VALUES(`can_edit_price`),
        `can_give_discount` = VALUES(`can_give_discount`),
        `max_discount_percent` = VALUES(`max_discount_percent`),
        `can_view_cost_price` = VALUES(`can_view_cost_price`),
        `can_delete_sale` = VALUES(`can_delete_sale`),
        `can_process_return` = VALUES(`can_process_return`),
        `can_access_khata` = VALUES(`can_access_khata`),
        `can_access_inventory` = VALUES(`can_access_inventory`),
        `can_access_reports` = VALUES(`can_access_reports`),
        `can_access_settings` = VALUES(`can_access_settings`),
        `can_manage_users` = VALUES(`can_manage_users`),
        `permissions` = VALUES(`permissions`),
        `must_change_password` = VALUES(`must_change_password`),
        `failed_login_attempts` = VALUES(`failed_login_attempts`),
        `locked_until` = VALUES(`locked_until`),
        `password_changed_at` = VALUES(`password_changed_at`),
        `updated_at` = NOW()
    ''', {
      'name': (payload['name'] ?? '').toString(),
      'username': username,
      'password': (payload['password'] ?? '').toString(),
      'email': (payload['email'] ?? '').toString(),
      'role': (payload['role'] ?? 'salesman').toString(),
      'roleId': (payload['role_id'] as num?)?.toInt(),
      'status': (payload['status'] ?? 'active').toString(),
      'branchId': (payload['branch_id'] as num?)?.toInt() ?? 1,
      'branchName': (payload['branch_name'] ?? 'Main Branch HQ').toString(),
      'phone': (payload['phone'] ?? '').toString(),
      'canEditPrice': toIntFlag(payload['can_edit_price']),
      'canGiveDiscount': toIntFlag(payload['can_give_discount'], fallback: 1),
      'maxDiscountPercent':
          (payload['max_discount_percent'] as num?)?.toDouble() ?? 5.0,
      'canViewCostPrice': toIntFlag(payload['can_view_cost_price']),
      'canDeleteSale': toIntFlag(payload['can_delete_sale']),
      'canProcessReturn': toIntFlag(payload['can_process_return']),
      'canAccessKhata': toIntFlag(payload['can_access_khata'], fallback: 1),
      'canAccessInventory': toIntFlag(payload['can_access_inventory']),
      'canAccessReports': toIntFlag(payload['can_access_reports']),
      'canAccessSettings': toIntFlag(payload['can_access_settings']),
      'canManageUsers': toIntFlag(payload['can_manage_users']),
      'permissions': (payload['permissions'] ?? '').toString(),
      'mustChangePassword': toIntFlag(payload['must_change_password']),
      'failedLoginAttempts':
          (payload['failed_login_attempts'] as num?)?.toInt() ?? 0,
      'lockedUntil': payload['locked_until']?.toString(),
      'passwordChangedAt': payload['password_changed_at']?.toString(),
    });
  }

  static Future<void> _applyAccountTransactionPayloadToMySql(
    MySQLConnection conn,
    Map<String, dynamic> payload,
    String action,
  ) async {
    final accountId = (payload['account_id'] as num?)?.toInt() ?? 0;
    final type = (payload['type'] ?? '').toString();
    final subType = (payload['sub_type'] ?? 'purchase').toString();
    final amount = (payload['amount'] as num?)?.toDouble() ?? 0.0;
    final refNo = (payload['ref_no'] ?? '').toString();
    final opDate = (payload['operation_date'] ?? '').toString();
    final createdAt = (payload['created_at'] ?? opDate).toString();

    if (action == 'delete') {
      await conn.execute(
        '''DELETE FROM `account_transactions`
           WHERE `account_id` = :accountId
             AND `type` = :type
             AND `sub_type` = :subType
             AND `operation_date` = :opDate
             AND `ref_no` = :refNo''',
        {
          'accountId': accountId,
          'type': type,
          'subType': subType,
          'opDate': opDate,
          'refNo': refNo,
        },
      );
      return;
    }

    final existing = await conn.execute(
      '''SELECT `id` FROM `account_transactions`
         WHERE `account_id` = :accountId
           AND `type` = :type
           AND `sub_type` = :subType
           AND `operation_date` = :opDate
           AND `ref_no` = :refNo
           AND `amount` = :amount
         LIMIT 1''',
      {
        'accountId': accountId,
        'type': type,
        'subType': subType,
        'opDate': opDate,
        'refNo': refNo,
        'amount': amount,
      },
    );

    final params = <String, dynamic>{
      'accountId': accountId,
      'type': type,
      'subType': subType,
      'amount': amount,
      'refNo': refNo,
      'opDate': opDate,
      'note': (payload['note'] ?? '').toString(),
      'transactionId': (payload['transaction_id'] as num?)?.toInt(),
      'txnPaymentId': (payload['transaction_payment_id'] as num?)?.toInt(),
      'transferTxnId': (payload['transfer_transaction_id'] as num?)?.toInt(),
      'createdBy': (payload['created_by'] ?? 'System').toString(),
      'deletedAt': payload['deleted_at']?.toString(),
      'createdAt': createdAt,
    };

    if (existing.rows.isNotEmpty) {
      final rowId = int.tryParse(existing.rows.first.colByName('id') ?? '');
      if (rowId != null) {
        params['rowId'] = rowId;
        await conn.execute('''
          UPDATE `account_transactions` SET
            `note` = :note,
            `deleted_at` = :deletedAt
          WHERE `id` = :rowId
        ''', params);
        return;
      }
    }

    await conn.execute('''
      INSERT INTO `account_transactions` (
        `account_id`, `type`, `sub_type`, `amount`, `ref_no`,
        `operation_date`, `note`, `transaction_id`,
        `transaction_payment_id`, `transfer_transaction_id`,
        `created_by`, `deleted_at`, `created_at`
      ) VALUES (
        :accountId, :type, :subType, :amount, :refNo,
        :opDate, :note, :transactionId,
        :txnPaymentId, :transferTxnId,
        :createdBy, :deletedAt, :createdAt
      )
    ''', params);
  }

  /// Pushes all locally seeded categories, brands, units, contacts, and products directly to MySQL tables
  static Future<void> syncAllLocalCatalogToMySql({
    required BusinessSettings settings,
    required DatabaseService localDb,
  }) async {
    if (!settings.isMySql) return;
    MySQLConnection? conn;
    await DatabaseService.runWithSyncSuppressed(() async {
      try {
        final safeDbName = settings.dbName.trim().isNotEmpty
            ? settings.dbName.trim()
            : 'smartpos';
        final targetHost = normalizeHost(settings.dbHost);
        conn = await _connectWithFallback(
          host: targetHost,
          port: settings.dbPort > 0 ? settings.dbPort : 3307,
          user: settings.dbUser,
          password: settings.dbPassword,
          databaseName: safeDbName,
        );

        // 1. Sync Categories
        try {
          final categories = await localDb.getCategories();
          for (final cat in categories) {
            try {
              await conn!.execute('''
                INSERT INTO `categories` (`name`, `code`, `description`)
                VALUES (:name, :code, :description)
                ON DUPLICATE KEY UPDATE `code` = VALUES(`code`), `description` = VALUES(`description`)
              ''', {
                'name': cat.name,
                'code': cat.code.isNotEmpty ? cat.code : 'CAT',
                'description': cat.description ?? '',
              });
            } catch (e) {
              debugPrint('Notice syncing category ${cat.name} to MySQL: $e');
            }
          }
        } catch (e) {
          debugPrint('Category query failed during MySQL seed: $e');
        }

        // 2. Sync Brands
        try {
          final brands = await localDb.getBrands();
          for (final b in brands) {
            try {
              await conn!.execute('''
                INSERT INTO `brands` (`name`, `description`)
                VALUES (:name, :desc)
                ON DUPLICATE KEY UPDATE `description` = VALUES(`description`)
              ''', {
                'name': b.name,
                'desc': b.description ?? '',
              });
            } catch (e) {
              debugPrint('Notice syncing brand ${b.name} to MySQL: $e');
            }
          }
        } catch (e) {
          debugPrint('Brand query failed during MySQL seed: $e');
        }

        // 3. Sync Units
        try {
          final units = await localDb.getUnits();
          for (final u in units) {
            try {
              final existing = await conn!.execute(
                "SELECT id FROM `units` WHERE `short_name` = :short OR `actual_name` = :actual LIMIT 1",
                {'short': u.shortName, 'actual': u.actualName},
              );
              if (existing.rows.isEmpty) {
                await conn!.execute('''
                  INSERT INTO `units` (`actual_name`, `short_name`, `allow_decimal`, `base_unit_multiplier`)
                  VALUES (:actual, :short, :allowDec, :multiplier)
                ''', {
                  'actual': u.actualName,
                  'short': u.shortName,
                  'allowDec': u.allowDecimal ? 1 : 0,
                  'multiplier': u.baseUnitMultiplier,
                });
              }
            } catch (e) {
              debugPrint('Notice syncing unit ${u.actualName} to MySQL: $e');
            }
          }
        } catch (e) {
          debugPrint('Unit query failed during MySQL seed: $e');
        }

        // 4. Sync Contacts
        try {
          final contacts = await localDb.getContacts();
          for (final c in contacts) {
            try {
              final cType = (c.type == 'supplier' || c.type == 'both')
                  ? c.type
                  : 'customer';
              final existing = await conn!.execute(
                "SELECT id FROM `contacts` WHERE `name` = :name AND `type` = :type LIMIT 1",
                {'name': c.name, 'type': cType},
              );
              if (existing.rows.isEmpty) {
                await conn!.execute('''
                  INSERT INTO `contacts` (
                    `type`, `name`, `business_name`, `phone`, `email`, `address`, `balance`, `credit_limit`
                  ) VALUES (
                    :type, :name, :bizName, :phone, :email, :addr, :balance, :creditLimit
                  )
                ''', {
                  'type': cType,
                  'name': c.name,
                  'bizName': c.businessName ?? '',
                  'phone': c.phone,
                  'email': c.email,
                  'addr': c.address,
                  'balance': c.balance,
                  'creditLimit': c.creditLimit,
                });
              }
            } catch (e) {
              debugPrint('Notice syncing contact ${c.name} to MySQL: $e');
            }
          }
        } catch (e) {
          debugPrint('Contact query failed during MySQL seed: $e');
        }

        // 5. Sync Products
        try {
          final products = await localDb.getProducts();
          for (final p in products) {
            try {
              await conn!.execute('''
                INSERT INTO `products` (
                  `sku`, `barcode`, `name`, `category_name`, `brand_name`, `unit`,
                  `purchase_price`, `selling_price`, `stock_quantity`, `alert_quantity`,
                  `batch_number`, `expiry_date`, `pack_size`, `bonus_min_qty`, `bonus_qty`
                ) VALUES (
                  :sku, :barcode, :name, :category, :brand, :unit,
                  :purchasePrice, :sellingPrice, :stockQty, :alertQty,
                  :batch, :expiry, :packSize, :bonusMinQty, :bonusQty
                ) ON DUPLICATE KEY UPDATE
                  `name` = VALUES(`name`),
                  `category_name` = VALUES(`category_name`),
                  `brand_name` = VALUES(`brand_name`),
                  `unit` = VALUES(`unit`),
                  `purchase_price` = VALUES(`purchase_price`),
                  `selling_price` = VALUES(`selling_price`),
                  `stock_quantity` = VALUES(`stock_quantity`),
                  `alert_quantity` = VALUES(`alert_quantity`),
                  `batch_number` = VALUES(`batch_number`),
                  `expiry_date` = VALUES(`expiry_date`),
                  `pack_size` = VALUES(`pack_size`),
                  `bonus_min_qty` = VALUES(`bonus_min_qty`),
                  `bonus_qty` = VALUES(`bonus_qty`),
                  `updated_at` = NOW()
              ''', {
                'sku': p.sku,
                'barcode': p.barcode.isNotEmpty ? p.barcode : p.sku,
                'name': p.name,
                'category': p.categoryName,
                'brand': p.brandName,
                'unit': p.unit,
                'purchasePrice': p.purchasePrice,
                'sellingPrice': p.sellingPrice,
                'stockQty': p.stockQuantity,
                'alertQty': p.alertQuantity,
                'batch': p.batchNumber ?? '',
                'expiry': p.expiryDate ?? '',
                'packSize': p.packSize,
                'bonusMinQty': p.bonusMinQty,
                'bonusQty': p.bonusQty,
              });
            } catch (e) {
              debugPrint('Notice syncing product ${p.name} to MySQL: $e');
            }
          }
          debugPrint(
              'MySqlService syncAllLocalCatalogToMySql completed: ${products.length} products synced to MySQL.');
        } catch (e) {
          debugPrint('Product query failed during MySQL seed: $e');
        }
      } catch (e) {
        debugPrint('Failed to sync local catalog to MySQL: $e');
      } finally {
        await _closeQuietly(conn, 'finally-cleanup');
      }
    });
  }

  /// Seeds realistic initial commercial catalog into MySQL tables
  static Future<void> seedStarterDataToMySql({
    required String host,
    required int port,
    required String user,
    required String password,
    required String databaseName,
    required String businessType,
  }) async {
    MySQLConnection? conn;
    try {
      final safeDbName =
          databaseName.trim().isEmpty ? 'smartpos' : databaseName.trim();
      conn = await _connectWithFallback(
        host: normalizeHost(host),
        port: port,
        user: user,
        password: password,
        databaseName: safeDbName,
      );

      // Seed categories
      try {
        await conn.execute('''
          INSERT INTO `categories` (`name`, `code`, `description`) VALUES
          ('Antibiotics & Medications', 'CAT-MED', 'Prescription pharmaceutical drugs'),
          ('OTC Medicines', 'CAT-OTC', 'Over the counter healthcare products'),
          ('General Merchandise', 'CAT-GEN', 'Everyday store goods')
          ON DUPLICATE KEY UPDATE `code` = VALUES(`code`)
        ''');
      } catch (e, st) {
        AppLogger.warning(
            'MySqlService', 'Starter categories seed notice', e, st);
      }

      // Seed brands
      try {
        await conn.execute('''
          INSERT INTO `brands` (`name`, `description`) VALUES
          ('GSK', 'GlaxoSmithKline Pharmaceuticals'),
          ('Abbott', 'Abbott Healthcare'),
          ('Getz Pharma', 'Getz Formulations')
          ON DUPLICATE KEY UPDATE `description` = VALUES(`description`)
        ''');
      } catch (e, st) {
        AppLogger.warning('MySqlService', 'Starter brands seed notice', e, st);
      }

      // Seed units
      try {
        await conn.execute('''
          INSERT INTO `units` (`actual_name`, `short_name`, `allow_decimal`, `base_unit_multiplier`) VALUES
          ('Piece', 'Pc', 0, 1.00),
          ('Box', 'Box', 0, 10.00),
          ('Strip', 'Strip', 0, 1.00)
        ''');
      } catch (e, st) {
        AppLogger.warning('MySqlService', 'Starter units seed notice', e, st);
      }

      // Seed starter products
      try {
        await conn.execute('''
          INSERT INTO `products` (
            `sku`, `barcode`, `name`, `category_name`, `brand_name`, `unit`,
            `purchase_price`, `selling_price`, `stock_quantity`, `alert_quantity`,
            `batch_number`, `expiry_date`, `pack_size`
          ) VALUES
          ('MED-PAN-500', '896400010011', 'Panadol 500mg Tablets (Box of 200)', 'OTC Medicines', 'GSK', 'Box', 480.00, 600.00, 50.00, 10.00, 'B-9281', '2027-12-31', 1.0),
          ('MED-AUG-625', '896400010022', 'Augmentin 625mg Tablets', 'Antibiotics & Medications', 'GSK', 'Strip', 210.00, 260.00, 80.00, 15.00, 'B-4819', '2028-06-30', 1.0),
          ('MED-DIS-300', '896400010033', 'Disprin Soluble 300mg', 'OTC Medicines', 'Reckitt', 'Strip', 45.00, 60.00, 120.00, 20.00, 'B-7712', '2027-09-30', 1.0),
          ('MED-BRU-400', '896400010044', 'Brufen 400mg Tablets', 'Antibiotics & Medications', 'Abbott', 'Box', 180.00, 230.00, 65.00, 12.00, 'B-3321', '2027-11-30', 1.0)
          ON DUPLICATE KEY UPDATE `name` = VALUES(`name`)
        ''');
      } catch (e, st) {
        AppLogger.warning(
            'MySqlService', 'Starter products seed notice', e, st);
      }

      // Seed starter walk-in customer
      try {
        await conn.execute('''
          INSERT INTO `contacts` (`type`, `name`, `business_name`, `phone`, `email`, `balance`)
          VALUES ('customer', 'Walk-in Customer', 'Cash Retail Customer', '+92 300 0000000', 'walkin@smartpos.com', 0.00)
        ''');
      } catch (e, st) {
        AppLogger.warning(
            'MySqlService', 'Starter walk-in customer seed notice', e, st);
      }

      debugPrint('MySqlService starter catalog seeded successfully!');
    } catch (e) {
      debugPrint('Failed to seed starter data to MySQL: $e');
    } finally {
      await _closeQuietly(conn, 'finally-cleanup');
    }
  }

  static Future<void> _createTables(MySQLConnection conn) async {
    // 1. business_locations
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `business_locations` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `location_id` VARCHAR(50) NOT NULL UNIQUE,
        `name` VARCHAR(150) NOT NULL,
        `landmark` VARCHAR(255) NULL,
        `city` VARCHAR(100) NULL,
        `state` VARCHAR(100) NULL,
        `country` VARCHAR(100) DEFAULT 'Pakistan',
        `zip_code` VARCHAR(20) NULL,
        `mobile` VARCHAR(50) NULL,
        `email` VARCHAR(100) NULL,
        `invoice_scheme` VARCHAR(50) DEFAULT 'INV-',
        `is_active` TINYINT(1) DEFAULT 1,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 2. business_settings
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `business_settings` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `business_name` VARCHAR(200) NOT NULL DEFAULT 'Smart POS Enterprise',
        `branch_name` VARCHAR(200) NOT NULL DEFAULT 'Main Branch HQ',
        `currency_symbol` VARCHAR(10) NOT NULL DEFAULT 'Rs',
        `currency_code` VARCHAR(10) NOT NULL DEFAULT 'PKR',
        `default_tax_rate` DECIMAL(5,2) DEFAULT 0.00,
        `phone` VARCHAR(50) NULL,
        `email` VARCHAR(100) NULL,
        `address` TEXT NULL,
        `invoice_prefix` VARCHAR(20) DEFAULT 'INV-',
        `receipt_footer` TEXT NULL,
        `purchase_key` TEXT NULL,
        `business_type` VARCHAR(50) DEFAULT 'general',
        `is_configured` TINYINT(1) DEFAULT 1,
        `sync_mode` VARCHAR(20) DEFAULT 'offline',
        `enabled_modules` TEXT NULL,
        `setup_disabled_modules` TEXT NULL,
        `primary_db_type` VARCHAR(50) DEFAULT 'mysql',
        `db_host` VARCHAR(150) DEFAULT 'localhost',
        `db_port` INT DEFAULT 3306,
        `db_name` VARCHAR(100) DEFAULT 'smartpos',
        `db_user` VARCHAR(100) DEFAULT 'root',
        `multi_currency_enabled` TINYINT(1) DEFAULT 1,
        `exchange_rates_json` TEXT NULL,
        `custom_rates_json` TEXT NULL,
        `last_rates_sync` VARCHAR(50) NULL,
        `invoice_layout_design` VARCHAR(50) DEFAULT 'detailed',
        `show_batch_on_invoice` TINYINT(1) DEFAULT 1,
        `show_expiry_on_invoice` TINYINT(1) DEFAULT 1,
        `show_brand_on_invoice` TINYINT(1) DEFAULT 1,
        `show_sku_on_invoice` TINYINT(1) DEFAULT 1,
        `show_warranty_on_invoice` TINYINT(1) DEFAULT 1,
        `show_total_in_words` TINYINT(1) DEFAULT 1,
        `primary_language` VARCHAR(20) DEFAULT 'en',
        `total_in_words_language` VARCHAR(20) DEFAULT 'ur',
        `enable_secondary_language` TINYINT(1) DEFAULT 0,
        `secondary_language` VARCHAR(20) DEFAULT 'ur',
        `urdu_font_family` VARCHAR(100) DEFAULT 'system',
        `secondary_font_scale` DECIMAL(4,2) DEFAULT 0.82,
        `ui_font_scale` DECIMAL(4,2) DEFAULT 1.00,
        `auto_urdu_keyboard` TINYINT(1) DEFAULT 0,
        `print_config_json` LONGTEXT NULL,
        `invoice_heading` VARCHAR(150) DEFAULT 'TAX INVOICE',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');
    // Widen legacy VARCHAR(100) purchase_key to TEXT so signed Ed25519 keys never truncate
    try {
      await conn.execute(
          'ALTER TABLE `business_settings` MODIFY COLUMN `purchase_key` TEXT NULL');
    } catch (_) {}

    // 3. categories
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `categories` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL UNIQUE,
        `code` VARCHAR(50) NOT NULL,
        `description` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 4. brands
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `brands` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL UNIQUE,
        `description` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 5. units
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `units` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `actual_name` VARCHAR(100) NOT NULL,
        `short_name` VARCHAR(50) NOT NULL,
        `allow_decimal` TINYINT(1) DEFAULT 0,
        `base_unit_id` INT UNSIGNED NULL,
        `base_unit_multiplier` DECIMAL(10,2) DEFAULT 1.00,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 6. products
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `products` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `branch_id` INT UNSIGNED DEFAULT 1,
        `sku` VARCHAR(100) NOT NULL UNIQUE,
        `barcode` VARCHAR(100) NOT NULL,
        `name` VARCHAR(255) NOT NULL,
        `category_name` VARCHAR(150) NULL,
        `brand_name` VARCHAR(150) NULL,
        `unit` VARCHAR(50) DEFAULT 'Pc',
        `purchase_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `selling_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `stock_quantity` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `alert_quantity` DECIMAL(12,2) DEFAULT 5.00,
        `batch_number` VARCHAR(100) DEFAULT '',
        `expiry_date` VARCHAR(50) DEFAULT '',
        `pack_size` DECIMAL(10,2) DEFAULT 1.00,
        `bonus_min_qty` DECIMAL(10,2) DEFAULT 1.00,
        `bonus_qty` DECIMAL(10,2) DEFAULT 0.00,
        `is_synced` TINYINT(1) DEFAULT 1,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX `idx_prod_barcode` (`barcode`),
        INDEX `idx_prod_name` (`name`)
      ) ENGINE=InnoDB;
    ''');

    // 7. contacts
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `contacts` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `type` ENUM('customer', 'supplier', 'both') NOT NULL DEFAULT 'customer',
        `name` VARCHAR(200) NOT NULL,
        `business_name` VARCHAR(200) NULL,
        `phone` VARCHAR(50) NULL,
        `email` VARCHAR(100) NULL,
        `address` TEXT NULL,
        `balance` DECIMAL(12,2) DEFAULT 0.00,
        `credit_limit` DECIMAL(12,2) DEFAULT 50000.00,
        `loyalty_points` DECIMAL(12,2) DEFAULT 0.00,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX `idx_contact_type` (`type`),
        INDEX `idx_contact_phone` (`phone`)
      ) ENGINE=InnoDB;
    ''');

    // 8. sales
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `sales` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `branch_id` INT UNSIGNED DEFAULT 1,
        `invoice_no` VARCHAR(100) NOT NULL UNIQUE,
        `customer_id` INT UNSIGNED NULL,
        `customer_name` VARCHAR(200) NOT NULL DEFAULT 'Walk-in Customer',
        `subtotal` DECIMAL(12,2) NOT NULL,
        `discount` DECIMAL(12,2) DEFAULT 0.00,
        `tax_amount` DECIMAL(12,2) DEFAULT 0.00,
        `tax_rate` DECIMAL(5,2) DEFAULT 0.00,
        `shipping` DECIMAL(12,2) DEFAULT 0.00,
        `total_amount` DECIMAL(12,2) NOT NULL,
        `paid_amount` DECIMAL(12,2) NOT NULL,
        `payment_method` VARCHAR(50) DEFAULT 'cash',
        `payment_status` VARCHAR(50) DEFAULT 'paid',
        `sale_status` VARCHAR(50) DEFAULT 'final',
        `note` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `synced_from_device` VARCHAR(100) NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX `idx_sales_inv` (`invoice_no`),
        INDEX `idx_sales_created` (`created_at`)
      ) ENGINE=InnoDB;
    ''');

    // 9. sale_items
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `sale_items` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `sale_id` INT UNSIGNED NOT NULL,
        `product_id` INT UNSIGNED NULL,
        `product_name` VARCHAR(255) NOT NULL,
        `sku` VARCHAR(100) NULL,
        `batch_number` VARCHAR(100) NULL,
        `quantity` DECIMAL(10,2) NOT NULL,
        `unit_price` DECIMAL(12,2) NOT NULL,
        `subtotal` DECIMAL(12,2) NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_sale_item_sale` (`sale_id`)
      ) ENGINE=InnoDB;
    ''');

    // 10. purchases
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `purchases` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `branch_id` INT UNSIGNED DEFAULT 1,
        `ref_no` VARCHAR(100) NOT NULL UNIQUE,
        `supplier_id` INT UNSIGNED NULL,
        `supplier_name` VARCHAR(200) NOT NULL DEFAULT 'Supplier',
        `status` VARCHAR(50) DEFAULT 'received',
        `payment_status` VARCHAR(50) DEFAULT 'paid',
        `total_amount` DECIMAL(12,2) NOT NULL,
        `paid_amount` DECIMAL(12,2) NOT NULL,
        `notes` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 11. users
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `users` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `username` VARCHAR(100) NOT NULL UNIQUE,
        `password` VARCHAR(255) NOT NULL,
        `email` VARCHAR(150) NULL,
        `phone` VARCHAR(50) NULL,
        `role` VARCHAR(50) DEFAULT 'cashier',
        `status` VARCHAR(20) DEFAULT 'active',
        `branch_id` INT UNSIGNED DEFAULT 1,
        `branch_name` VARCHAR(150) DEFAULT 'Main Branch HQ',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `updated_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 12. payment_transactions
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `payment_transactions` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `transaction_type` VARCHAR(50) NOT NULL,
        `parent_id` INT UNSIGNED NULL,
        `contact_id` INT UNSIGNED NULL,
        `contact_name` VARCHAR(200) NOT NULL,
        `payment_method` VARCHAR(50) DEFAULT 'cash',
        `amount` DECIMAL(12,2) NOT NULL,
        `account_name` VARCHAR(100) DEFAULT 'Cash Till',
        `transaction_date` VARCHAR(50) NULL,
        `ref_no` VARCHAR(100) NULL,
        `note` TEXT NULL,
        `document_path` TEXT NULL,
        `created_by` VARCHAR(100) DEFAULT 'Cashier',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 13. sync_queue
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `sync_queue` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `entity_type` VARCHAR(50) NOT NULL,
        `entity_id` VARCHAR(100) NOT NULL,
        `action` VARCHAR(50) NOT NULL,
        `payload_json` LONGTEXT NULL,
        `status` VARCHAR(20) DEFAULT 'pending',
        `retry_count` INT DEFAULT 0,
        `last_error` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        `synced_at` VARCHAR(50) NULL
      ) ENGINE=InnoDB;
    ''');

    // 14. sync_logs
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `sync_logs` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `branch_id` INT UNSIGNED DEFAULT 1,
        `direction` ENUM('push', 'pull') NOT NULL,
        `entity_type` VARCHAR(50) NOT NULL,
        `entity_id` VARCHAR(100) NOT NULL,
        `action` VARCHAR(50) NOT NULL,
        `status` ENUM('success', 'failed') NOT NULL,
        `payload` JSON NULL,
        `error_message` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 15. tax_rates
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `tax_rates` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `amount` DECIMAL(5,2) NOT NULL DEFAULT 0.00,
        `is_tax_group` TINYINT(1) DEFAULT 0,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 16. invoice_schemes
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `invoice_schemes` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `scheme_type` VARCHAR(50) DEFAULT 'blank',
        `prefix` VARCHAR(50) DEFAULT 'INV-',
        `start_number` INT DEFAULT 1,
        `invoice_count` INT DEFAULT 0,
        `total_digits` INT DEFAULT 4,
        `is_default` TINYINT(1) DEFAULT 0,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 17. selling_price_groups
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `selling_price_groups` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `description` TEXT NULL,
        `is_active` TINYINT(1) DEFAULT 1,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 18. warranties
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `warranties` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `description` TEXT NULL,
        `duration` INT NOT NULL DEFAULT 0,
        `duration_type` VARCHAR(50) DEFAULT 'months',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 19. variation_templates
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `variation_templates` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `values_json` TEXT NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 20. variations
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `variations` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `product_id` INT UNSIGNED NOT NULL,
        `name` VARCHAR(150) NOT NULL,
        `sub_sku` VARCHAR(100) NOT NULL,
        `purchase_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `selling_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `stock_quantity` DECIMAL(12,2) DEFAULT 0.00,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_var_prod` (`product_id`)
      ) ENGINE=InnoDB;
    ''');

    // 21. expenses
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `expenses` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `location_id` INT DEFAULT 1,
        `title` VARCHAR(255) DEFAULT '',
        `payment_to` VARCHAR(255) DEFAULT '',
        `category` VARCHAR(150) NOT NULL,
        `sub_category` VARCHAR(150) DEFAULT '',
        `amount` DECIMAL(12,2) NOT NULL,
        `paid_amount` DECIMAL(12,2) NULL,
        `payment_status` VARCHAR(30) DEFAULT 'paid',
        `ref_no` VARCHAR(100) NULL,
        `note` TEXT NULL,
        `date` VARCHAR(50) NOT NULL,
        `payment_method` VARCHAR(50) DEFAULT 'cash',
        `expense_for_user` VARCHAR(150) DEFAULT '',
        `contact_id` INT NULL,
        `contact_name` VARCHAR(255) DEFAULT '',
        `tax_rate` DECIMAL(8,2) DEFAULT 0.00,
        `tax_name` VARCHAR(100) DEFAULT '',
        `document_path` TEXT NULL,
        `is_refund` TINYINT(1) DEFAULT 0,
        `is_recurring` TINYINT(1) DEFAULT 0,
        `recurring_interval` INT DEFAULT 0,
        `recurring_unit` VARCHAR(20) DEFAULT 'Days',
        `recurring_repetitions` INT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 22. cash_registers
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `cash_registers` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `cashier_name` VARCHAR(150) NOT NULL,
        `opening_amount` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `closing_amount` DECIMAL(12,2) DEFAULT 0.00,
        `total_sales_cash` DECIMAL(12,2) DEFAULT 0.00,
        `total_sales_card` DECIMAL(12,2) DEFAULT 0.00,
        `total_sales_other` DECIMAL(12,2) DEFAULT 0.00,
        `status` VARCHAR(50) DEFAULT 'open',
        `opened_at` VARCHAR(50) NOT NULL,
        `closed_at` VARCHAR(50) NULL,
        `note` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 23. parked_sales
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `parked_sales` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `customer_name` VARCHAR(200) NOT NULL,
        `note` TEXT NULL,
        `total` DECIMAL(12,2) NOT NULL,
        `created_at` VARCHAR(50) NOT NULL,
        `items_json` LONGTEXT NOT NULL
      ) ENGINE=InnoDB;
    ''');

    // 24. stock_transfers
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `stock_transfers` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `ref_no` VARCHAR(100) NOT NULL UNIQUE,
        `from_location_id` INT UNSIGNED NOT NULL,
        `from_location_name` VARCHAR(150) NOT NULL,
        `to_location_id` INT UNSIGNED NOT NULL,
        `to_location_name` VARCHAR(150) NOT NULL,
        `status` VARCHAR(50) DEFAULT 'completed',
        `shipping_charges` DECIMAL(12,2) DEFAULT 0.00,
        `final_total` DECIMAL(12,2) DEFAULT 0.00,
        `date` VARCHAR(50) NOT NULL,
        `note` TEXT NULL,
        `items_json` LONGTEXT NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 25. stock_adjustments
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `stock_adjustments` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `ref_no` VARCHAR(100) NOT NULL UNIQUE,
        `location_id` INT UNSIGNED NOT NULL,
        `location_name` VARCHAR(150) NOT NULL,
        `adjustment_type` VARCHAR(50) DEFAULT 'normal',
        `total_amount` DECIMAL(12,2) DEFAULT 0.00,
        `recovered_amount` DECIMAL(12,2) DEFAULT 0.00,
        `reason` TEXT NULL,
        `date` VARCHAR(50) NOT NULL,
        `items_json` LONGTEXT NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 26. contact_payments
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `contact_payments` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `contact_id` INT UNSIGNED NOT NULL,
        `contact_name` VARCHAR(200) NOT NULL,
        `payment_type` VARCHAR(50) NOT NULL,
        `amount` DECIMAL(12,2) NOT NULL,
        `payment_method` VARCHAR(50) DEFAULT 'cash',
        `date` VARCHAR(50) NOT NULL,
        `ref_no` VARCHAR(100) NULL,
        `note` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `document_path` VARCHAR(500) NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');
    await _addMySqlColumnIfMissing(
        conn, 'contact_payments', 'document_path', 'VARCHAR(500) NULL');
    await _addMySqlColumnIfMissing(conn, 'contact_payments',
        'representative_name', "VARCHAR(200) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'sales', 'representative_name', "VARCHAR(200) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'purchases', 'representative_name', "VARCHAR(200) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'sale_returns', 'representative_name', "VARCHAR(200) DEFAULT ''");
    await _addMySqlColumnIfMissing(conn, 'purchase_returns',
        'representative_name', "VARCHAR(200) DEFAULT ''");

    // 27. payment_accounts
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `payment_accounts` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `account_number` VARCHAR(100) NULL,
        `account_type` VARCHAR(50) DEFAULT 'bank',
        `opening_balance` DECIMAL(12,2) DEFAULT 0.00,
        `current_balance` DECIMAL(12,2) DEFAULT 0.00,
        `note` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 28. account_transfers
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `account_transfers` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `from_account_id` INT UNSIGNED NOT NULL,
        `from_account_name` VARCHAR(150) NOT NULL,
        `to_account_id` INT UNSIGNED NOT NULL,
        `to_account_name` VARCHAR(150) NOT NULL,
        `amount` DECIMAL(12,2) NOT NULL,
        `date` VARCHAR(50) NOT NULL,
        `ref_no` VARCHAR(100) NULL,
        `note` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 29. sale_returns & sale_return_items
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `sale_returns` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `ref_no` VARCHAR(100) NOT NULL UNIQUE,
        `sale_id` INT UNSIGNED NOT NULL,
        `invoice_no` VARCHAR(100) NOT NULL,
        `customer_id` INT UNSIGNED NULL,
        `customer_name` VARCHAR(200) NOT NULL,
        `total_amount` DECIMAL(12,2) NOT NULL,
        `refund_amount` DECIMAL(12,2) NOT NULL,
        `refund_method` VARCHAR(50) DEFAULT 'cash',
        `status` VARCHAR(50) DEFAULT 'completed',
        `date` VARCHAR(50) NOT NULL,
        `note` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `items_json` LONGTEXT NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `sale_return_items` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `return_id` INT UNSIGNED NOT NULL,
        `product_id` INT UNSIGNED NOT NULL,
        `product_name` VARCHAR(255) NOT NULL,
        `sku` VARCHAR(100) NULL,
        `batch_number` VARCHAR(100) NULL,
        `quantity` DECIMAL(10,2) NOT NULL,
        `unit_price` DECIMAL(12,2) NOT NULL,
        `subtotal` DECIMAL(12,2) NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_sret_ret` (`return_id`)
      ) ENGINE=InnoDB;
    ''');

    // 30. purchase_returns & purchase_return_items
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `purchase_returns` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `ref_no` VARCHAR(100) NOT NULL UNIQUE,
        `purchase_id` INT UNSIGNED NOT NULL,
        `purchase_ref` VARCHAR(100) NOT NULL,
        `supplier_id` INT UNSIGNED NULL,
        `supplier_name` VARCHAR(200) NOT NULL,
        `total_amount` DECIMAL(12,2) NOT NULL,
        `refund_amount` DECIMAL(12,2) NOT NULL,
        `refund_method` VARCHAR(50) DEFAULT 'cash',
        `status` VARCHAR(50) DEFAULT 'completed',
        `date` VARCHAR(50) NOT NULL,
        `note` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `items_json` LONGTEXT NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `purchase_return_items` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `return_id` INT UNSIGNED NOT NULL,
        `product_id` INT UNSIGNED NOT NULL,
        `product_name` VARCHAR(255) NOT NULL,
        `sku` VARCHAR(100) NULL,
        `batch_number` VARCHAR(100) NULL,
        `quantity` DECIMAL(10,2) NOT NULL,
        `unit_price` DECIMAL(12,2) NOT NULL,
        `subtotal` DECIMAL(12,2) NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_pret_ret` (`return_id`)
      ) ENGINE=InnoDB;
    ''');

    // 31. financial_years
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `financial_years` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `year_name` VARCHAR(100) NOT NULL,
        `start_date` VARCHAR(50) NOT NULL,
        `end_date` VARCHAR(50) NOT NULL,
        `closed_at` VARCHAR(50) NOT NULL,
        `closed_by` VARCHAR(100) NOT NULL,
        `total_sales` DECIMAL(14,2) DEFAULT 0.00,
        `total_purchases` DECIMAL(14,2) DEFAULT 0.00,
        `total_expenses` DECIMAL(14,2) DEFAULT 0.00,
        `net_profit` DECIMAL(14,2) DEFAULT 0.00,
        `closing_stock_value` DECIMAL(14,2) DEFAULT 0.00,
        `carried_forward_balance` DECIMAL(14,2) DEFAULT 0.00,
        `status` VARCHAR(50) DEFAULT 'closed',
        `notes` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 32. restaurant_tables & kot_orders
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `restaurant_tables` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(100) NOT NULL,
        `section` VARCHAR(100) DEFAULT 'Main Dining',
        `capacity` INT DEFAULT 4,
        `status` VARCHAR(50) DEFAULT 'vacant',
        `order_total` DECIMAL(12,2) DEFAULT 0.00,
        `kot_time` VARCHAR(50) NULL,
        `guests` INT DEFAULT 0,
        `current_order_id` VARCHAR(100) NULL,
        `waiter_name` VARCHAR(100) NULL,
        `waiter_id` INT UNSIGNED NULL,
        `current_sale_id` INT UNSIGNED NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `restaurant_kot_orders` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `kot_no` VARCHAR(100) NOT NULL,
        `table_name` VARCHAR(100) NOT NULL,
        `order_type` VARCHAR(50) DEFAULT 'Dine-In',
        `items` TEXT NOT NULL,
        `status` VARCHAR(50) DEFAULT 'Cooking',
        `time` VARCHAR(50) NULL,
        `server_name` VARCHAR(100) DEFAULT 'Captain',
        `items_json` LONGTEXT NULL,
        `special_notes` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 33. gym_members
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `gym_members` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `member_id` VARCHAR(50) NULL,
        `name` VARCHAR(150) NOT NULL,
        `phone` VARCHAR(50) NULL,
        `plan` VARCHAR(100) NULL,
        `fee` DECIMAL(12,2) DEFAULT 0.00,
        `locker` VARCHAR(50) NULL,
        `trainer` VARCHAR(100) NULL,
        `expiry_date` VARCHAR(50) NULL,
        `days_left` INT DEFAULT 30,
        `status` VARCHAR(50) DEFAULT 'Active',
        `created_at` VARCHAR(50) NULL
      ) ENGINE=InnoDB;
    ''');

    // 34. hotel_rooms
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `hotel_rooms` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `room` VARCHAR(50) NOT NULL,
        `type` VARCHAR(100) NOT NULL,
        `floor` VARCHAR(50) NULL,
        `rate` DECIMAL(12,2) DEFAULT 0.00,
        `status` VARCHAR(50) DEFAULT 'available',
        `guest` VARCHAR(200) NULL,
        `nights` INT DEFAULT 0,
        `check_in` VARCHAR(50) NULL,
        `room_service` DECIMAL(12,2) DEFAULT 0.00,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 35. repair_jobs
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `repair_jobs` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `job_no` VARCHAR(100) NOT NULL,
        `customer` VARCHAR(200) NOT NULL,
        `device` VARCHAR(150) NOT NULL,
        `phone` VARCHAR(50) NULL,
        `imei` VARCHAR(100) NULL,
        `fault` TEXT NULL,
        `technician` VARCHAR(100) NULL,
        `est_cost` DECIMAL(12,2) DEFAULT 0.00,
        `advance` DECIMAL(12,2) DEFAULT 0.00,
        `status` VARCHAR(50) DEFAULT 'Diagnosing',
        `date` VARCHAR(50) NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 36. product_serials_batches
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `product_serials_batches` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `product_id` INT UNSIGNED NOT NULL,
        `product_name` VARCHAR(255) NOT NULL,
        `sku` VARCHAR(100) NULL,
        `serial_number_1` VARCHAR(100) NULL,
        `serial_number_2` VARCHAR(100) NULL,
        `batch_number` VARCHAR(100) NULL,
        `manufacturing_date` VARCHAR(50) NULL,
        `expiry_date` VARCHAR(50) NULL,
        `warranty_months` INT DEFAULT 0,
        `warranty_expiry_date` VARCHAR(50) NULL,
        `status` VARCHAR(50) DEFAULT 'in_stock',
        `purchase_id` INT UNSIGNED NULL,
        `sale_id` INT UNSIGNED NULL,
        `location_id` INT UNSIGNED DEFAULT 1,
        `purchase_price` DECIMAL(12,2) DEFAULT 0.00,
        `selling_price` DECIMAL(12,2) DEFAULT 0.00,
        `quantity` DECIMAL(12,2) DEFAULT 1.00,
        `notes` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_serial_prod` (`product_id`),
        INDEX `idx_serial_batch` (`batch_number`)
      ) ENGINE=InnoDB;
    ''');

    // 37. product_bundles
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `product_bundles` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `parent_product_id` INT UNSIGNED NOT NULL,
        `sub_product_id` INT UNSIGNED NOT NULL,
        `sub_product_name` VARCHAR(255) NOT NULL,
        `sub_sku` VARCHAR(100) NULL,
        `quantity` DECIMAL(10,2) NOT NULL DEFAULT 1.00,
        `unit_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        `is_optional` TINYINT(1) DEFAULT 0,
        `sort_order` INT DEFAULT 0,
        `notes` TEXT NULL,
        `representative_name` VARCHAR(200) DEFAULT '',
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_bundle_parent` (`parent_product_id`)
      ) ENGINE=InnoDB;
    ''');

    // 38. audit_logs
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `audit_logs` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `action` VARCHAR(100) NOT NULL,
        `entity_type` VARCHAR(100) NOT NULL,
        `entity_id` VARCHAR(100) NULL,
        `user_id` INT UNSIGNED NULL,
        `user_name` VARCHAR(150) NOT NULL,
        `details` TEXT NULL,
        `old_values` LONGTEXT NULL,
        `new_values` LONGTEXT NULL,
        `ip_address` VARCHAR(50) NULL,
        `timestamp` VARCHAR(50) NOT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_audit_entity` (`entity_type`, `entity_id`)
      ) ENGINE=InnoDB;
    ''');

    // 39. customer_groups
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `customer_groups` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(191) NOT NULL,
        `amount` DECIMAL(10,2) NOT NULL DEFAULT 0.00,
        `price_calculation_type` VARCHAR(50) DEFAULT 'percentage',
        `selling_price_group_id` INT UNSIGNED NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 40. cash_denominations
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `cash_denominations` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `cash_register_id` INT UNSIGNED NULL,
        `d5000` INT DEFAULT 0,
        `d1000` INT DEFAULT 0,
        `d500` INT DEFAULT 0,
        `d100` INT DEFAULT 0,
        `d50` INT DEFAULT 0,
        `d20` INT DEFAULT 0,
        `d10` INT DEFAULT 0,
        `d5` INT DEFAULT 0,
        `d2` INT DEFAULT 0,
        `d1` INT DEFAULT 0,
        `total_amount` DECIMAL(12,2) DEFAULT 0.00,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 41. product_racks
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `product_racks` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `business_location_id` INT UNSIGNED DEFAULT 1,
        `product_id` INT UNSIGNED NOT NULL,
        `rack` VARCHAR(191) NULL,
        `row` VARCHAR(191) NULL,
        `position` VARCHAR(191) NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_rack_prod` (`product_id`)
      ) ENGINE=InnoDB;
    ''');

    // 42. types_of_services
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `types_of_services` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(191) NOT NULL,
        `description` TEXT NULL,
        `location_id` INT UNSIGNED DEFAULT 1,
        `packing_charge_type` VARCHAR(50) DEFAULT 'fixed',
        `packing_charge` DECIMAL(10,2) DEFAULT 0.00,
        `enable_custom_fields` TINYINT(1) DEFAULT 0,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 43. invoice_layouts
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `invoice_layouts` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(191) NOT NULL,
        `header_text` TEXT NULL,
        `footer_text` TEXT NULL,
        `show_logo` TINYINT(1) DEFAULT 1,
        `show_tax` TINYINT(1) DEFAULT 1,
        `show_customer` TINYINT(1) DEFAULT 1,
        `show_barcode` TINYINT(1) DEFAULT 1,
        `paper_width` VARCHAR(20) DEFAULT '80mm',
        `is_default` TINYINT(1) DEFAULT 1,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 44. discounts
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `discounts` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(191) NOT NULL,
        `discount_type` VARCHAR(50) DEFAULT 'percentage',
        `discount_amount` DECIMAL(10,2) DEFAULT 0.00,
        `starts_at` VARCHAR(50) NULL,
        `ends_at` VARCHAR(50) NULL,
        `brand_id` INT UNSIGNED NULL,
        `category_id` INT UNSIGNED NULL,
        `location_id` INT UNSIGNED NULL,
        `priority` INT DEFAULT 1,
        `is_active` TINYINT(1) DEFAULT 1,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      ) ENGINE=InnoDB;
    ''');

    // 45. document_and_notes
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS `document_and_notes` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `notable_id` INT UNSIGNED NOT NULL,
        `notable_type` VARCHAR(100) NOT NULL,
        `heading` VARCHAR(191) NOT NULL,
        `description` TEXT NULL,
        `media_path` TEXT NULL,
        `created_at` TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX `idx_note_parent` (`notable_type`, `notable_id`)
      ) ENGINE=InnoDB;
    ''');
    // Safe schema checks for newly added columns
    await _addMySqlColumnIfMissing(
        conn, 'contacts', 'loyalty_points', 'DECIMAL(12,2) DEFAULT 0.00');
    await _addMySqlColumnIfMissing(conn, 'business_settings',
        'primary_language', "VARCHAR(20) DEFAULT 'en'");
    await _addMySqlColumnIfMissing(conn, 'business_settings',
        'enable_secondary_language', 'TINYINT(1) DEFAULT 0');
    await _addMySqlColumnIfMissing(conn, 'business_settings',
        'secondary_language', "VARCHAR(20) DEFAULT 'ur'");
    await _addMySqlColumnIfMissing(conn, 'business_settings',
        'total_in_words_language', "VARCHAR(20) DEFAULT 'en'");
    await _addMySqlColumnIfMissing(conn, 'business_settings',
        'show_total_in_words', 'TINYINT(1) DEFAULT 1');
    await _addMySqlColumnIfMissing(
        conn, 'business_settings', 'enable_pos_sounds', 'TINYINT(1) DEFAULT 1');
    // Full 118-column SQLite <-> MySQL parity for business_settings
    const extraBusinessSettingsColumns = <String, String>{
      'drug_license_no': "VARCHAR(120) DEFAULT ''",
      'dl_warrantor': "VARCHAR(150) DEFAULT ''",
      'time_zone': "VARCHAR(64) DEFAULT 'Asia/Karachi'",
      'currency_placement': "VARCHAR(20) DEFAULT 'before'",
      'financial_year_start_month': "VARCHAR(20) DEFAULT 'January'",
      'stock_accounting_method': "VARCHAR(20) DEFAULT 'FIFO'",
      'transaction_edit_days': 'INT DEFAULT 30',
      'date_format': "VARCHAR(30) DEFAULT 'dd/mm/yyyy'",
      'time_format': "VARCHAR(20) DEFAULT '12 Hour'",
      'currency_precision': 'INT DEFAULT 2',
      'quantity_precision': 'INT DEFAULT 2',
      'default_profit_percent': 'DECIMAL(6,2) DEFAULT 25.00',
      'start_date': "VARCHAR(40) DEFAULT ''",
      'logo_path': 'TEXT NULL',
      'trial_start_date': "VARCHAR(50) DEFAULT ''",
      'sync_server_url': "VARCHAR(255) DEFAULT ''",
      'sync_api_key': 'TEXT NULL',
      'sync_branch_id': 'INT DEFAULT 1',
      'sync_auto_interval_minutes': 'INT DEFAULT 5',
      'last_sync_timestamp': "VARCHAR(50) DEFAULT ''",
      'login_banner_path': 'TEXT NULL',
      'login_side_title': "VARCHAR(200) DEFAULT ''",
      'login_side_subtitle': "VARCHAR(255) DEFAULT ''",
      'tax_number': "VARCHAR(100) DEFAULT ''",
      'hardware_id': "VARCHAR(120) DEFAULT ''",
      'deployment_mode': "VARCHAR(30) DEFAULT 'standalone'",
      'server_host': "VARCHAR(150) DEFAULT '127.0.0.1'",
      'server_port': 'INT DEFAULT 8080',
      'auto_start_embedded_server': 'TINYINT(1) DEFAULT 1',
      'embedded_server_port': 'INT DEFAULT 3307',
      'db_password': 'TEXT NULL',
      'industry_presets': 'TEXT NULL',
      'receipt_paper_size': "VARCHAR(20) DEFAULT '80mm'",
      'receipt_header_tagline': "VARCHAR(255) DEFAULT ''",
      'receipt_header_note': 'TEXT NULL',
      'receipt_return_policy': 'TEXT NULL',
      'show_logo_on_receipt': 'TINYINT(1) DEFAULT 1',
      'show_barcode_on_receipt': 'TINYINT(1) DEFAULT 1',
      'show_qr_on_receipt': 'TINYINT(1) DEFAULT 1',
      'show_customer_balance_on_receipt': 'TINYINT(1) DEFAULT 1',
      'show_tax_breakdown_on_receipt': 'TINYINT(1) DEFAULT 1',
      'show_cashier_name_on_receipt': 'TINYINT(1) DEFAULT 1',
      'invoice_print_copies': 'INT DEFAULT 1',
      'session_timeout_minutes': 'INT DEFAULT 480',
      'auto_print_receipt': 'TINYINT(1) DEFAULT 0',
      'auto_print_kot': 'TINYINT(1) DEFAULT 0',
      'default_printer_id': 'INT NULL',
      'default_invoice_layout_id': 'INT NULL',
      'auto_backup_enabled': 'TINYINT(1) DEFAULT 0',
      'backup_frequency': "VARCHAR(30) DEFAULT 'daily'",
      'backup_interval_hours': 'INT DEFAULT 24',
      'backup_retention_count': 'INT DEFAULT 10',
      'last_auto_backup_at': "VARCHAR(50) DEFAULT ''",
      'touch_friendly_mode': 'TINYINT(1) DEFAULT 0',
      'keyboard_shortcuts_json': 'TEXT NULL',
      'allow_overselling': 'TINYINT(1) DEFAULT 0',
      'show_pos_product_panel': 'TINYINT(1) DEFAULT 1',
      'compact_pos_product_list': 'TINYINT(1) DEFAULT 1',
      'auto_focus_barcode_search': 'TINYINT(1) DEFAULT 1',
      'confirm_before_cancel_sale': 'TINYINT(1) DEFAULT 1',
      'confirm_before_cash_sale': 'TINYINT(1) DEFAULT 1',
      'enable_counter_token_queue': 'TINYINT(1) DEFAULT 0',
      'enable_bonus_system': 'TINYINT(1) DEFAULT 1',
      'enable_voice_search': 'TINYINT(1) DEFAULT 0',
      'fiscal_compliance_mode': "VARCHAR(30) DEFAULT 'none'",
      'fbr_pos_id': "VARCHAR(100) DEFAULT ''",
      'zatca_vat_number': "VARCHAR(100) DEFAULT ''",
      'whatsapp_cloud_token': 'TEXT NULL',
      'whatsapp_phone_number_id': "VARCHAR(100) DEFAULT ''",
      'auto_send_whatsapp_receipt': 'TINYINT(1) DEFAULT 0',
      'pos_default_print_format': "VARCHAR(30) DEFAULT 'thermal'",
      'default_barcode_type': "VARCHAR(30) DEFAULT 'CODE128'",
      'prompt_walkin_customer_name': 'TINYINT(1) DEFAULT 0',
      'enable_card_payment': 'TINYINT(1) DEFAULT 0',
      'enable_easypaisa': 'TINYINT(1) DEFAULT 1',
      'enable_jazzcash': 'TINYINT(1) DEFAULT 1',
      'enable_bank_transfer': 'TINYINT(1) DEFAULT 1',
      'enable_credit_sale': 'TINYINT(1) DEFAULT 1',
      'enable_cheque_payment': 'TINYINT(1) DEFAULT 1',
      'enable_tax': 'TINYINT(1) DEFAULT 1',
      'tax_inclusive_pricing': 'TINYINT(1) DEFAULT 0',
      'blind_register_closing': 'TINYINT(1) DEFAULT 0',
      'fiscal_lock_date': "VARCHAR(40) DEFAULT ''",
      'urdu_font_family': "VARCHAR(100) DEFAULT 'system'",
      'secondary_font_scale': 'DECIMAL(4,2) DEFAULT 0.82',
      'ui_font_scale': 'DECIMAL(4,2) DEFAULT 1.00',
      'auto_urdu_keyboard': 'TINYINT(1) DEFAULT 0',
    };
    for (final entry in extraBusinessSettingsColumns.entries) {
      await _addMySqlColumnIfMissing(
          conn, 'business_settings', entry.key, entry.value);
    }
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'location_id', 'INT DEFAULT 1');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'title', "VARCHAR(255) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'payment_to', "VARCHAR(255) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'sub_category', "VARCHAR(150) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'paid_amount', 'DECIMAL(12,2) NULL');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'payment_status', "VARCHAR(30) DEFAULT 'paid'");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'payment_method', "VARCHAR(50) DEFAULT 'cash'");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'expense_for_user', "VARCHAR(150) DEFAULT ''");
    await _addMySqlColumnIfMissing(conn, 'expenses', 'contact_id', 'INT NULL');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'contact_name', "VARCHAR(255) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'tax_rate', 'DECIMAL(8,2) DEFAULT 0.00');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'tax_name', "VARCHAR(100) DEFAULT ''");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'document_path', 'TEXT NULL');
    await _addMySqlColumnIfMissing(
        conn, 'payment_transactions', 'document_path', 'TEXT NULL');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'is_refund', 'TINYINT(1) DEFAULT 0');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'is_recurring', 'TINYINT(1) DEFAULT 0');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'recurring_interval', 'INT DEFAULT 0');
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'recurring_unit', "VARCHAR(20) DEFAULT 'Days'");
    await _addMySqlColumnIfMissing(
        conn, 'expenses', 'recurring_repetitions', 'INT NULL');

    // Full SQLite <-> MySQL table parity (v4-v36 missing tables)
    const missingTableDdls = <String>[
      '''
      CREATE TABLE IF NOT EXISTS `schema_migrations` (
        `version` INT PRIMARY KEY,
        `name` VARCHAR(255) NOT NULL,
        `applied_at` VARCHAR(100) NOT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `account_transactions` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `account_id` INT NOT NULL,
        `type` VARCHAR(50) NOT NULL,
        `sub_type` VARCHAR(50) NOT NULL DEFAULT 'purchase',
        `amount` DOUBLE NOT NULL,
        `ref_no` VARCHAR(100) DEFAULT '',
        `operation_date` VARCHAR(100) NOT NULL,
        `note` TEXT NULL,
        `transaction_id` INT NULL,
        `transaction_payment_id` INT NULL,
        `transfer_transaction_id` INT NULL,
        `created_by` VARCHAR(100) DEFAULT 'System',
        `deleted_at` VARCHAR(100) NULL,
        `created_at` VARCHAR(100) NOT NULL,
        INDEX `idx_at_account_id` (`account_id`),
        INDEX `idx_at_operation_date` (`operation_date`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `activity_log` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `user_id` INT NULL,
        `user_name` VARCHAR(150) NOT NULL,
        `action` VARCHAR(100) NOT NULL,
        `entity_type` VARCHAR(100) NOT NULL,
        `entity_id` INT NULL,
        `old_values` LONGTEXT NULL,
        `new_values` LONGTEXT NULL,
        `ip_address` VARCHAR(100) NULL,
        `created_at` VARCHAR(100) NOT NULL,
        INDEX `idx_actlog_entity` (`entity_type`, `entity_id`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `ai_settings` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `provider` VARCHAR(50) DEFAULT 'gemini',
        `api_key` TEXT NULL,
        `model_name` VARCHAR(100) DEFAULT 'gemini-1.5-flash',
        `is_enabled` TINYINT(1) DEFAULT 1,
        `preferred_language` VARCHAR(50) DEFAULT 'roman_urdu',
        `system_prompt` TEXT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `cash_register_movements` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `cash_register_id` INT NOT NULL,
        `type` VARCHAR(50) NOT NULL,
        `amount` DOUBLE NOT NULL,
        `reason` TEXT NULL,
        `created_by` VARCHAR(100) DEFAULT 'Cashier',
        `created_at` VARCHAR(100) NOT NULL,
        INDEX `idx_crm_reg` (`cash_register_id`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `commission_agents` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(255) NOT NULL,
        `phone` VARCHAR(50) DEFAULT '',
        `email` VARCHAR(150) DEFAULT '',
        `address` TEXT NULL,
        `commission_percent` DOUBLE DEFAULT 0.0,
        `is_active` TINYINT(1) DEFAULT 1,
        `notes` TEXT NULL,
        `created_at` VARCHAR(100) NOT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `expense_categories` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(191) NOT NULL UNIQUE,
        `code` VARCHAR(50) DEFAULT '',
        `created_at` VARCHAR(100) NOT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `message_logs` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `recipient_name` VARCHAR(150) NULL,
        `phone_number` VARCHAR(50) NOT NULL,
        `channel` VARCHAR(50) NOT NULL,
        `message_body` TEXT NOT NULL,
        `status` VARCHAR(50) NOT NULL,
        `gateway_name` VARCHAR(100) NULL,
        `error_details` TEXT NULL,
        `created_at` VARCHAR(100) NOT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `module_records` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `module_key` VARCHAR(100) NOT NULL,
        `record_type` VARCHAR(100) NOT NULL,
        `title` VARCHAR(255) DEFAULT '',
        `data_json` LONGTEXT NOT NULL,
        `status` VARCHAR(50) DEFAULT 'active',
        `created_at` VARCHAR(100) NOT NULL,
        `updated_at` VARCHAR(100) NOT NULL,
        INDEX `idx_modrec_key` (`module_key`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `narcotic_prescriptions` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `sale_id` INT NULL,
        `invoice_no` VARCHAR(100) NOT NULL,
        `product_id` INT NULL,
        `product_name` VARCHAR(255) NOT NULL,
        `quantity` DOUBLE DEFAULT 1.0,
        `patient_name` VARCHAR(255) NOT NULL,
        `patient_cnic` VARCHAR(50) DEFAULT '',
        `patient_phone` VARCHAR(50) DEFAULT '',
        `doctor_name` VARCHAR(255) NOT NULL,
        `doctor_license_no` VARCHAR(100) DEFAULT '',
        `clinic_hospital` VARCHAR(255) DEFAULT '',
        `prescription_date` VARCHAR(100) DEFAULT '',
        `dispensed_at` VARCHAR(100) NOT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `product_group_prices` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `product_id` INT NOT NULL,
        `variation_id` INT NOT NULL DEFAULT 0,
        `selling_price_group_id` INT NOT NULL,
        `group_price` DOUBLE NOT NULL DEFAULT 0.0,
        `updated_at` VARCHAR(100) NOT NULL,
        UNIQUE KEY `uniq_pgp` (`product_id`, `variation_id`, `selling_price_group_id`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `product_locations` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `product_id` INT NOT NULL,
        `location_id` INT NOT NULL DEFAULT 1,
        `qty_available` DOUBLE NOT NULL DEFAULT 0.0,
        `updated_at` VARCHAR(100) DEFAULT '',
        UNIQUE KEY `uniq_prod_loc` (`product_id`, `location_id`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `receipt_printers` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(255) NOT NULL,
        `connection_type` VARCHAR(50) DEFAULT 'network',
        `capability_profile` VARCHAR(50) DEFAULT 'default',
        `paper_width` VARCHAR(20) DEFAULT '80mm',
        `char_per_line` INT DEFAULT 48,
        `ip_address` VARCHAR(100) DEFAULT '192.168.1.100',
        `port` INT DEFAULT 9100,
        `windows_printer_path` TEXT NULL,
        `is_default` TINYINT(1) DEFAULT 0,
        `is_kot_printer` TINYINT(1) DEFAULT 0,
        `auto_cut` TINYINT(1) DEFAULT 1,
        `open_cash_drawer` TINYINT(1) DEFAULT 0,
        `created_at` VARCHAR(100) NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `roles` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL UNIQUE,
        `display_name` VARCHAR(150) NOT NULL,
        `description` TEXT NULL,
        `is_system` TINYINT(1) DEFAULT 0,
        `created_at` VARCHAR(100) NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `role_permissions` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `role_id` INT NOT NULL,
        `permission_key` VARCHAR(150) NOT NULL,
        UNIQUE KEY `uniq_role_perm` (`role_id`, `permission_key`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `sms_gateways` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(150) NOT NULL,
        `provider` VARCHAR(100) NOT NULL,
        `api_url` TEXT NOT NULL,
        `api_key` TEXT NULL,
        `api_secret` TEXT NULL,
        `sender_id` VARCHAR(100) NULL,
        `http_method` VARCHAR(20) DEFAULT 'POST',
        `payload_format` TEXT NULL,
        `is_active` TINYINT(1) DEFAULT 1,
        `created_at` VARCHAR(100) NOT NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
      '''
      CREATE TABLE IF NOT EXISTS `tax_groups` (
        `id` INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
        `name` VARCHAR(191) NOT NULL UNIQUE,
        `sub_tax_ids` TEXT NULL,
        `is_compound` TINYINT(1) DEFAULT 0,
        `effective_rate` DOUBLE DEFAULT 0.0,
        `is_active` TINYINT(1) DEFAULT 1,
        `created_at` VARCHAR(100) NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
      ''',
    ];
    for (final ddl in missingTableDdls) {
      await conn.execute(ddl);
    }

    // Full column parity across existing MySQL tables (v4-v36)
    const missingColumnsByTable = <String, Map<String, String>>{
      'business_locations': {
        'default_payment_accounts': 'TEXT NULL',
      },
      'business_settings': {
        'allow_overselling': 'TINYINT(1) DEFAULT 0',
        'auto_backup_enabled': 'TINYINT(1) DEFAULT 0',
        'auto_focus_barcode_search': 'TINYINT(1) DEFAULT 1',
        'auto_print_kot': 'TINYINT(1) DEFAULT 0',
        'auto_print_receipt': 'TINYINT(1) DEFAULT 0',
        'auto_send_whatsapp_receipt': 'TINYINT(1) DEFAULT 0',
        'auto_start_embedded_server': 'TINYINT(1) DEFAULT 1',
        'backup_frequency': 'TEXT NULL',
        'backup_interval_hours': 'INT DEFAULT 24',
        'backup_retention_count': 'INT DEFAULT 10',
        'blind_register_closing': 'TINYINT(1) DEFAULT 0',
        'compact_pos_product_list': 'TINYINT(1) DEFAULT 1',
        'confirm_before_cancel_sale': 'TINYINT(1) DEFAULT 1',
        'confirm_before_cash_sale': 'TINYINT(1) DEFAULT 1',
        'currency_placement': 'TEXT NULL',
        'currency_precision': 'INT DEFAULT 2',
        'custom_backup_dir': 'TEXT NULL',
        'date_format': 'TEXT NULL',
        'db_password': 'TEXT NULL',
        'default_barcode_type': 'TEXT NULL',
        'default_invoice_layout_id': 'INT NULL',
        'default_printer_id': 'INT NULL',
        'default_profit_percent': 'DOUBLE DEFAULT 25.0',
        'deployment_mode': 'TEXT NULL',
        'dl_warrantor': 'TEXT NULL',
        'drug_license_no': 'TEXT NULL',
        'embedded_server_port': 'INT DEFAULT 8080',
        'enable_bank_transfer': 'TINYINT(1) DEFAULT 1',
        'enable_bonus_system': 'TINYINT(1) DEFAULT 1',
        'enable_card_payment': 'TINYINT(1) DEFAULT 1',
        'enable_cheque_payment': 'TINYINT(1) DEFAULT 1',
        'enable_counter_token_queue': 'TINYINT(1) DEFAULT 0',
        'enable_credit_sale': 'TINYINT(1) DEFAULT 1',
        'enable_easypaisa': 'TINYINT(1) DEFAULT 1',
        'enable_jazzcash': 'TINYINT(1) DEFAULT 1',
        'enable_tax': 'TINYINT(1) DEFAULT 1',
        'enable_voice_search': 'TINYINT(1) DEFAULT 0',
        'fbr_pos_id': 'TEXT NULL',
        'financial_year_start_month': 'TEXT NULL',
        'fiscal_compliance_mode': 'TEXT NULL',
        'fiscal_lock_date': 'TEXT NULL',
        'hardware_id': 'TEXT NULL',
        'industry_presets': 'TEXT NULL',
        'invoice_print_copies': 'INT DEFAULT 1',
        'keyboard_shortcuts_json': 'TEXT NULL',
        'last_auto_backup_at': 'TEXT NULL',
        'last_sync_timestamp': 'TEXT NULL',
        'login_banner_path': 'TEXT NULL',
        'login_banner_url': 'TEXT NULL',
        'login_headline': 'TEXT NULL',
        'login_primary_color': 'TEXT NULL',
        'login_side_subtitle': 'TEXT NULL',
        'login_side_title': 'TEXT NULL',
        'login_subheadline': 'TEXT NULL',
        'logo_path': 'TEXT NULL',
        'pos_default_print_format': 'TEXT NULL',
        'prompt_walkin_customer_name': 'TINYINT(1) DEFAULT 0',
        'quantity_precision': 'INT DEFAULT 2',
        'receipt_header_note': 'TEXT NULL',
        'receipt_header_tagline': 'TEXT NULL',
        'receipt_paper_size': 'TEXT NULL',
        'receipt_return_policy': 'TEXT NULL',
        'server_host': 'TEXT NULL',
        'server_port': 'INT DEFAULT 8080',
        'session_timeout_minutes': 'INT DEFAULT 30',
        'show_barcode_on_receipt': 'TINYINT(1) DEFAULT 1',
        'show_cashier_name_on_receipt': 'TINYINT(1) DEFAULT 1',
        'show_customer_balance_on_receipt': 'TINYINT(1) DEFAULT 1',
        'show_logo_on_receipt': 'TINYINT(1) DEFAULT 1',
        'show_pos_product_panel': 'TINYINT(1) DEFAULT 1',
        'show_qr_on_receipt': 'TINYINT(1) DEFAULT 0',
        'show_tax_breakdown_on_receipt': 'TINYINT(1) DEFAULT 1',
        'start_date': 'TEXT NULL',
        'stock_accounting_method': 'TEXT NULL',
        'sync_api_key': 'TEXT NULL',
        'sync_auto_interval_minutes': 'INT DEFAULT 5',
        'sync_branch_id': 'INT DEFAULT 1',
        'sync_enabled': 'TINYINT(1) DEFAULT 0',
        'sync_server_url': 'TEXT NULL',
        'tax_inclusive_pricing': 'TINYINT(1) DEFAULT 0',
        'tax_number': 'TEXT NULL',
        'time_format': 'TEXT NULL',
        'time_zone': 'TEXT NULL',
        'touch_friendly_mode': 'TINYINT(1) DEFAULT 0',
        'transaction_edit_days': 'INT DEFAULT 30',
        'trial_start_date': 'TEXT NULL',
        'whatsapp_cloud_token': 'TEXT NULL',
        'whatsapp_phone_number_id': 'TEXT NULL',
        'zatca_vat_number': 'TEXT NULL',
      },
      'cash_registers': {
        'total_cash_in': 'DOUBLE DEFAULT 0.0',
        'total_cash_out': 'DOUBLE DEFAULT 0.0',
      },
      'categories': {
        'parent_id': 'INT NULL',
      },
      'contact_payments': {
        'bank_name': "VARCHAR(150) DEFAULT ''",
        'cheque_due_date': "VARCHAR(50) DEFAULT ''",
        'cheque_number': "VARCHAR(100) DEFAULT ''",
        'cheque_status': "VARCHAR(50) DEFAULT ''",
      },
      'contacts': {
        'customer_group_id': 'INT NULL',
        'is_default_walk_in': 'TINYINT(1) DEFAULT 0',
        'opening_balance': 'DOUBLE DEFAULT 0.0',
        'opening_balance_date': 'VARCHAR(50) NULL',
        'tax_number': 'VARCHAR(100) NULL',
      },
      'discounts': {
        'applicable_in_pos': 'TINYINT(1) DEFAULT 1',
        'buy_quantity': 'DOUBLE DEFAULT 0.0',
        'days_of_week': 'VARCHAR(100) NULL',
        'end_time': 'VARCHAR(20) NULL',
        'free_quantity': 'DOUBLE DEFAULT 0.0',
        'min_order_amount': 'DOUBLE DEFAULT 0.0',
        'min_quantity': 'DOUBLE DEFAULT 0.0',
        'product_id': 'INT NULL',
        'rule_type': "VARCHAR(50) DEFAULT 'percentage'",
        'start_time': 'VARCHAR(20) NULL',
      },
      'expenses': {
        'cash_register_id': 'INT NULL',
      },
      'financial_years': {
        'payables': 'DOUBLE DEFAULT 0.0',
        'receivables': 'DOUBLE DEFAULT 0.0',
      },
      'gym_members': {
        'end_date': 'VARCHAR(50) NULL',
        'fee_status': "VARCHAR(50) DEFAULT 'paid'",
        'locker_no': 'VARCHAR(50) NULL',
        'start_date': 'VARCHAR(50) NULL',
      },
      'invoice_layouts': {
        'design': "VARCHAR(50) DEFAULT 'classic'",
        'discount_label': "VARCHAR(100) DEFAULT 'Discount'",
        'enable_pos_sounds': 'TINYINT(1) DEFAULT 1',
        'font_size': 'INT DEFAULT 12',
        'highlight_color': "VARCHAR(20) DEFAULT '#1E3A8A'",
        'invoice_heading': "VARCHAR(100) DEFAULT 'INVOICE'",
        'paper_orientation': "VARCHAR(20) DEFAULT 'portrait'",
        'paper_size': "VARCHAR(20) DEFAULT '80mm'",
        'show_address': 'TINYINT(1) DEFAULT 1',
        'show_batch': 'TINYINT(1) DEFAULT 0',
        'show_brand': 'TINYINT(1) DEFAULT 0',
        'show_business_name': 'TINYINT(1) DEFAULT 1',
        'show_customer_balance': 'TINYINT(1) DEFAULT 1',
        'show_email': 'TINYINT(1) DEFAULT 0',
        'show_expiry': 'TINYINT(1) DEFAULT 0',
        'show_image': 'TINYINT(1) DEFAULT 0',
        'show_phone': 'TINYINT(1) DEFAULT 1',
        'show_qr_code': 'TINYINT(1) DEFAULT 0',
        'show_signature': 'TINYINT(1) DEFAULT 0',
        'show_sku': 'TINYINT(1) DEFAULT 1',
        'show_tax_number': 'TINYINT(1) DEFAULT 0',
        'show_total_in_words': 'TINYINT(1) DEFAULT 0',
        'show_warranty': 'TINYINT(1) DEFAULT 0',
        'signature_label': "VARCHAR(100) DEFAULT 'Authorized Signature'",
        'sub_total_label': "VARCHAR(100) DEFAULT 'Subtotal'",
        'tax_label': "VARCHAR(100) DEFAULT 'Tax'",
        'terms_text': 'TEXT NULL',
        'total_label': "VARCHAR(100) DEFAULT 'Total'",
      },
      'parked_sales': {
        'commission_agent_id': 'INT NULL',
        'commission_agent_name': "VARCHAR(150) DEFAULT ''",
        'customer_id': 'INT NULL',
        'discount_type': "VARCHAR(20) DEFAULT 'fixed'",
        'discount_value': 'DOUBLE DEFAULT 0.0',
        'is_tax_inclusive': 'TINYINT(1) DEFAULT 0',
        'is_wholesale': 'TINYINT(1) DEFAULT 0',
        'order_tax': 'DOUBLE DEFAULT 0.0',
        'shipping_charge': 'DOUBLE DEFAULT 0.0',
      },
      'payment_accounts': {
        'is_closed': 'TINYINT(1) DEFAULT 0',
      },
      'payment_transactions': {
        'account_id': 'INT NULL',
        'bank_name': "VARCHAR(150) DEFAULT ''",
        'cash_register_id': 'INT NULL',
        'cheque_cleared_at': "VARCHAR(100) DEFAULT ''",
        'cheque_due_date': "VARCHAR(50) DEFAULT ''",
        'cheque_number': "VARCHAR(100) DEFAULT ''",
        'cheque_status': "VARCHAR(50) DEFAULT ''",
        'expense_id': 'INT NULL',
      },
      'products': {
        'barcode_type': "VARCHAR(50) DEFAULT 'Code 128'",
        'brand_id': 'INT NULL',
        'category_id': 'INT NULL',
        'description': 'TEXT NULL',
        'image_color': 'VARCHAR(50) NULL',
        'image_path': 'TEXT NULL',
        'is_expirable': 'TINYINT(1) DEFAULT 0',
        'is_featured': 'TINYINT(1) DEFAULT 0',
        'manage_stock': 'TINYINT(1) DEFAULT 1',
        'rack_location': 'VARCHAR(100) NULL',
        'secondary_unit': 'VARCHAR(50) NULL',
        'secondary_units_json': 'TEXT NULL',
        'sub_category': "VARCHAR(150) DEFAULT ''",
        'sub_unit_ids': 'TEXT NULL',
        'tax_group_id': 'INT NULL',
        'tax_inclusive': 'TINYINT(1) DEFAULT 0',
        'tax_rate_id': 'INT NULL',
        'type': "VARCHAR(50) DEFAULT 'single'",
        'warranty': 'VARCHAR(150) NULL',
      },
      'purchase_return_items': {
        'unit_multiplier': 'DOUBLE DEFAULT 1.0',
        'variation_id': 'INT NULL',
        'variation_name': 'VARCHAR(150) NULL',
      },
      'purchase_returns': {
        'reason': 'TEXT NULL',
      },
      'purchases': {
        'additional_expenses': 'DOUBLE DEFAULT 0.0',
        'converted_from_po_id': 'INT NULL',
        'discount_amount': 'DOUBLE DEFAULT 0.0',
        'discount_type': "VARCHAR(20) DEFAULT 'none'",
        'document_path': 'TEXT NULL',
        'is_purchase_order': 'TINYINT(1) DEFAULT 0',
        'items_json': 'LONGTEXT NULL',
        'location_id': 'INT DEFAULT 1',
        'location_name': "VARCHAR(150) DEFAULT 'Main Branch HQ'",
        'note': 'TEXT NULL',
        'pay_term_number': 'INT NULL',
        'pay_term_type': "VARCHAR(20) DEFAULT 'days'",
        'payment_account_id': 'INT NULL',
        'payment_method': "VARCHAR(50) DEFAULT 'cash'",
        'payment_note': 'TEXT NULL',
        'purchase_date': "VARCHAR(100) DEFAULT ''",
        'shipping_charges': 'DOUBLE DEFAULT 0.0',
        'shipping_details': 'TEXT NULL',
        'tax_amount': 'DOUBLE DEFAULT 0.0',
        'tax_rate': 'DOUBLE DEFAULT 0.0',
      },
      'repair_jobs': {
        'checklist': 'TEXT NULL',
        'estimated_cost': 'DOUBLE DEFAULT 0.0',
        'issue': 'TEXT NULL',
        'used_parts': 'TEXT NULL',
      },
      'restaurant_tables': {
        'modifiers': 'TEXT NULL',
      },
      'sale_items': {
        'bonus_quantity': 'DOUBLE DEFAULT 0.0',
        'discount': 'DOUBLE DEFAULT 0.0',
        'discount_type': "VARCHAR(20) DEFAULT 'fixed'",
        'discount_value': 'DOUBLE DEFAULT 0.0',
        'expiry_date': 'VARCHAR(100) NULL',
        'fulfilled_quantity': 'DOUBLE DEFAULT 0.0',
        'net_tax_amount': 'DOUBLE DEFAULT 0.0',
        'pack_discount': 'DOUBLE DEFAULT 0.0',
        'tax_amount': 'DOUBLE DEFAULT 0.0',
        'tax_inclusive': 'TINYINT(1) DEFAULT 0',
        'tax_name': 'VARCHAR(100) NULL',
        'unit_cost_at_sale': 'DOUBLE DEFAULT 0.0',
        'unit_multiplier': 'DOUBLE DEFAULT 1.0',
        'unit_name': 'VARCHAR(50) NULL',
        'variation_id': 'INT NULL',
        'variation_name': 'VARCHAR(150) NULL',
      },
      'sale_return_items': {
        'destination': "VARCHAR(50) DEFAULT 'active'",
        'is_damaged': 'TINYINT(1) DEFAULT 0',
        'sale_item_id': 'INT NULL',
        'unit_multiplier': 'DOUBLE DEFAULT 1.0',
        'variation_id': 'INT NULL',
        'variation_name': 'VARCHAR(150) NULL',
      },
      'sale_returns': {
        'cash_register_id': 'INT NULL',
        'created_by': "VARCHAR(100) DEFAULT 'Admin'",
        'reason': 'TEXT NULL',
      },
      'sales': {
        'cash_register_id': 'INT NULL',
        'commission_agent_id': 'INT NULL',
        'commission_agent_name': "VARCHAR(150) DEFAULT ''",
        'commission_amount': 'DOUBLE DEFAULT 0.0',
        'commission_percent': 'DOUBLE DEFAULT 0.0',
        'converted_from_order_id': 'INT NULL',
        'converted_from_quotation_id': 'INT NULL',
        'converted_to_sale_id': 'INT NULL',
        'delivery_mode': "VARCHAR(50) DEFAULT 'counter'",
        'discount_amount': 'DOUBLE DEFAULT 0.0',
        'due_amount': 'DOUBLE DEFAULT 0.0',
        'location_id': 'INT DEFAULT 1',
        'order_status': "VARCHAR(50) DEFAULT ''",
        'project_address': 'TEXT NULL',
        'project_name': 'VARCHAR(255) NULL',
        'sale_type': "VARCHAR(50) DEFAULT 'final'",
        'table_id': 'INT NULL',
        'table_name': 'VARCHAR(100) NULL',
        'tax_breakdown_json': 'TEXT NULL',
        'tax_group_id': 'INT NULL',
        'user_name': 'VARCHAR(150) NULL',
        'waiter_id': 'INT NULL',
        'waiter_name': 'VARCHAR(150) NULL',
        'warranty_summary': 'TEXT NULL',
      },
      'sync_queue': {
        'attempts': 'INT DEFAULT 0',
        'conflict_resolution': "VARCHAR(50) DEFAULT ''",
        'entity_updated_at': "VARCHAR(100) DEFAULT ''",
        'next_retry_at': "VARCHAR(100) DEFAULT ''",
        'payload': 'LONGTEXT NULL',
      },
      'units': {
        'category': "VARCHAR(50) DEFAULT 'count'",
        'unit_role': "VARCHAR(50) DEFAULT 'base'",
      },
      'users': {
        'can_access_inventory': 'TINYINT(1) DEFAULT 0',
        'can_access_khata': 'TINYINT(1) DEFAULT 1',
        'can_access_reports': 'TINYINT(1) DEFAULT 0',
        'can_access_settings': 'TINYINT(1) DEFAULT 0',
        'can_delete_sale': 'TINYINT(1) DEFAULT 0',
        'can_edit_price': 'TINYINT(1) DEFAULT 0',
        'can_give_discount': 'TINYINT(1) DEFAULT 1',
        'can_manage_users': 'TINYINT(1) DEFAULT 0',
        'can_process_return': 'TINYINT(1) DEFAULT 0',
        'can_view_cost_price': 'TINYINT(1) DEFAULT 0',
        'failed_login_attempts': 'INT DEFAULT 0',
        'locked_until': 'VARCHAR(100) NULL',
        'max_discount_percent': 'DOUBLE DEFAULT 5.0',
        'must_change_password': 'TINYINT(1) DEFAULT 0',
        'password_changed_at': 'VARCHAR(100) NULL',
        'permissions': 'TEXT NULL',
        'role_id': 'INT NULL',
      },
    };
    for (final tableEntry in missingColumnsByTable.entries) {
      for (final colEntry in tableEntry.value.entries) {
        await _addMySqlColumnIfMissing(
          conn,
          tableEntry.key,
          colEntry.key,
          colEntry.value,
        );
      }
    }
  }

  static Future<void> _seedSettings(
      MySQLConnection conn, BusinessSettings s) async {
    try {
      await conn.execute('''
        INSERT INTO `business_settings` (
          `id`, `business_name`, `branch_name`, `currency_symbol`, `currency_code`,
          `default_tax_rate`, `phone`, `email`, `address`, `invoice_prefix`,
          `receipt_footer`, `purchase_key`, `business_type`, `sync_mode`, `enabled_modules`,
          `primary_db_type`, `db_host`, `db_port`, `db_name`, `db_user`, `is_configured`
        ) VALUES (
          1, :bizName, :branchName, :curSym, :curCode,
          :taxRate, :phone, :email, :addr, :invPrefix,
          :rcptFooter, :licKey, :bizType, :syncMode, :mods,
          :dbType, :dbHost, :dbPort, :dbName, :dbUser, 1
        ) ON DUPLICATE KEY UPDATE
          `business_name` = VALUES(`business_name`),
          `branch_name` = VALUES(`branch_name`),
          `currency_symbol` = VALUES(`currency_symbol`),
          `currency_code` = VALUES(`currency_code`),
          `business_type` = VALUES(`business_type`),
          `purchase_key` = VALUES(`purchase_key`),
          `is_configured` = 1,
          `primary_db_type` = VALUES(`primary_db_type`),
          `db_host` = VALUES(`db_host`),
          `db_port` = VALUES(`db_port`),
          `db_name` = VALUES(`db_name`),
          `db_user` = VALUES(`db_user`),
          `updated_at` = NOW();
      ''', {
        'bizName': s.businessName,
        'branchName': s.branchName,
        'curSym': s.currencySymbol,
        'curCode': s.currencyCode,
        'taxRate': s.defaultTaxRate,
        'phone': s.phone,
        'email': s.email,
        'addr': s.address,
        'invPrefix': s.invoicePrefix,
        'rcptFooter': s.receiptFooter,
        'licKey': s.purchaseKey,
        'bizType': s.businessType,
        'syncMode': s.syncMode,
        'mods': s.enabledModules,
        'dbType': s.primaryDbType,
        'dbHost': s.dbHost,
        'dbPort': s.dbPort,
        'dbName': s.dbName,
        'dbUser': s.dbUser,
      });
    } catch (e) {
      debugPrint('Failed to seed business settings to MySQL: $e');
    }
  }

  static Future<void> _seedAdminUser(MySQLConnection conn, User user) async {
    try {
      await conn.execute('''
        INSERT INTO `users` (
          `name`, `username`, `password`, `email`, `phone`, `role`, `status`, `branch_id`, `branch_name`
        ) VALUES (
          :name, :username, :password, :email, :phone, :role, :status, :branchId, :branchName
        ) ON DUPLICATE KEY UPDATE
          `password` = VALUES(`password`),
          `email` = VALUES(`email`),
          `updated_at` = NOW();
      ''', {
        'name': user.name,
        'username': user.username,
        'password': user.password,
        'email': user.email,
        'phone': user.phone,
        'role': user.role,
        'status': user.status,
        'branchId': user.branchId,
        'branchName': user.branchName,
      });
    } catch (e) {
      debugPrint('Failed to seed admin user to MySQL: $e');
    }
  }
}
