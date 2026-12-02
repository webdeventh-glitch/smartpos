import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:path/path.dart' as p;
import 'app_logger.dart';
import 'windows_credential_store.dart';

/// Embedded Database Service for Smart POS Enterprise.
///
/// Enables packaging and auto-starting a local portable MySQL or MariaDB server
/// directly with SmartPOS without requiring Laragon, XAMPP, or external installers.
/// Provides lifecycle management (auto-start, auto-shutdown, health monitoring,
/// and LAN address discovery for multi-counter POS setups).
class EmbeddedDatabaseService {
  static const String _rootPasswordCredKey =
      'SmartPOS/EmbeddedMySqlRootPassword';
  static final ValueNotifier<bool> isRunning = ValueNotifier<bool>(false);
  static final ValueNotifier<String> statusText =
      ValueNotifier<String>('Stopped');
  static final ValueNotifier<String?> detectedEngine =
      ValueNotifier<String?>(null);

  static Process? _serverProcess;
  static Future<bool>? _startingFuture;
  static Timer? _healthCheckTimer;
  static int _activePort = 3307;
  static int get activePort => _activePort;

  /// Returns the base directory where SmartPOS stores its embedded database data
  static Directory getEmbeddedDataDir() {
    final localAppData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(localAppData, 'SmartPOS', 'embedded_mysql'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Discovers any available MySQL or MariaDB executable on this system,
  /// strictly preferring SmartPOS's bundled engine before external installs.
  static String? findEngineExecutable() {
    final searchPaths = <String>[];

    // 1. App-bundled engine folder inside active executable directory (Release/Installer)
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    searchPaths.add(p.join(exeDir, 'engine', 'mariadb', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(exeDir, 'engine', 'mysql', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(exeDir, 'mariadb', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(exeDir, 'mysql', 'bin', 'mysqld.exe'));

    // 2. Current working directory & Debug->Release sibling build engine folders
    final cwd = Directory.current.path;
    searchPaths.add(p.join(cwd, 'engine', 'mariadb', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(cwd, 'engine', 'mysql', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Release',
        'engine', 'mariadb', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(cwd, 'build', 'windows', 'x64', 'runner', 'Release',
        'engine', 'mysql', 'bin', 'mysqld.exe'));
    searchPaths.add(
        p.join(cwd, 'installer', 'engine', 'mariadb', 'bin', 'mysqld.exe'));
    searchPaths
        .add(p.join(cwd, 'installer', 'engine', 'mysql', 'bin', 'mysqld.exe'));

    // Also check sibling Release folder relative to Debug runner exeDir
    final runnerParent = File(exeDir).parent.path;
    searchPaths.add(p.join(
        runnerParent, 'Release', 'engine', 'mariadb', 'bin', 'mysqld.exe'));
    searchPaths.add(p.join(
        runnerParent, 'Release', 'engine', 'mysql', 'bin', 'mysqld.exe'));

    // 3. User LocalAppData engine directory
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    if (localAppData.isNotEmpty) {
      searchPaths.add(p.join(
          localAppData, 'SmartPOS', 'engine', 'mariadb', 'bin', 'mysqld.exe'));
      searchPaths.add(p.join(
          localAppData, 'SmartPOS', 'engine', 'mysql', 'bin', 'mysqld.exe'));
    }

    // 4. Fallback: Local Laragon / XAMPP binary (still runs isolated on SmartPOS port 3307 + SmartPOS dataDir)
    for (final drive in const ['C', 'D', 'E', 'F']) {
      final laragonMysql = '$drive:\\laragon\\bin\\mysql';
      if (Directory(laragonMysql).existsSync()) {
        try {
          final entries = Directory(laragonMysql).listSync();
          for (final entry in entries) {
            if (entry is Directory) {
              final cand = p.join(entry.path, 'bin', 'mysqld.exe');
              if (File(cand).existsSync()) {
                searchPaths.add(cand);
              }
            }
          }
        } catch (_) {}
      }
      searchPaths.add('$drive:\\xampp\\mysql\\bin\\mysqld.exe');
    }

    for (final path in searchPaths) {
      if (File(path).existsSync()) {
        detectedEngine.value = path;
        return path;
      }
    }

    detectedEngine.value = null;
    return null;
  }

  /// Checks if a network port is already actively listening
  static Future<bool> isPortOpen(int port, {String host = '127.0.0.1'}) async {
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 600),
      );
      await socket.close();
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Scans for an available, unblocked network port (e.g. checks 3307, 3308, 3309, etc.)
  static Future<int> findAvailablePort({int startPort = 3307}) async {
    for (int port = startPort; port < startPort + 50; port++) {
      if (!await isPortOpen(port)) {
        return port;
      }
    }
    return startPort;
  }

  /// Generates a tailored my.ini configuration file for the embedded server
  static File _ensureConfigFile(
    String engineExe,
    int port,
    Directory dataDir, {
    bool allowLanAccess = false,
  }) {
    final parentDir = dataDir.parent;
    final configFile = File(p.join(parentDir.path, 'my.ini'));
    final binDir = File(engineExe).parent.path;
    final basedir = File(engineExe).parent.parent.path.replaceAll(r'\', '/');
    final datadirPath = dataDir.path.replaceAll(r'\', '/');
    final logErrorPath =
        p.join(parentDir.path, 'mysqld_error.log').replaceAll(r'\', '/');
    final bindAddr = allowLanAccess ? '0.0.0.0' : '127.0.0.1';
    final isMariaDb =
        File(p.join(binDir, 'mysql_install_db.exe')).existsSync() ||
            engineExe.toLowerCase().contains('mariadb');
    final authPluginLine = isMariaDb
        ? ''
        : 'default_authentication_plugin=mysql_native_password\n';

    // Note: Do NOT set skip-name-resolve here; fresh --initialize-insecure only
    // seeds 'root'@'localhost', and skip-name-resolve blocks TCP 127.0.0.1 with
    // Error 1130 before _secureRootUser can grant 'root'@'127.0.0.1'.
    final configContent = '''
[mysqld]
port=$port
bind-address=$bindAddr
basedir="$basedir"
datadir="$datadirPath"
log-error="$logErrorPath"
default_storage_engine=InnoDB
innodb_buffer_pool_size=64M
innodb_log_file_size=16M
max_connections=50
character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci
${authPluginLine}sql_mode=NO_ENGINE_SUBSTITUTION
''';

    configFile.writeAsStringSync(configContent);
    return configFile;
  }

  /// Ensures the MySQL data directory is initialized (runs --initialize-insecure if needed)
  static Future<bool> _ensureInitialized(
      String engineExe, Directory dataDir) async {
    if (dataDir.existsSync() && dataDir.listSync().isNotEmpty) {
      return true; // Already initialized
    }

    dataDir.createSync(recursive: true);
    AppLogger.info('EmbeddedDatabase',
        'Initializing clean embedded MySQL data directory at ${dataDir.path}...');

    try {
      final binDir = File(engineExe).parent.path;
      final basedir = File(engineExe).parent.parent.path;
      final installDbExe = p.join(binDir, 'mysql_install_db.exe');

      if (File(installDbExe).existsSync()) {
        // MariaDB style
        final res = await Process.run(
          installDbExe,
          ['--basedir=$basedir', '--datadir=${dataDir.path}'],
          runInShell: false,
        );
        AppLogger.info(
            'EmbeddedDatabase', 'mysql_install_db exited with ${res.exitCode}');
        return res.exitCode == 0;
      } else {
        // MySQL 8.0 / 5.7 style — force mysql_native_password during bootstrap
        // so mysql_client_plus never hits caching_sha2_password AuthSwitchRequest (0xFE).
        final res = await Process.run(
          engineExe,
          [
            '--initialize-insecure',
            '--default-authentication-plugin=mysql_native_password',
            '--basedir=$basedir',
            '--datadir=${dataDir.path}',
            '--console',
          ],
          runInShell: false,
        );
        AppLogger.info('EmbeddedDatabase',
            'mysqld --initialize-insecure exited with ${res.exitCode}');
        return res.exitCode == 0;
      }
    } catch (e, st) {
      AppLogger.error('EmbeddedDatabase',
          'Failed initializing embedded data directory', e, st);
      return false;
    }
  }

  /// Starts the embedded MySQL/MariaDB server as a background service
  static Future<bool> startServer({
    int port = 3307,
    bool allowLanAccess = false,
  }) {
    if (_startingFuture != null) {
      return _startingFuture!;
    }
    final fut = _startServerInternal(
      port: port,
      allowLanAccess: allowLanAccess,
    );
    _startingFuture = fut;
    return fut.whenComplete(() {
      if (identical(_startingFuture, fut)) {
        _startingFuture = null;
      }
    });
  }

  /// Terminates a stale embedded mysqld process listening on [port] (never 3306).
  static Future<void> _killStaleEmbeddedProcessOnPort(int port) async {
    if (!Platform.isWindows || port == 3306) return;
    try {
      await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-Command',
          'Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | '
              'Select-Object -ExpandProperty OwningProcess -Unique | '
              'Where-Object { \$_ -gt 0 } | '
              'ForEach-Object { Stop-Process -Id \$_ -Force -ErrorAction SilentlyContinue }',
        ],
        runInShell: false,
      );
      for (int i = 0; i < 10; i++) {
        await Future.delayed(const Duration(milliseconds: 250));
        if (!await isPortOpen(port)) break;
      }
    } catch (_) {}
  }

  static Future<bool> _startServerInternal({
    required int port,
    required bool allowLanAccess,
  }) async {
    _activePort = port;

    final embeddedDir = getEmbeddedDataDir();
    final existingIni = File(p.join(embeddedDir.path, 'my.ini'));
    final existingIniText =
        existingIni.existsSync() ? existingIni.readAsStringSync() : '';
    final hasLegacySkipNameResolve =
        existingIniText.contains('skip-name-resolve');
    final needsLanRebind = allowLanAccess &&
        port != 3306 &&
        existingIniText.contains('bind-address=127.0.0.1');

    // 1. Check if server is already running on this port
    if (await isPortOpen(port)) {
      if ((hasLegacySkipNameResolve || needsLanRebind) && port != 3306) {
        AppLogger.info(
            'EmbeddedDatabase',
            needsLanRebind
                ? 'Restarting embedded MySQL on port $port to enable LAN 0.0.0.0 binding...'
                : 'Restarting embedded MySQL on port $port to clear legacy skip-name-resolve config...');
        await stopServer(port: port);
        if (await isPortOpen(port)) {
          await _killStaleEmbeddedProcessOnPort(port);
        }
      } else {
        final ready = await _ensureDatabaseExists(port: port);
        if (ready) {
          isRunning.value = true;
          statusText.value = 'Running (Port $port)';
          AppLogger.info('EmbeddedDatabase',
              'Database server is already running and active on port $port');
          _startHealthCheck(port);
          if (allowLanAccess) {
            allowWindowsFirewall(port: port);
          }
          return true;
        }
        // If existing instance rejected 127.0.0.1 with 1130, restart cleanly
        if (port != 3306) {
          await _killStaleEmbeddedProcessOnPort(port);
        }
      }
    }

    // 2. Discover engine executable
    final engineExe = findEngineExecutable();
    if (engineExe == null) {
      statusText.value = 'No engine binary found';
      AppLogger.warning('EmbeddedDatabase',
          'Cannot start embedded server: No mysqld.exe found in engine/ or system paths.');
      return false;
    }

    final dataDir = Directory(p.join(embeddedDir.path, 'data'));
    final wasInitialized =
        dataDir.existsSync() && dataDir.listSync().isNotEmpty;

    // 3. Ensure data directory is initialized
    final initOk = await _ensureInitialized(engineExe, dataDir);
    if (!initOk) {
      isRunning.value = false;
      statusText.value = 'Initialization failed';
      AppLogger.error('EmbeddedDatabase',
          'Aborting embedded MySQL startup because data directory initialization failed.');
      return false;
    }

    // 4. Generate my.ini config (never bind 0.0.0.0 before root password is set)
    final bindAddr =
        (allowLanAccess && wasInitialized) ? '0.0.0.0' : '127.0.0.1';
    final configFile = _ensureConfigFile(
      engineExe,
      port,
      dataDir,
      allowLanAccess: allowLanAccess && wasInitialized,
    );

    statusText.value = 'Starting on port $port...';
    AppLogger.info('EmbeddedDatabase',
        'Launching $engineExe on $bindAddr:$port with config ${configFile.path}...');

    try {
      // Use ProcessStartMode.normal (CREATE_NO_WINDOW on Windows) so mysqld
      // runs silently in the background without opening a black console window.
      _serverProcess = await Process.start(
        engineExe,
        [
          '--defaults-file=${configFile.path}',
          '--port=$port',
          '--bind-address=$bindAddr',
          '--standalone',
        ],
        mode: ProcessStartMode.normal,
        runInShell: false,
      );
      _serverProcess!.stdout.drain<void>().ignore();
      _serverProcess!.stderr.drain<void>().ignore();

      // Poll until port opens (up to 12 seconds)
      bool portReady = false;
      for (int i = 0; i < 24; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (await isPortOpen(port)) {
          portReady = true;
          break;
        }
      }

      if (portReady) {
        isRunning.value = true;
        statusText.value = 'Running (Port $port)';
        AppLogger.info('EmbeddedDatabase',
            'Embedded database server successfully started and accepting connections on $bindAddr:$port');
        _startHealthCheck(port);
        await _ensureDatabaseExists(port: port);
        if (allowLanAccess && !wasInitialized) {
          // Re-bind to 0.0.0.0 only AFTER the root password has been locked down on 127.0.0.1
          await stopServer(port: port);
          return await _startServerInternal(port: port, allowLanAccess: true);
        }
        if (allowLanAccess) {
          allowWindowsFirewall(port: port);
        }
        return true;
      } else {
        isRunning.value = false;
        statusText.value = 'Failed to bind port $port';
        AppLogger.error('EmbeddedDatabase',
            'Server process started but port $port did not respond in time.');
        return false;
      }
    } catch (e, st) {
      isRunning.value = false;
      statusText.value = 'Error: $e';
      AppLogger.error('EmbeddedDatabase',
          'Exception while starting embedded server', e, st);
      return false;
    }
  }

  /// Returns the Credential Store password for the local embedded MySQL root user, if set.
  static Future<String?> getStoredRootPassword() async {
    final secret =
        await WindowsCredentialStore.readSecret(_rootPasswordCredKey);
    if (secret == null || secret.trim().isEmpty) return null;
    return secret;
  }

  /// Reads or provisions a CSPRNG root password for the embedded MySQL engine.
  static Future<String> getOrCreateRootPassword() async {
    final existing = await getStoredRootPassword();
    if (existing != null) return existing;

    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    final generated = base64UrlEncode(bytes).replaceAll('=', '');
    final storedOk = await WindowsCredentialStore.writeSecret(
      targetName: _rootPasswordCredKey,
      secret: generated,
    );
    if (!storedOk) {
      throw StateError(
        'Failed to persist embedded MySQL root password to Windows Credential Manager.',
      );
    }
    return generated;
  }

  /// Replaces an insecure empty root password (from initial setup or legacy installs)
  /// with the per-machine CSPRNG password stored in Windows Credential Manager.
  static Future<void> _secureRootUser(
      MySQLConnection conn, String newPassword) async {
    final escapedPw = newPassword.replaceAll("'", "''");
    final hosts = <String>{'localhost', '127.0.0.1'};
    try {
      final res =
          await conn.execute("SELECT Host FROM mysql.user WHERE User = 'root'");
      for (final row in res.rows) {
        final h = row.colAt(0)?.trim();
        if (h != null && h.isNotEmpty) hosts.add(h);
      }
    } catch (_) {}

    for (final host in hosts) {
      final cleanHost = host.replaceAll("'", "''");
      try {
        await conn.execute(
          "ALTER USER 'root'@'$cleanHost' IDENTIFIED WITH mysql_native_password BY '$escapedPw'",
        );
      } catch (_) {
        try {
          await conn.execute(
            "ALTER USER 'root'@'$cleanHost' IDENTIFIED BY '$escapedPw'",
          );
        } catch (_) {
          try {
            await conn.execute(
              "SET PASSWORD FOR 'root'@'$cleanHost' = '$escapedPw'",
            );
          } catch (_) {
            try {
              await conn.execute(
                "SET PASSWORD FOR 'root'@'$cleanHost' = PASSWORD('$escapedPw')",
              );
            } catch (_) {}
          }
        }
      }
    }

    // Explicitly create & grant 'root'@'127.0.0.1' and 'root'@'%' so TCP loopback
    // and multi-counter LAN connections never hit Error 1130.
    for (final grantHost in const ['127.0.0.1', '%']) {
      try {
        await conn.execute(
          "CREATE USER IF NOT EXISTS 'root'@'$grantHost' IDENTIFIED WITH mysql_native_password BY '$escapedPw'",
        );
      } catch (_) {
        try {
          await conn.execute(
            "CREATE USER IF NOT EXISTS 'root'@'$grantHost' IDENTIFIED BY '$escapedPw'",
          );
        } catch (_) {}
      }
      try {
        await conn.execute(
          "GRANT ALL PRIVILEGES ON *.* TO 'root'@'$grantHost' WITH GRANT OPTION",
        );
      } catch (_) {}
    }

    try {
      await conn.execute('FLUSH PRIVILEGES');
    } catch (_) {}
  }

  /// Gracefully shuts down the embedded database server
  static Future<bool> stopServer({int port = 3307}) async {
    _healthCheckTimer?.cancel();
    _healthCheckTimer = null;

    statusText.value = 'Stopping...';
    final engineExe = findEngineExecutable();

    if (engineExe != null) {
      final binDir = File(engineExe).parent.path;
      final adminExe = p.join(binDir, 'mysqladmin.exe');

      if (File(adminExe).existsSync()) {
        try {
          AppLogger.info('EmbeddedDatabase',
              'Sending graceful shutdown signal via mysqladmin on port $port...');
          final storedPw = await getStoredRootPassword();
          var res = await Process.run(
            adminExe,
            [
              '--protocol=TCP',
              '-h',
              '127.0.0.1',
              '-P',
              '$port',
              '-u',
              'root',
              'shutdown'
            ],
            environment: (storedPw != null && storedPw.isNotEmpty)
                ? {'MYSQL_PWD': storedPw}
                : null,
            runInShell: false,
          );
          if (res.exitCode != 0 && storedPw != null && storedPw.isNotEmpty) {
            await Process.run(
              adminExe,
              [
                '--protocol=TCP',
                '-h',
                '127.0.0.1',
                '-P',
                '$port',
                '-u',
                'root',
                'shutdown'
              ],
              runInShell: false,
            );
          }
        } catch (_) {}
      }
    }

    if (_serverProcess != null) {
      try {
        _serverProcess?.kill();
      } catch (_) {}
      _serverProcess = null;
    }

    // Wait until port closes
    for (int i = 0; i < 10; i++) {
      await Future.delayed(const Duration(milliseconds: 300));
      if (!await isPortOpen(port)) {
        break;
      }
    }

    if (await isPortOpen(port) && port != 3306) {
      await _killStaleEmbeddedProcessOnPort(port);
    }

    final stillOpen = await isPortOpen(port);
    isRunning.value = stillOpen;
    statusText.value = stillOpen ? 'Running (External Process)' : 'Stopped';
    return !stillOpen;
  }

  /// Uses the bundled native `mysql.exe` CLI (which natively speaks MySQL 8's
  /// `caching_sha2_password` handshake) to convert `root` accounts to
  /// `mysql_native_password` and create [cleanDb] so Dart's `mysql_client_plus`
  /// never encounters `Unsupported generic packet [254, caching_sha2_password]`.
  static Future<bool> _provisionViaMysqlCli({
    required int port,
    required String targetPassword,
    required String cleanDb,
  }) async {
    final engineExe = findEngineExecutable();
    if (engineExe == null) return false;
    final binDir = File(engineExe).parent.path;
    final mysqlCli = File(p.join(binDir, 'mysql.exe'));
    if (!mysqlCli.existsSync()) return false;

    final isMariaDb =
        File(p.join(binDir, 'mysql_install_db.exe')).existsSync() ||
            engineExe.toLowerCase().contains('mariadb');
    final escapedPw = targetPassword.replaceAll("'", "''");
    final sql = isMariaDb
        ? "ALTER USER 'root'@'localhost' IDENTIFIED BY '$escapedPw'; "
            "CREATE USER IF NOT EXISTS 'root'@'127.0.0.1' IDENTIFIED BY '$escapedPw'; "
            "GRANT ALL PRIVILEGES ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION; "
            "CREATE USER IF NOT EXISTS 'root'@'%' IDENTIFIED BY '$escapedPw'; "
            "GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION; "
            "FLUSH PRIVILEGES; "
            "CREATE DATABASE IF NOT EXISTS `$cleanDb` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
        : "ALTER USER 'root'@'localhost' IDENTIFIED WITH mysql_native_password BY '$escapedPw'; "
            "CREATE USER IF NOT EXISTS 'root'@'127.0.0.1' IDENTIFIED WITH mysql_native_password BY '$escapedPw'; "
            "ALTER USER 'root'@'127.0.0.1' IDENTIFIED WITH mysql_native_password BY '$escapedPw'; "
            "GRANT ALL PRIVILEGES ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION; "
            "CREATE USER IF NOT EXISTS 'root'@'%' IDENTIFIED WITH mysql_native_password BY '$escapedPw'; "
            "ALTER USER 'root'@'%' IDENTIFIED WITH mysql_native_password BY '$escapedPw'; "
            "GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION; "
            "FLUSH PRIVILEGES; "
            "CREATE DATABASE IF NOT EXISTS `$cleanDb` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;";

    // Try empty password first (fresh --initialize-insecure), then stored password
    for (final candidatePw in <String?>['', targetPassword]) {
      try {
        final args = <String>[
          '--protocol=TCP',
          '-h',
          '127.0.0.1',
          '-P',
          '$port',
          '-u',
          'root',
          if (!isMariaDb) '--get-server-public-key',
          '-e',
          sql,
        ];
        final env = (candidatePw != null && candidatePw.isNotEmpty)
            ? <String, String>{'MYSQL_PWD': candidatePw}
            : null;
        final res = await Process.run(
          mysqlCli.path,
          args,
          environment: env,
          runInShell: false,
        );
        if (res.exitCode == 0) {
          AppLogger.info('EmbeddedDatabase',
              'Upgraded embedded MySQL root auth plugin to mysql_native_password via mysql.exe on port $port.');
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Automatically ensures the default smartpos database exists and locks root credentials.
  /// Returns `false` if the server rejected the TCP host (e.g. Error 1130).
  static Future<bool> _ensureDatabaseExists(
      {int port = 3307, String dbName = 'smartpos'}) async {
    final cleanDb = RegExp(r'^[a-zA-Z0-9_]{1,64}$').hasMatch(dbName.trim())
        ? dbName.trim()
        : 'smartpos';
    final targetPassword = await getOrCreateRootPassword();
    try {
      MySQLConnection? conn;
      bool securedSuccessfully = false;
      try {
        conn = await MySQLConnection.createConnection(
          host: '127.0.0.1',
          port: port,
          userName: 'root',
          password: targetPassword,
          databaseName: null,
          secure: false,
        );
        await conn.connect();
        securedSuccessfully = true;
      } catch (e) {
        try {
          await conn?.close();
        } catch (_) {}
        conn = null;
        final errStr = e.toString();
        if (errStr.contains('1130')) {
          AppLogger.warning('EmbeddedDatabase',
              'Embedded MySQL rejected 127.0.0.1 with 1130: $e');
          return false;
        }
        // If root still uses MySQL 8's caching_sha2_password, convert it via native mysql.exe CLI
        if (errStr.contains('MySQLProtocolException') ||
            errStr.contains('99, 97, 99, 104')) {
          final migrated = await _provisionViaMysqlCli(
            port: port,
            targetPassword: targetPassword,
            cleanDb: cleanDb,
          );
          if (migrated) return true;
        }
      }

      if (!securedSuccessfully) {
        try {
          conn = await MySQLConnection.createConnection(
            host: '127.0.0.1',
            port: port,
            userName: 'root',
            password: '',
            databaseName: null,
            secure: false,
          );
          await conn.connect();
          await _secureRootUser(conn, targetPassword);
          AppLogger.info('EmbeddedDatabase',
              'Provisioned and locked embedded MySQL root account with Credential Store secret.');
        } catch (e) {
          try {
            await conn?.close();
          } catch (_) {}
          conn = null;
          final migrated = await _provisionViaMysqlCli(
            port: port,
            targetPassword: targetPassword,
            cleanDb: cleanDb,
          );
          if (migrated) return true;
          rethrow;
        }
      }

      await conn!.execute(
          'CREATE DATABASE IF NOT EXISTS `$cleanDb` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;');
      await conn.close();
      AppLogger.info('EmbeddedDatabase',
          'Ensured database `$cleanDb` is ready on embedded MySQL port $port');
      return true;
    } catch (e) {
      AppLogger.warning('EmbeddedDatabase',
          'Could not auto-create database `$cleanDb` (may already exist or requires password): $e');
      return !e.toString().contains('1130');
    }
  }

  /// Starts periodic background health check polling
  static void _startHealthCheck(int port) {
    _healthCheckTimer?.cancel();
    _healthCheckTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      final open = await isPortOpen(port);
      if (isRunning.value != open) {
        isRunning.value = open;
        statusText.value = open ? 'Running (Port $port)' : 'Stopped';
      }
    });
  }

  /// Fetches local IPv4 addresses so other POS counters on LAN can easily connect
  static Future<List<String>> getLocalLanIpAddresses() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.address.isNotEmpty) {
            ips.add(addr.address);
          }
        }
      }
    } catch (_) {}
    return ips;
  }

  /// Configures Windows Defender Firewall to allow incoming local LAN connections
  static Future<bool> allowWindowsFirewall({int port = 3307}) async {
    if (!Platform.isWindows) return true;
    try {
      final ruleName = 'Smart POS Enterprise (Port $port)';
      // Remove any existing duplicate rule before re-adding cleanly
      await Process.run(
        'netsh',
        [
          'advfirewall',
          'firewall',
          'delete',
          'rule',
          'name=$ruleName',
        ],
        runInShell: false,
      );
      final res = await Process.run(
        'netsh',
        [
          'advfirewall',
          'firewall',
          'add',
          'rule',
          'name=$ruleName',
          'dir=in',
          'action=allow',
          'protocol=TCP',
          'localport=$port',
          'profile=any',
        ],
        runInShell: false,
      );
      AppLogger.info('EmbeddedDatabase',
          'Windows Defender Firewall rule configured for port $port (exitCode ${res.exitCode})');
      return res.exitCode == 0;
    } catch (e, st) {
      AppLogger.warning('EmbeddedDatabase',
          'Could not run netsh for Windows Firewall: $e', e, st);
      return false;
    }
  }
}
