import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'models/models.dart';
import 'repositories/base_repository.dart';
import 'services/app_logger.dart';
import 'services/backup_update_service.dart';
import 'services/database_service.dart';
import 'services/localization_service.dart';
import 'services/pdf_export_service.dart';
import 'services/theme_service.dart';
import 'services/urdu_font_service.dart';
import 'services/auth_service.dart';
import 'services/qulop_service.dart';
import 'services/cloud_sync_service.dart';
import 'services/lan_realtime_service.dart';
import 'services/local_api_service.dart';
import 'services/embedded_database_service.dart';
import 'services/mysql_service.dart';
import 'screens/auth/force_password_change_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/qulop_lockout_screen.dart';
import 'screens/setup/setup_wizard_screen.dart';
import 'screens/main_shell.dart';

List<String> _appLaunchArgs = const [];
bool _handledLaunchResetArg = false;

void main([List<String> args = const []]) {
  runZonedGuarded(() {
    _appLaunchArgs = args;
    _handledLaunchResetArg = false;
    WidgetsFlutterBinding.ensureInitialized();
    BaseRepository.enforceStrictUnauthenticatedRbac = true;
    AppLogger.info(
      'Startup',
      'Smart POS Dart engine initialized (exe=${Platform.resolvedExecutable}, logs=${AppLogger.getLogsDirectory().path})',
    );
    ThemeService.loadSavedTheme();

    FlutterError.onError = (FlutterErrorDetails details) {
      AppLogger.critical(
        'FlutterError',
        details.exceptionAsString(),
        details.exception,
        details.stack,
      );
      FlutterError.presentError(details);
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      AppLogger.critical(
          'PlatformDispatcher', 'Uncaught async error', error, stack);
      return true;
    };

    runApp(const ProviderScope(child: SmartPosApp()));
  }, (Object error, StackTrace stack) {
    AppLogger.critical('RootZone', 'Uncaught zone error', error, stack);
  });
}

