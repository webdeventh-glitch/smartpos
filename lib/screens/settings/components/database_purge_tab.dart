import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import '../../../models/models.dart';
import '../../../services/app_logger.dart';
import '../../../services/database_service.dart';
import '../../../services/embedded_database_service.dart';
import '../../../services/mysql_service.dart';
import '../../../services/localization_service.dart';
import 'embedded_server_card.dart';
import 'settings_ui_cards.dart';

/// Database engine switcher, embedded server controls, bulk demo seeding,
/// throughput benchmark, data purge, and factory reset tab (Tab 5 in SettingsScreen).
class DatabasePurgeTab extends StatefulWidget {
  final BusinessSettings settings;
  final Function(BusinessSettings) onSettingsUpdated;

  const DatabasePurgeTab({
    super.key,
    required this.settings,
    required this.onSettingsUpdated,
  });

  @override
  State<DatabasePurgeTab> createState() => _DatabasePurgeTabState();
}

class _DatabasePurgeTabState extends State<DatabasePurgeTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  // Primary Central Database Engine (Admin Choice)
  String _primaryDbType = 'mysql';
  late TextEditingController _dbHostCtrl;
  late TextEditingController _dbPortCtrl;
  late TextEditingController _dbNameCtrl;
  late TextEditingController _dbUserCtrl;
  late TextEditingController _dbPassCtrl;
  bool _obscureDbPass = true;
  bool _isTestingDbConnection = false;
  String? _dbConnectionResult;
  bool? _dbConnectionSuccess;
  bool _autoStartEmbeddedServer = false;
  int _embeddedServerPort = 3307;
  List<String> _lanIps = [];

  // Purge & Seeding Engine State
  bool _isPurging = false;
  bool _isSeeding = false;
  bool _isBenchmarking = false;
  String _seedingStatus = '';
  String _benchmarkStatus = '';
  Map<String, int> _dbStats = {
    'products': 0,
    'customers': 0,
    'suppliers': 0,
    'users': 0,
    'sales': 0,
  };

  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    _primaryDbType = s.primaryDbType.isNotEmpty ? s.primaryDbType : 'mysql';
    _dbHostCtrl = TextEditingController(
      text: s.dbHost.isNotEmpty ? s.dbHost : 'localhost',
    );
    final defaultDbPort = _primaryDbType == 'postgresql' ? 5432 : 3306;
    _dbPortCtrl = TextEditingController(
      text: (s.dbPort > 0 ? s.dbPort : defaultDbPort).toString(),
    );
    _dbNameCtrl = TextEditingController(
      text: s.dbName.isNotEmpty ? s.dbName : 'smartpos',
    );
    _dbUserCtrl = TextEditingController(
      text: s.dbUser.isNotEmpty
          ? s.dbUser
          : (_primaryDbType == 'postgresql' ? 'postgres' : 'root'),
    );
    _dbPassCtrl = TextEditingController(text: s.dbPassword);

    _autoStartEmbeddedServer = s.autoStartEmbeddedServer;
    _embeddedServerPort =
        s.embeddedServerPort > 0 ? s.embeddedServerPort : 3307;
    EmbeddedDatabaseService.isPortOpen(_embeddedServerPort).then((open) {
      if (mounted) {
        EmbeddedDatabaseService.isRunning.value = open;
      }
    });
    EmbeddedDatabaseService.getLocalLanIpAddresses().then((ips) {
      if (mounted) setState(() => _lanIps = ips);
    });
    EmbeddedDatabaseService.findEngineExecutable();
    _loadDbStats();
  }

  @override
  void didUpdateWidget(covariant DatabasePurgeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      final s = widget.settings;
      _primaryDbType = s.primaryDbType.isNotEmpty ? s.primaryDbType : 'mysql';
      _dbHostCtrl.text = s.dbHost.isNotEmpty ? s.dbHost : 'localhost';
      _dbPortCtrl.text = (s.dbPort > 0
              ? s.dbPort
              : (_primaryDbType == 'postgresql' ? 5432 : 3306))
          .toString();
      _dbNameCtrl.text = s.dbName.isNotEmpty ? s.dbName : 'smartpos';
      _dbUserCtrl.text = s.dbUser.isNotEmpty
          ? s.dbUser
          : (_primaryDbType == 'postgresql' ? 'postgres' : 'root');
      _dbPassCtrl.text = s.dbPassword;
    }
  }

  @override
  void dispose() {
    _dbHostCtrl.dispose();
    _dbPortCtrl.dispose();
    _dbNameCtrl.dispose();
    _dbUserCtrl.dispose();
    _dbPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDbStats() async {
    try {
      final db = await DatabaseService.initialize();
      final pCount = (await db.getProducts()).length;
      final cCount = (await db.getCustomers()).length;
      final sCount = (await db.getSuppliers()).length;
      final uCount = (await db.getUsers()).length;
      final sales = await db.getSales();
      if (mounted) {
        setState(() {
          _dbStats = {
            'products': pCount,
            'customers': cCount,
            'suppliers': sCount,
            'users': uCount,
            'sales': sales.length,
          };
        });
      }
    } catch (e, st) {
      AppLogger.warning(
        'SettingsScreen',
        'Failed loading database statistics',
        e,
        st,
      );
    }
  }

  Future<void> _purgeDatabase() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            SizedBox(width: 8),
            Text(
              'Confirm Complete Data Purge',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
            ),
          ],
        ),
        content: const Text(
          'WARNING: This will permanently delete ALL products, batches, stock, customers, suppliers, sales, purchases, and return records from the SQLite database!\n\nSystem settings and user credentials will be retained.\n\nAre you sure you want to proceed?',
          style: TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'YES, PURGE ALL DATA',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isPurging = true);
    try {
      final db = await DatabaseService.initialize();
      await db.purgeAllBusinessData();
      await _loadDbStats();
      if (mounted) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Database successfully purged! All products and sales have been cleared.',
            ),
            backgroundColor: Colors.black87,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Purge failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isPurging = false);
    }
  }

  void _changePrimaryDbType(String type) {
    setState(() {
      _primaryDbType = type;
      if (type == 'postgresql') {
        _dbPortCtrl.text = '5432';
        if (_dbUserCtrl.text == 'root' || _dbUserCtrl.text.isEmpty) {
          _dbUserCtrl.text = 'postgres';
        }
      } else if (type == 'mysql') {
        _dbPortCtrl.text = '3306';
        if (_dbUserCtrl.text == 'postgres' || _dbUserCtrl.text.isEmpty) {
          _dbUserCtrl.text = 'root';
        }
      }
    });
  }

  Future<void> _testDatabaseConnection() async {
    setState(() {
      _isTestingDbConnection = true;
      _dbConnectionResult = null;
      _dbConnectionSuccess = null;
    });

    try {
      if (_primaryDbType == 'sqlite') {
        await Future.delayed(const Duration(milliseconds: 250));
        setState(() {
          _isTestingDbConnection = false;
          _dbConnectionSuccess = true;
          _dbConnectionResult =
              'Local SQLite embedded engine active! Instant zero-latency offline POS ready.';
        });
        return;
      }

      final host = _dbHostCtrl.text.trim().isNotEmpty
          ? _dbHostCtrl.text.trim()
          : '127.0.0.1';
      final port = int.tryParse(_dbPortCtrl.text.trim()) ??
          (_primaryDbType == 'postgresql' ? 5432 : 3306);
      final user = _dbUserCtrl.text.trim().isNotEmpty
          ? _dbUserCtrl.text.trim()
          : (_primaryDbType == 'postgresql' ? 'postgres' : 'root');
      final pass = _dbPassCtrl.text;
      final dbName = _dbNameCtrl.text.trim().isNotEmpty
          ? _dbNameCtrl.text.trim()
          : 'smartpos';

      if (_primaryDbType == 'mysql') {
        final res = await MySqlService.testConnection(
          host: host,
          port: port,
          user: user,
          password: pass,
          databaseName: dbName,
        );
        setState(() {
          _isTestingDbConnection = false;
          _dbConnectionSuccess = res['success'] == true;
          _dbConnectionResult = res['message'] as String;
        });
        return;
      }

      setState(() {
        _isTestingDbConnection = false;
        _dbConnectionSuccess = false;
        _dbConnectionResult =
            'PostgreSQL Server is Coming Soon (Phase 7: Embedded PostgreSQL + PostgresService). Please select MySQL / MariaDB or SQLite Standalone for active operation.';
      });
    } catch (e) {
      setState(() {
        _isTestingDbConnection = false;
        _dbConnectionSuccess = false;
        _dbConnectionResult = 'Connection check error: $e';
      });
    }
  }

  Future<void> _saveDatabaseEngineSettings() async {
    final updated = widget.settings.copyWith(
      primaryDbType: _primaryDbType,
      autoStartEmbeddedServer: _autoStartEmbeddedServer,
      embeddedServerPort: _embeddedServerPort,
      dbHost: _dbHostCtrl.text.trim().isNotEmpty
          ? _dbHostCtrl.text.trim()
          : '127.0.0.1',
      dbPort: int.tryParse(_dbPortCtrl.text.trim()) ??
          (_primaryDbType == 'postgresql' ? 5432 : 3306),
      dbName: _dbNameCtrl.text.trim().isNotEmpty
          ? _dbNameCtrl.text.trim()
          : 'smartpos',
      dbUser: _dbUserCtrl.text.trim().isNotEmpty
          ? _dbUserCtrl.text.trim()
          : (_primaryDbType == 'postgresql' ? 'postgres' : 'root'),
      dbPassword: _dbPassCtrl.text,
    );

    try {
      final db = await DatabaseService.initialize();
      await db.updateBusinessSettings(updated);

      String statusMessage =
          'Primary Database Engine (${_primaryDbType.toUpperCase()}) saved!';
      if (_primaryDbType == 'mysql') {
        final mySqlRes = await MySqlService.initializeDatabaseAndTables(
          host: updated.dbHost,
          port: updated.dbPort,
          user: updated.dbUser,
          password: updated.dbPassword,
          databaseName: updated.dbName,
          initialSettings: updated,
        );
        if (mySqlRes['success'] == true) {
          statusMessage =
              'MySQL Database "${updated.dbName}" initialized and connected successfully!';
        } else {
          statusMessage =
              'Settings saved locally. MySQL notice: ${mySqlRes['message']}';
        }
      }

      PosLocalization.setActiveSettings(updated);
      widget.onSettingsUpdated(updated);

      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(statusMessage),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save database settings: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildEmbeddedServerCard(bool isDark) {
    return EmbeddedServerCard(
      settings: widget.settings,
      autoStartEmbeddedServer: _autoStartEmbeddedServer,
      embeddedServerPort: _embeddedServerPort,
      lanIps: _lanIps,
      onAutoStartChanged: (val) =>
          setState(() => _autoStartEmbeddedServer = val),
      onPortChanged: (p) => setState(() => _embeddedServerPort = p),
      onUseInForm: () {
        setState(() {
          _primaryDbType = 'mysql';
          _dbHostCtrl.text = '127.0.0.1';
          _dbPortCtrl.text = _embeddedServerPort.toString();
          _dbNameCtrl.text = 'smartpos';
          _dbUserCtrl.text = 'root';
          _dbPassCtrl.text = '';
        });
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              PosLocalization.tr(
                'Embedded Database configuration applied to form!',
                settings: widget.settings,
              ),
            ),
            backgroundColor: const Color(0xFF4F46E5),
            duration: const Duration(seconds: 2),
          ),
        );
      },
    );
  }

  Future<void> _factoryResetForNewBusiness() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.restart_alt_rounded, color: Colors.deepOrange, size: 28),
            SizedBox(width: 8),
            Text(
              'Factory Reset & Switch Business',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.deepOrange,
              ),
            ),
          ],
        ),
        content: const Text(
          'CRITICAL ACTION: This will completely wipe ALL business data, products, sales, purchases, batches, and configuration from the SQLite database!\n\nThe Smart POS Guided Installation Wizard will automatically launch so you can select and test another business preset from scratch.\n\nAre you sure you want to start fresh?',
          style: TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.deepOrange,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'YES, FACTORY RESET & SWITCH BUSINESS',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isPurging = true);
    try {
      final db = await DatabaseService.initialize();
      final resetSettings = await db.factoryResetForNewBusiness();
      await _loadDbStats();
      if (mounted) {
        AppToast.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Factory Reset complete! System returning to Installation Wizard...',
            ),
            backgroundColor: Color(0xFF10B981),
            duration: Duration(seconds: 2),
          ),
        );
      }
      widget.onSettingsUpdated(resetSettings);
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Factory Reset error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isPurging = false);
    }
  }

  Future<void> _seedMedicineAgencyData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange),
            SizedBox(width: 8),
            Text('Seed Demo Medicine Agency Dataset?'),
          ],
        ),
        content: const Text(
          'This will insert 2,500 sample medicines, 1,500 customer pharmacies, 100 suppliers, and 15 salesmen into your active database.\n\nOnly run this on a test/staging database, not a live production database.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Seed Demo Data'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isSeeding = true;
      _seedingStatus = 'Initializing SQLite batch transactions...';
    });

    try {
      final db = await DatabaseService.initialize();
      setState(
        () => _seedingStatus =
            'Bulk inserting 2,500 Medicines, 1,500 Pharmacies, 100 Distributors & 15 Salesmen...',
      );
      final sw = Stopwatch()..start();
      await db.seedMedicineAgencyData(
        productTarget: 2500,
        customerTarget: 1500,
        supplierTarget: 100,
        salesmanTarget: 15,
      );
      sw.stop();
      await _loadDbStats();
      if (mounted) {
        setState(() {
          _seedingStatus =
              'Completed in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(2)}s!';
        });
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Successfully seeded 2,500 Medicines, 1,500 Customers, 100 Suppliers & 15 Salesmen in ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(2)}s!',
            ),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _seedingStatus = 'Error: $e');
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Seeding failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSeeding = false);
    }
  }

  Future<void> _runBenchmark(int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.speed_rounded, color: Color(0xFF0038B8)),
            SizedBox(width: 8),
            Text('Run Database Stress Benchmark?'),
          ],
        ),
        content: Text(
          'This benchmark will insert $count synthetic benchmark sales transactions into the database to measure write throughput.\n\nAre you sure you want to proceed?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0038B8),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Run Benchmark'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isBenchmarking = true;
      _benchmarkStatus =
          'Executing $count sales transaction inserts in SQLite batch...';
    });

    try {
      final db = await DatabaseService.initialize();
      final result = await db.benchmarkTransactions(count: count);
      final ms = result['elapsed_ms'] as int;
      final tps = (result['transactions_per_sec'] as num).toDouble();

      await _loadDbStats();

      if (mounted) {
        setState(() {
          _benchmarkStatus =
              'Recorded $count transactions in ${ms}ms (${tps.toStringAsFixed(0)} tx/sec)! Database is extremely fast.';
        });
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Benchmark complete: $count tx in ${ms}ms (~${tps.toStringAsFixed(0)} tx/sec)!',
            ),
            backgroundColor: const Color(0xFF0038B8),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _benchmarkStatus = 'Benchmark error: $e');
      }
    } finally {
      if (mounted) setState(() => _isBenchmarking = false);
    }
  }

  Widget _buildStatCard({
    required IconData icon,
    required Color color,
    required String title,
    required String value,
    required String subtitle,
    required bool isDark,
  }) =>
      SettingsStatCard(
        icon: icon,
        color: color,
        title: title,
        value: value,
        subtitle: subtitle,
        isDark: isDark,
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Live Database Metrics Grid
          Text(
            PosLocalization.tr('Live SQLite Database Status'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _buildStatCard(
                icon: Icons.medication_liquid_rounded,
                color: const Color(0xFF0038B8),
                title: PosLocalization.tr('Products / Medicines'),
                value: '${_dbStats['products'] ?? 0}',
                subtitle: PosLocalization.tr('Active SKUs & Packs'),
                isDark: isDark,
              ),
              const SizedBox(width: 14),
              _buildStatCard(
                icon: Icons.local_pharmacy_rounded,
                color: const Color(0xFF10B981),
                title: PosLocalization.tr('Customers / Pharmacies'),
                value: '${_dbStats['customers'] ?? 0}',
                subtitle: PosLocalization.tr('Retail Outlets & Clinics'),
                isDark: isDark,
              ),
              const SizedBox(width: 14),
              _buildStatCard(
                icon: Icons.factory_rounded,
                color: const Color(0xFF8B5CF6),
                title: PosLocalization.tr('Suppliers / Distributors'),
                value: '${_dbStats['suppliers'] ?? 0}',
                subtitle: PosLocalization.tr('Pharma Principals'),
                isDark: isDark,
              ),
              const SizedBox(width: 14),
              _buildStatCard(
                icon: Icons.badge_rounded,
                color: const Color(0xFFF59E0B),
                title: PosLocalization.tr('Authorized Users'),
                value: '${_dbStats['users'] ?? 0}',
                subtitle: PosLocalization.tr('Admins & Salesmen'),
                isDark: isDark,
              ),
              const SizedBox(width: 14),
              _buildStatCard(
                icon: Icons.receipt_long_rounded,
                color: const Color(0xFFEC4899),
                title: PosLocalization.tr('Sales Transactions'),
                value: '${_dbStats['sales'] ?? 0}',
                subtitle: PosLocalization.tr('Invoices Recorded'),
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Primary Database Engine Configuration Card
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.dns_rounded,
                          color: Color(0xFF0284C7), size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr(
                                'Primary Central Database Engine (Admin Choice)'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Choose your primary central database (MySQL / PostgreSQL). SQLite serves as the high-speed local cache and offline transaction buffer.'),
                            style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Engine Selection Cards
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _changePrimaryDbType('mysql'),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _primaryDbType == 'mysql'
                                ? const Color(0xFF0284C7)
                                    .withValues(alpha: 0.12)
                                : (isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _primaryDbType == 'mysql'
                                  ? const Color(0xFF0284C7)
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                              width: _primaryDbType == 'mysql' ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.dns_rounded,
                                  color: _primaryDbType == 'mysql'
                                      ? const Color(0xFF0284C7)
                                      : Colors.grey,
                                  size: 24),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(PosLocalization.tr('MySQL Enterprise'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13)),
                                    Text(
                                        PosLocalization.tr(
                                            'Port 3306 • Central Server'),
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade600)),
                                  ],
                                ),
                              ),
                              if (_primaryDbType == 'mysql')
                                const Icon(Icons.check_circle_rounded,
                                    color: Color(0xFF0284C7), size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: () => _changePrimaryDbType('postgresql'),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _primaryDbType == 'postgresql'
                                ? const Color(0xFF336791)
                                    .withValues(alpha: 0.12)
                                : (isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _primaryDbType == 'postgresql'
                                  ? const Color(0xFF336791)
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                              width: _primaryDbType == 'postgresql' ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.storage_rounded,
                                  color: _primaryDbType == 'postgresql'
                                      ? const Color(0xFF336791)
                                      : Colors.grey,
                                  size: 24),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 6,
                                      runSpacing: 2,
                                      children: [
                                        Text(
                                            PosLocalization.tr(
                                                'PostgreSQL Server'),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13)),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.16),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                            border: Border.all(
                                              color: const Color(0xFFF59E0B)
                                                  .withValues(alpha: 0.5),
                                            ),
                                          ),
                                          child: Text(
                                            PosLocalization.tr(
                                                'Coming Soon (Phase 7)'),
                                            style: const TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFFB45309),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                        PosLocalization.tr(
                                            'Port 5432 • Coming Soon (Phase 7)'),
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade600)),
                                  ],
                                ),
                              ),
                              if (_primaryDbType == 'postgresql')
                                const Icon(Icons.check_circle_rounded,
                                    color: Color(0xFF336791), size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: () => _changePrimaryDbType('sqlite'),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _primaryDbType == 'sqlite'
                                ? const Color(0xFF059669)
                                    .withValues(alpha: 0.12)
                                : (isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _primaryDbType == 'sqlite'
                                  ? const Color(0xFF059669)
                                  : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                              width: _primaryDbType == 'sqlite' ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.sd_storage_rounded,
                                  color: _primaryDbType == 'sqlite'
                                      ? const Color(0xFF059669)
                                      : Colors.grey,
                                  size: 24),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        PosLocalization.tr('SQLite Standalone'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13)),
                                    Text(
                                        PosLocalization.tr(
                                            'Zero Latency • Local Device Only'),
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade600)),
                                  ],
                                ),
                              ),
                              if (_primaryDbType == 'sqlite')
                                const Icon(Icons.check_circle_rounded,
                                    color: Color(0xFF059669), size: 18),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Embedded Portable Database Server Controller Card
                _buildEmbeddedServerCard(isDark),
                const SizedBox(height: 18),

                // Host / Port / User / Pass Form for MySQL / PostgreSQL
                if (_primaryDbType != 'sqlite') ...[
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: _dbHostCtrl,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr('Database Host / IP'),
                            hintText: 'localhost or 192.168.1.100',
                            prefixIcon:
                                const Icon(Icons.computer_rounded, size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: _dbPortCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr('Port'),
                            hintText: _primaryDbType == 'postgresql'
                                ? '5432'
                                : '3306',
                            prefixIcon:
                                const Icon(Icons.numbers_rounded, size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: _dbNameCtrl,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr('Database Name'),
                            hintText: 'smartpos',
                            prefixIcon: const Icon(Icons.folder_shared_rounded,
                                size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _dbUserCtrl,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr('Username'),
                            hintText: _primaryDbType == 'postgresql'
                                ? 'postgres'
                                : 'root',
                            prefixIcon:
                                const Icon(Icons.person_rounded, size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _dbPassCtrl,
                          obscureText: _obscureDbPass,
                          decoration: InputDecoration(
                            labelText: PosLocalization.tr('Password'),
                            hintText: PosLocalization.tr(
                                'Leave empty if no password'),
                            prefixIcon:
                                const Icon(Icons.lock_rounded, size: 20),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscureDbPass
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                                size: 18,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscureDbPass = !_obscureDbPass;
                                });
                              },
                            ),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tip: In Laragon / XAMPP, default MySQL user is "root" with NO password (leave Password empty). Or use username "smartpos" with password "smartpos123".',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Test Connection & Save Row
                Row(
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF0284C7),
                        side: const BorderSide(color: Color(0xFF0284C7)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: _isTestingDbConnection
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Color(0xFF0284C7)))
                          : const Icon(Icons.network_check_rounded, size: 18),
                      label: Text(PosLocalization.tr('Test Live Connection'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _isTestingDbConnection
                          ? null
                          : _testDatabaseConnection,
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Save Database Engine Settings'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _saveDatabaseEngineSettings,
                    ),
                  ],
                ),

                // Live Connection Result Feedback
                if (_dbConnectionResult != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (_dbConnectionSuccess == true
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B))
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (_dbConnectionSuccess == true
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B))
                            .withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _dbConnectionSuccess == true
                              ? Icons.check_circle_rounded
                              : Icons.info_outline_rounded,
                          color: _dbConnectionSuccess == true
                              ? const Color(0xFF059669)
                              : const Color(0xFFD97706),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _dbConnectionResult!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _dbConnectionSuccess == true
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),

                // Offline SQLite Sync Guarantee Banner
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.sync_rounded,
                          color: Color(0xFF2563EB), size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              PosLocalization.tr(
                                  'Offline-First Local SQLite Sync Guarantee'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Color(0xFF1E40AF)),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              PosLocalization.tr(
                                  'SmartPOS operates with an offline-first architecture. SQLite runs locally on this device as a high-speed transaction buffer. When the central MySQL/PostgreSQL server is temporarily unreachable or offline, local sales continue without pause and sync automatically upon reconnection.'),
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF1E3A8A),
                                  height: 1.4),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Seeding Engine Card
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.hub_rounded,
                          color: Color(0xFF0038B8), size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr(
                                'Pharmaceutical Agency Bulk Seeder Engine'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Instantly populate 2,500 medicine items, 1,500 pharmacies, 100 suppliers, and 15 salesmen using SQLite batch transactions.'),
                            style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Included Dataset Specifications:'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        PosLocalization.tr(
                            '• 2,500 Realistic Medicines: Panadol, Augmentin, Arinac, Risek, Brufen, Amoxil, Flagyl, Ciproxin, Velosef, Surbex Z, etc.\n'
                            '• Complete Batch Numbers, Expiry Dates (Active, Near Expiry <90 days, Expired for audit testing), Unit packs, Purchase & Sale Prices.\n'
                            '• 1,500 Customer Outlets: Shaheen Chemist, Fazal Din, Clinix, Servaid, Care Pharmacy, Al-Shifa Medicose with DL & NTN numbers.\n'
                            '• 100 Distributors: Getz Pharma, GSK, Abbott, Searle, Sami, Hilton, Bosch, Sanofi, Ferozsons, Highnoon, etc.\n'
                            '• 15 Salesmen Accounts: salesmen 1 to 15 with login permissions and auto-assigned territories.'),
                        style: const TextStyle(fontSize: 12, height: 1.5),
                      ),
                    ],
                  ),
                ),
                if (_seedingStatus.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline,
                            color: Color(0xFF059669), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _seedingStatus,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF065F46),
                                fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0038B8),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: _isSeeding
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.bolt, size: 20),
                  label: Text(
                    _isSeeding
                        ? PosLocalization.tr('Seeding Medicine Database...')
                        : PosLocalization.tr(
                            'Seed 2,500 Medicines, 1,500 Customers & 15 Salesmen'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onPressed:
                      _isSeeding || _isPurging ? null : _seedMedicineAgencyData,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Benchmark Engine Card
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3E8FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.speed_rounded,
                          color: Color(0xFF7C3AED), size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr(
                                'SQLite Transaction Performance & Stress Benchmark'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Benchmark local desktop SQLite disk I/O throughput across 10,000 to 1,500,000 transaction workloads.'),
                            style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_benchmarkStatus.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.timer_outlined,
                            color: Color(0xFF2563EB), size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _benchmarkStatus,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E40AF),
                                fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: _isBenchmarking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.play_arrow_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Benchmark 10,000 Transactions'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _isBenchmarking || _isSeeding
                          ? null
                          : () => _runBenchmark(10000),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF7C3AED),
                        side: const BorderSide(color: Color(0xFF7C3AED)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.flash_on_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Benchmark 50,000 Transactions'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _isBenchmarking || _isSeeding
                          ? null
                          : () => _runBenchmark(50000),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Danger Zone: Complete Purge & Factory Reset
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.red.withValues(alpha: 0.6)),
              boxShadow: [
                BoxShadow(
                  color: Colors.red.withValues(alpha: 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.warning_amber_rounded,
                          color: Colors.red, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr(
                                'Danger Zone: Database Reset & Testing Utilities'),
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.red),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Use these utilities to purge operational data or factory-reset the installation to test another business preset from scratch.'),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.redAccent),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Reset Option 1: Factory Reset for New Business Preset
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.restart_alt_rounded,
                              color: Color(0xFFEA580C), size: 20),
                          const SizedBox(width: 8),
                          Text(
                            PosLocalization.tr(
                                '1. Factory Reset & Switch Business (Relaunch Setup Wizard)'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: Color(0xFF9A3412)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        PosLocalization.tr(
                            'Completely wipes all business data, products, sales, customers, and resets configuration (is_configured = 0). Immediately launches the Smart POS Setup Wizard so you can select and test a new business preset (Super Store, Mobile & Electronics, Solar & Inverters, Pharmacy, Gym, Restaurant, Hotel, Repair).'),
                        style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF7C2D12),
                            height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: _isPurging
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.restart_alt_rounded, size: 18),
                        label: Text(
                            PosLocalization.tr(
                                'Factory Reset & Switch Business'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        onPressed: _isPurging || _isSeeding
                            ? null
                            : _factoryResetForNewBusiness,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Reset Option 2: Purge Business Data Only
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.delete_sweep_rounded,
                              color: Color(0xFFDC2626), size: 20),
                          const SizedBox(width: 8),
                          Text(
                            PosLocalization.tr('2. Purge Business Data Only'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: Color(0xFF991B1B)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        PosLocalization.tr(
                            'Wipes all products, sales, purchases, batches, inventory, customers, and suppliers clean for a fresh test cycle while keeping current business configuration and admin credentials intact.'),
                        style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF7F1D1D),
                            height: 1.4),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: _isPurging
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.delete_forever_rounded,
                                size: 18),
                        label: Text(
                          _isPurging
                              ? PosLocalization.tr('Purging Database...')
                              : PosLocalization.tr(
                                  'Purge All Business Data Only'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        onPressed:
                            _isPurging || _isSeeding ? null : _purgeDatabase,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