class SmartPosApp extends StatelessWidget {
  const SmartPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, currentMode, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: ThemeService.touchFriendlyNotifier,
          builder: (context, _, __) {
            return ValueListenableBuilder<BusinessSettings?>(
              valueListenable: PosLocalization.settingsNotifier,
              builder: (context, activeSettings, _) {
                return ValueListenableBuilder<String>(
                  valueListenable: UrduFontService.fontChangeNotifier,
                  builder: (context, _, __) {
                    return MaterialApp(
                      title:
                          'Smart POS System - Advanced ERP & Retail Terminal',
                      debugShowCheckedModeBanner: false,
                      localizationsDelegates: const [
                        GlobalMaterialLocalizations.delegate,
                        GlobalWidgetsLocalizations.delegate,
                        GlobalCupertinoLocalizations.delegate,
                      ],
                      supportedLocales: const [
                        Locale('en'),
                        Locale('ur'),
                        Locale('ar'),
                        Locale('fa'),
                        Locale('ps'),
                        Locale('es'),
                        Locale('nl'),
                      ],
                      themeMode: currentMode,
                      theme: ThemeService.buildLightTheme(activeSettings),
                      darkTheme: ThemeService.buildDarkTheme(activeSettings),
                      scrollBehavior: ThemeService.scrollBehavior,
                      builder: (context, child) {
                        final mq = MediaQuery.of(context);
                        final fontScale =
                            UrduFontService.uiTextScaleFactor(activeSettings);
                        final baseScale = mq.textScaler.scale(1.0);
                        return MediaQuery(
                          data: fontScale == 1.0
                              ? mq
                              : mq.copyWith(
                                  textScaler:
                                      TextScaler.linear(baseScale * fontScale),
                                ),
                          child: Directionality(
                            textDirection: PosLocalization.textDirection(
                              activeSettings?.activePrimaryLanguage,
                            ),
                            child: child ?? const SizedBox.shrink(),
                          ),
                        );
                      },
                      home: const _DatabaseInitializer(),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _DatabaseInitializer extends StatefulWidget {
  const _DatabaseInitializer();

  @override
  State<_DatabaseInitializer> createState() => _DatabaseInitializerState();
}

class _DatabaseInitializerState extends State<_DatabaseInitializer> {
  late Future<BusinessSettings> _initFuture;

  @override
  void initState() {
    super.initState();
    _initFuture = _bootstrap();
  }

  Future<BusinessSettings> _bootstrap() async {
    AppLogger.info('Bootstrap', 'Starting system bootstrap...');
    return BaseRepository.runWithSystemServiceAuth(() async {
      await PdfExportService.preloadBundledFonts();
      final dbService = await DatabaseService.initialize();
      AppLogger.info('Bootstrap', 'Local SQLite database initialized.');

      if (!_handledLaunchResetArg &&
          (_appLaunchArgs.contains('--setup') ||
              _appLaunchArgs.contains('--reset') ||
              _appLaunchArgs.contains('--fresh-install'))) {
        _handledLaunchResetArg = true;
        if (kDebugMode) {
          AppLogger.info(
              'Bootstrap', 'Forced setup requested via debug launch argument.');
          await dbService.factoryResetForNewBusiness();
          try {
            await EmbeddedDatabaseService.stopServer();
            final embeddedDir = EmbeddedDatabaseService.getEmbeddedDataDir();
            if (embeddedDir.existsSync()) {
              embeddedDir.deleteSync(recursive: true);
            }
          } catch (e, st) {
            AppLogger.warning(
              'Bootstrap',
              'Could not wipe embedded MySQL data directory during debug reset.',
              e,
              st,
            );
          }
        } else {
          AppLogger.warning(
            'Bootstrap',
            'Ignored destructive launch arguments (--setup/--reset/--fresh-install) in non-debug build.',
          );
        }
      }

      var settings = await dbService.getBusinessSettings();
      PosLocalization.setActiveSettings(settings);
      final users = await dbService.getUsers();

      // If database has 0 users, force isConfigured to false so Setup Wizard runs to create initial Super Admin
      if (users.isEmpty && settings.isConfigured) {
        AppLogger.info('Bootstrap',
            'No users detected in database. Routing to Setup Wizard.');
        settings = settings.copyWith(isConfigured: false);
        await dbService.updateBusinessSettings(settings);
        PosLocalization.setActiveSettings(settings);
      }

      ThemeService.setTouchFriendly(settings.touchFriendlyMode);
      AuthService.configureSessionTimeout(settings.sessionTimeoutMinutes);

      // Upgrade unconfigured installs from legacy external 3306 default to built-in 3307
      if (!settings.isConfigured &&
          settings.isMySql &&
          settings.dbPort == 3306 &&
          !settings.autoStartEmbeddedServer &&
          settings.dbPassword.isEmpty) {
        final defaultEmbeddedPort = settings.embeddedServerPort > 0
            ? settings.embeddedServerPort
            : 3307;
        settings = settings.copyWith(
          dbPort: defaultEmbeddedPort,
          embeddedServerPort: defaultEmbeddedPort,
          autoStartEmbeddedServer: true,
        );
        await dbService.updateBusinessSettings(settings);
        PosLocalization.setActiveSettings(settings);
      }

      // Auto-start built-in database engine (including during first-time Setup Wizard)
      if (settings.isMySql) {
        final port =
            settings.dbPort > 0 ? settings.dbPort : settings.embeddedServerPort;
        final isLocalhost =
            settings.dbHost == 'localhost' || settings.dbHost == '127.0.0.1';
        if (isLocalhost &&
            port != 3306 &&
            (settings.autoStartEmbeddedServer || !settings.isConfigured) &&
            !await EmbeddedDatabaseService.isPortOpen(port)) {
          final engine = EmbeddedDatabaseService.findEngineExecutable();
          if (engine != null) {
            AppLogger.info('Bootstrap',
                'Detected built-in database engine ($engine). Auto-starting on port $port...');
            await EmbeddedDatabaseService.startServer(
              port: port,
              allowLanAccess: settings.isConfigured && settings.isPrimaryServer,
            );
          }
        }
      }

      // Primary Database Sync:
      // Push pending local offline queue BEFORE pulling from MySQL so offline edits
      // and checkouts are never overwritten by stale server rows!
      if (settings.isConfigured && settings.isMySql) {
        try {
          final isConfiguredInMySql =
              await MySqlService.isMySqlDatabaseConfigured(settings);
          if (isConfiguredInMySql) {
            await MySqlService.connectAndSync(
              settings: settings,
              localDb: dbService,
            );
            await MySqlService.pullDataFromMySql(
              settings: settings,
              localDb: dbService,
            );
          } else if (MySqlService.isMySqlOnline.value) {
            AppLogger.info(
              'Bootstrap',
              'MySQL is online but uninitialized. Syncing local configuration to MySQL...',
            );
            try {
              await MySqlService.initializeDatabaseAndTables(
                host: settings.dbHost,
                port: settings.dbPort > 0 ? settings.dbPort : 3306,
                user: settings.dbUser.isNotEmpty ? settings.dbUser : 'root',
                password: settings.dbPassword,
                databaseName: settings.dbName,
                initialSettings: settings,
              );
              await MySqlService.syncAllLocalCatalogToMySql(
                settings: settings,
                localDb: dbService,
              );
              await MySqlService.connectAndSync(
                settings: settings,
                localDb: dbService,
              );
            } catch (e, st) {
              AppLogger.warning(
                'Bootstrap',
                'Failed to auto-provision MySQL; operating in resilient local SQLite mode.',
                e,
                st,
              );
            }
          } else {
            AppLogger.info(
              'Bootstrap',
              'MySQL database not yet configured or offline. Operating in resilient local SQLite mode.',
            );
          }
        } catch (e, st) {
          AppLogger.warning(
            'Bootstrap',
            'MySQL sync notice; operating in local SQLite mode.',
            e,
            st,
          );
        }
      }
      // Persist initial trial timestamp if missing so the 30-day countdown advances properly
      if (settings.trialStartDate.trim().isEmpty) {
        settings = settings.copyWith(
          trialStartDate: DateTime.now().toIso8601String(),
        );
        await dbService.updateBusinessSettings(settings);
      }

      await QulopService.checkCurrentQulop(settings);
      final activeLicense = QulopService.qulopNotifier.value;
      if (activeLicense != null && activeLicense.isValid) {
        if ((activeLicense.isSecondaryLicense ||
                settings.isLanSecondaryTerminal) &&
            settings.isConfigured &&
            settings.serverHost.trim().isNotEmpty &&
            !Platform.environment.containsKey('FLUTTER_TEST')) {
          await LanRealtimeService.instance
              .fetchPrimaryLicenseEntitlements(settings: settings);
        }
        settings = QulopService.applyLicenseToSettings(settings, activeLicense);
        PosLocalization.setActiveSettings(settings);
        if (!Platform.environment.containsKey('FLUTTER_TEST')) {
          unawaited(() async {
            try {
              final feedUrl =
                  await BackupUpdateService.instance.loadUpdateFeedUrl();
              if (feedUrl.isNotEmpty) {
                await BackupUpdateService.instance.checkOnlineUpdate(
                  settings: settings,
                  feedUrlOverride: feedUrl,
                );
              }
            } catch (_) {}
          }());
        }
      }
      await CloudSyncService.initialize(settings);
      try {
        if (settings.isPrimaryServer &&
            settings.isModuleEnabled(BusinessSettings.moduleLanMultiPc) &&
            !LocalApiService.instance.isRunning) {
          if (settings.syncApiKey.trim().isEmpty) {
            settings = settings.copyWith(
              syncApiKey: LocalApiService.generateSecureApiKey(),
            );
            await dbService.updateBusinessSettings(settings);
          }
          await LocalApiService.instance.startServer(port: settings.serverPort);
        }
        await LanRealtimeService.instance.configure(settings);
      } catch (e, st) {
        AppLogger.warning(
          'Bootstrap',
          'Local API server could not start on port ${settings.serverPort}.',
          e,
          st,
        );
      }
      BaseRepository.enforceStrictUnauthenticatedRbac = true;
      AppLogger.info(
        'Bootstrap',
        'Bootstrap complete (configured=${settings.isConfigured}, mode=${settings.deploymentMode}, db=${settings.primaryDbType}).',
      );
      return settings;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BusinessSettings>(
      future: _initFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: const Color(0xFF0F172A),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x660038B8),
                          blurRadius: 20,
                          offset: Offset(0, 8),
                        ),
                      ],
                      border: Border.all(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.3),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/images/smartpos_icon.png',
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const CircularProgressIndicator(
                    color: Color(0xFF0038B8),
                    strokeWidth: 3,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'SMART POS SYSTEM',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Connecting to Primary Database Engine & initializing terminal environment...',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          AppLogger.critical(
            'Bootstrap',
            'Database initialization failed',
            snapshot.error,
            snapshot.stackTrace,
          );
          return Scaffold(
            body: Center(
              child: Container(
                padding: const EdgeInsets.all(24),
                constraints:
                    const BoxConstraints(maxWidth: 520, maxHeight: 560),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(color: Colors.black12, blurRadius: 10),
                  ],
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline,
                          color: Colors.red, size: 48),
                      const SizedBox(height: 16),
                      const Text(
                        'Failed to Initialize Database',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      SelectableText(
                        '${snapshot.error}\n\nLogs folder: ${AppLogger.getLogsDirectory().path}',
                        textAlign: TextAlign.center,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0038B8),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () {
                              setState(() {
                                _initFuture = _bootstrap();
                              });
                            },
                            child: const Text('Retry Connection'),
                          ),
                          OutlinedButton.icon(
                            icon:
                                const Icon(Icons.folder_open_rounded, size: 16),
                            label: const Text('Open Logs Folder'),
                            onPressed: () {
                              if (Platform.isWindows) {
                                Process.start(
                                  'explorer.exe',
                                  [AppLogger.getLogsDirectory().path],
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final settings = snapshot.data ?? BusinessSettings();

        // First-Time Setup Wizard Check
        if (!settings.isConfigured) {
          return SetupWizardScreen(
            settings: settings,
            onSetupComplete: (configuredSettings) {
              setState(() {
                _initFuture = _bootstrap();
              });
            },
          );
        }

        // Qulop SaaS Engine Gate (Enforces 30-day Trial, Paid Subscription, & Primary-to-Secondary Lock)
        return ValueListenableBuilder<QulopStatus?>(
          valueListenable: QulopService.qulopNotifier,
          builder: (context, qulopStatus, _) {
            if (qulopStatus != null && !qulopStatus.isValid) {
              return QulopLockoutScreen(
                settings: settings,
                onLicenseActivated: (updatedSettings) {
                  setState(() {
                    _initFuture = _bootstrap();
                  });
                },
              );
            }

            if (qulopStatus != null &&
                qulopStatus.isValid &&
                qulopStatus.isSecondaryLicense) {
              return ValueListenableBuilder<PrimaryServerLicenseState?>(
                valueListenable: QulopService.primaryAuthorityNotifier,
                builder: (context, primaryState, _) {
                  if (primaryState == null || !primaryState.isOperational) {
                    return _PrimaryServerRequiredScreen(
                      settings: settings,
                      primaryState: primaryState,
                      onRetry: () {
                        setState(() {
                          _initFuture = _bootstrap();
                        });
                      },
                      onLicenseSwitched: () {
                        setState(() {
                          _initFuture = _bootstrap();
                        });
                      },
                    );
                  }
                  return _buildSessionGate(settings);
                },
              );
            }

            return _buildSessionGate(settings);
          },
        );
      },
    );
  }

  Widget _buildSessionGate(BusinessSettings settings) {
    return ValueListenableBuilder<User?>(
      valueListenable: AuthService.currentUserNotifier,
      builder: (context, currentUser, _) {
        if (currentUser == null) {
          return LoginScreen(
            settings: settings,
            onLoginSuccess: () {
              // AuthService updates currentUserNotifier automatically
            },
          );
        }
        if (currentUser.mustChangePassword) {
          return ForcePasswordChangeScreen(
            user: currentUser,
            settings: settings,
          );
        }
        return MainShell(initialSettings: settings);
      },
    );
  }
}

class _PrimaryServerRequiredScreen extends StatelessWidget {
  final BusinessSettings settings;
  final PrimaryServerLicenseState? primaryState;
  final VoidCallback onRetry;
  final VoidCallback onLicenseSwitched;

  const _PrimaryServerRequiredScreen({
    required this.settings,
    required this.primaryState,
    required this.onRetry,
    required this.onLicenseSwitched,
  });

  @override
  Widget build(BuildContext context) {
    final reason = primaryState?.errorMessage ??
        (primaryState == null
            ? 'Connecting to Primary POS Server (${settings.serverHost}:${settings.serverPort})...'
            : (!primaryState!.isReachable
                ? 'Primary POS Server (${settings.serverHost}:${settings.serverPort}) is offline or unreachable.'
                : (primaryState!.primaryRevoked || !primaryState!.primaryValid
                    ? 'Primary Server license is expired or revoked.'
                    : 'Primary Server license does not allow Secondary LAN terminals.')));

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lan_outlined,
                  color: Color(0xFFF59E0B), size: 54),
              const SizedBox(height: 16),
              const Text(
                'Primary POS Server Required',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                'Secondary terminals cannot operate standalone without an active, licensed Primary POS Server.\n\n$reason',
                style: const TextStyle(
                    color: Color(0xFFCBD5E1), fontSize: 13, height: 1.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                    ),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retry Primary Server'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF94A3B8),
                      side: const BorderSide(color: Color(0xFF475569)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => QulopLockoutScreen(
                            settings: settings,
                            onLicenseActivated: (_) {
                              Navigator.of(context).pop();
                              onLicenseSwitched();
                            },
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.vpn_key_rounded, size: 16),
                    label: const Text('Change License Key'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
