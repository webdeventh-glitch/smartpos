import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Immutable ledger row representing an initial issue or renewal of a client license.
class VendorLicenseRenewalEntry {
  final int? id;
  final String accountId;
  final int renewalSeq; // 0 = initial license, 1+ = renewals
  final String licenseNumber;
  final String tierCode;
  final String tierLabel;
  final String packageTier;
  final String accessMode;
  final String systemRole; // 'primary' | 'secondary'
  final String parentLicenseNumber;
  final List<String> enabledFeatures;
  final String primaryLanguage;
  final String clientName;
  final String contactInfo;
  final String companyEmail;
  final String companyAddress;
  final String businessType;
  final String machineId;
  final String issuedAt;
  final String expiryDate;
  final bool allowUpdates;
  final bool isRevoked;
  final String revokedAt;
  final String revokeReason;
  final String licenseKey;

  const VendorLicenseRenewalEntry({
    this.id,
    required this.accountId,
    required this.renewalSeq,
    required this.licenseNumber,
    required this.tierCode,
    required this.tierLabel,
    this.packageTier = 'enterprise',
    this.accessMode = 'offline',
    this.systemRole = 'primary',
    this.parentLicenseNumber = '',
    this.enabledFeatures = const ['*'],
    this.primaryLanguage = '',
    required this.clientName,
    this.contactInfo = '',
    this.companyEmail = '',
    this.companyAddress = '',
    this.businessType = 'universal',
    required this.machineId,
    required this.issuedAt,
    required this.expiryDate,
    this.allowUpdates = true,
    this.isRevoked = false,
    this.revokedAt = '',
    this.revokeReason = '',
    required this.licenseKey,
  });

  VendorLicenseRenewalEntry copyWith({
    int? id,
    bool? isRevoked,
    String? revokedAt,
    String? revokeReason,
  }) {
    return VendorLicenseRenewalEntry(
      id: id ?? this.id,
      accountId: accountId,
      renewalSeq: renewalSeq,
      licenseNumber: licenseNumber,
      tierCode: tierCode,
      tierLabel: tierLabel,
      packageTier: packageTier,
      accessMode: accessMode,
      systemRole: systemRole,
      parentLicenseNumber: parentLicenseNumber,
      enabledFeatures: enabledFeatures,
      primaryLanguage: primaryLanguage,
      clientName: clientName,
      contactInfo: contactInfo,
      companyEmail: companyEmail,
      companyAddress: companyAddress,
      businessType: businessType,
      machineId: machineId,
      issuedAt: issuedAt,
      expiryDate: expiryDate,
      allowUpdates: allowUpdates,
      isRevoked: isRevoked ?? this.isRevoked,
      revokedAt: revokedAt ?? this.revokedAt,
      revokeReason: revokeReason ?? this.revokeReason,
      licenseKey: licenseKey,
    );
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'account_id': accountId,
        'renewal_seq': renewalSeq,
        'license_number': licenseNumber,
        'tier_code': tierCode,
        'tier_label': tierLabel,
        'package_tier': packageTier,
        'access_mode': accessMode,
        'system_role': systemRole,
        'parent_license_number': parentLicenseNumber,
        'enabled_features': enabledFeatures,
        'primary_language': primaryLanguage,
        'client_name': clientName,
        'contact_info': contactInfo,
        'company_email': companyEmail,
        'company_address': companyAddress,
        'business_type': businessType,
        'machine_id': machineId,
        'issued_at': issuedAt,
        'expiry_date': expiryDate,
        'allow_updates': allowUpdates,
        'is_revoked': isRevoked,
        'revoked_at': revokedAt,
        'revoke_reason': revokeReason,
        'license_key': licenseKey,
      };

  factory VendorLicenseRenewalEntry.fromJson(Map<String, dynamic> map) {
    final rawFeatures = map['enabled_features'] ?? map['enabled_features_json'];
    List<String> features = const ['*'];
    if (rawFeatures is List) {
      features = rawFeatures.map((e) => e.toString()).toList();
    } else if (rawFeatures is String && rawFeatures.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFeatures);
        if (decoded is List) {
          features = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }

    return VendorLicenseRenewalEntry(
      id: (map['id'] as num?)?.toInt(),
      accountId: (map['account_id'] ?? '').toString(),
      renewalSeq: (map['renewal_seq'] as num?)?.toInt() ?? 0,
      licenseNumber: (map['license_number'] ?? '').toString(),
      tierCode: (map['tier_code'] ?? 'YRL').toString(),
      tierLabel: (map['tier_label'] ?? 'Yearly (12 Months)').toString(),
      packageTier: (map['package_tier'] ?? 'enterprise').toString(),
      accessMode: (map['access_mode'] ?? 'offline').toString(),
      systemRole: (map['system_role'] ?? 'primary').toString(),
      parentLicenseNumber: (map['parent_license_number'] ?? '').toString(),
      enabledFeatures: features,
      primaryLanguage: (map['primary_language'] ?? '').toString(),
      clientName: (map['client_name'] ?? '').toString(),
      contactInfo: (map['contact_info'] ?? '').toString(),
      companyEmail: (map['company_email'] ?? '').toString(),
      companyAddress: (map['company_address'] ?? '').toString(),
      businessType: (map['business_type'] ?? 'universal').toString(),
      machineId: (map['machine_id'] ?? '').toString(),
      issuedAt: (map['issued_at'] ?? '').toString(),
      expiryDate: (map['expiry_date'] ?? '').toString(),
      allowUpdates: map['allow_updates'] != false && map['allow_updates'] != 0,
      isRevoked: map['is_revoked'] == true || map['is_revoked'] == 1,
      revokedAt: (map['revoked_at'] ?? '').toString(),
      revokeReason: (map['revoke_reason'] ?? '').toString(),
      licenseKey: (map['license_key'] ?? '').toString(),
    );
  }
}

/// Persistent vendor-only license account record stored in the vendor SQLite DB
/// alongside complete renewal history, role binding, and revocation flags.
class VendorLicenseRecord {
  final String id;
  final String licenseNumber;
  final String clientName;
  final String businessType;
  final String accessMode; // 'offline', 'hybrid', 'online'
  final String
      packageTier; // 'starter', 'standard', 'pro', 'enterprise', 'custom'
  final List<String> enabledFeatures;
  final String primaryLanguage;
  final String contactInfo;
  final String companyEmail;
  final String companyAddress;
  final String systemRole; // 'primary' | 'secondary'
  final String parentLicenseNumber;
  final String machineId;
  final String tierCode;
  final String tierLabel;
  final String generatedAt;
  final String nextRenewalDate; // YYYY-MM-DD or 'Lifetime'
  final bool allowUpdates;
  final int renewalCount;
  final bool isRevoked;
  final String revokedAt;
  final String revokeReason;
  final bool isDuplicateFlagged;
  final String licenseKey;
  final String appVersionIssued;
  final List<VendorLicenseRenewalEntry> renewals;

  const VendorLicenseRecord({
    required this.id,
    this.licenseNumber = '',
    required this.clientName,
    required this.businessType,
    this.accessMode = 'offline',
    this.packageTier = 'enterprise',
    this.enabledFeatures = const ['*'],
    this.primaryLanguage = '',
    this.contactInfo = '',
    this.companyEmail = '',
    this.companyAddress = '',
    this.systemRole = 'primary',
    this.parentLicenseNumber = '',
    required this.machineId,
    required this.tierCode,
    required this.tierLabel,
    required this.generatedAt,
    required this.nextRenewalDate,
    this.allowUpdates = true,
    this.renewalCount = 0,
    this.isRevoked = false,
    this.revokedAt = '',
    this.revokeReason = '',
    this.isDuplicateFlagged = false,
    required this.licenseKey,
    this.appVersionIssued = '1.2.0+4',
    this.renewals = const [],
  });

  bool get isSecondary => systemRole.toLowerCase() == 'secondary';
  bool get isPrimary => !isSecondary;

  String get keySha256 =>
      VendorLicenseRegistryService.computeLicenseKeySha256(licenseKey);

  VendorLicenseRecord copyWith({
    String? licenseNumber,
    String? clientName,
    String? businessType,
    String? accessMode,
    String? packageTier,
    List<String>? enabledFeatures,
    String? primaryLanguage,
    String? contactInfo,
    String? companyEmail,
    String? companyAddress,
    String? systemRole,
    String? parentLicenseNumber,
    String? machineId,
    String? tierCode,
    String? tierLabel,
    String? generatedAt,
    String? nextRenewalDate,
    bool? allowUpdates,
    int? renewalCount,
    bool? isRevoked,
    String? revokedAt,
    String? revokeReason,
    bool? isDuplicateFlagged,
    String? licenseKey,
    String? appVersionIssued,
    List<VendorLicenseRenewalEntry>? renewals,
  }) {
    return VendorLicenseRecord(
      id: id,
      licenseNumber: licenseNumber ?? this.licenseNumber,
      clientName: clientName ?? this.clientName,
      businessType: businessType ?? this.businessType,
      accessMode: accessMode ?? this.accessMode,
      packageTier: packageTier ?? this.packageTier,
      enabledFeatures: enabledFeatures ?? this.enabledFeatures,
      primaryLanguage: primaryLanguage ?? this.primaryLanguage,
      contactInfo: contactInfo ?? this.contactInfo,
      companyEmail: companyEmail ?? this.companyEmail,
      companyAddress: companyAddress ?? this.companyAddress,
      systemRole: systemRole ?? this.systemRole,
      parentLicenseNumber: parentLicenseNumber ?? this.parentLicenseNumber,
      machineId: machineId ?? this.machineId,
      tierCode: tierCode ?? this.tierCode,
      tierLabel: tierLabel ?? this.tierLabel,
      generatedAt: generatedAt ?? this.generatedAt,
      nextRenewalDate: nextRenewalDate ?? this.nextRenewalDate,
      allowUpdates: allowUpdates ?? this.allowUpdates,
      renewalCount: renewalCount ?? this.renewalCount,
      isRevoked: isRevoked ?? this.isRevoked,
      revokedAt: revokedAt ?? this.revokedAt,
      revokeReason: revokeReason ?? this.revokeReason,
      isDuplicateFlagged: isDuplicateFlagged ?? this.isDuplicateFlagged,
      licenseKey: licenseKey ?? this.licenseKey,
      appVersionIssued: appVersionIssued ?? this.appVersionIssued,
      renewals: renewals ?? this.renewals,
    );
  }

  String get statusLabel {
    if (isRevoked) return 'REVOKED';
    if (isDuplicateFlagged) return 'DUPLICATE LOCKED';
    if (tierCode == 'LFT' || nextRenewalDate == 'Lifetime') {
      return 'Lifetime';
    }
    final exp = DateTime.tryParse(nextRenewalDate);
    if (exp == null) return 'Unknown';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expDay = DateTime(exp.year, exp.month, exp.day);
    final diff = expDay.difference(today).inDays;
    if (diff < 0) return 'Expired';
    if (diff <= 14) return 'Renewal Due (${diff}d)';
    return 'Active (${diff}d)';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'license_number': licenseNumber,
        'client_name': clientName,
        'business_type': businessType,
        'access_mode': accessMode,
        'package_tier': packageTier,
        'enabled_features': enabledFeatures,
        'primary_language': primaryLanguage,
        'contact_info': contactInfo,
        'company_email': companyEmail,
        'company_address': companyAddress,
        'system_role': systemRole,
        'parent_license_number': parentLicenseNumber,
        'machine_id': machineId,
        'tier_code': tierCode,
        'tier_label': tierLabel,
        'generated_at': generatedAt,
        'next_renewal_date': nextRenewalDate,
        'allow_updates': allowUpdates,
        'renewal_count': renewalCount,
        'is_revoked': isRevoked,
        'revoked_at': revokedAt,
        'revoke_reason': revokeReason,
        'is_duplicate_flagged': isDuplicateFlagged,
        'license_key': licenseKey,
        'app_version_issued': appVersionIssued,
        'renewals': renewals.map((r) => r.toJson()).toList(),
      };

  factory VendorLicenseRecord.fromJson(Map<String, dynamic> map) {
    final rawFeatures = map['enabled_features'] ?? map['enabled_features_json'];
    List<String> features = const ['*'];
    if (rawFeatures is List) {
      features = rawFeatures.map((e) => e.toString()).toList();
    } else if (rawFeatures is String && rawFeatures.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFeatures);
        if (decoded is List) {
          features = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }

    final rawRenewals = map['renewals'];
    final renewals = rawRenewals is List
        ? rawRenewals
            .whereType<Map>()
            .map((e) => VendorLicenseRenewalEntry.fromJson(
                Map<String, dynamic>.from(e)))
            .toList()
        : const <VendorLicenseRenewalEntry>[];

    final idStr = (map['id'] ?? '').toString();
    final licNoRaw = (map['license_number'] ?? '').toString().trim();
    return VendorLicenseRecord(
      id: idStr,
      licenseNumber: licNoRaw.isNotEmpty ? licNoRaw : idStr,
      clientName: (map['client_name'] ?? '').toString(),
      businessType: (map['business_type'] ?? 'universal').toString(),
      accessMode: (map['access_mode'] ?? 'offline').toString(),
      packageTier: (map['package_tier'] ?? 'enterprise').toString(),
      enabledFeatures: features,
      primaryLanguage: (map['primary_language'] ?? '').toString(),
      contactInfo: (map['contact_info'] ?? '').toString(),
      companyEmail: (map['company_email'] ?? '').toString(),
      companyAddress: (map['company_address'] ?? '').toString(),
      systemRole: (map['system_role'] ?? 'primary').toString(),
      parentLicenseNumber: (map['parent_license_number'] ?? '').toString(),
      machineId: (map['machine_id'] ?? '').toString(),
      tierCode: (map['tier_code'] ?? 'YRL').toString(),
      tierLabel: (map['tier_label'] ?? 'Yearly (12 Months)').toString(),
      generatedAt: (map['generated_at'] ?? '').toString(),
      nextRenewalDate: (map['next_renewal_date'] ?? '').toString(),
      allowUpdates: map['allow_updates'] != false && map['allow_updates'] != 0,
      renewalCount: (map['renewal_count'] as num?)?.toInt() ??
          (renewals.isNotEmpty ? (renewals.length - 1) : 0),
      isRevoked: map['is_revoked'] == true || map['is_revoked'] == 1,
      revokedAt: (map['revoked_at'] ?? '').toString(),
      revokeReason: (map['revoke_reason'] ?? '').toString(),
      isDuplicateFlagged: map['is_duplicate_flagged'] == true ||
          map['is_duplicate_flagged'] == 1,
      licenseKey: (map['license_key'] ?? '').toString(),
      appVersionIssued: (map['app_version_issued'] ?? '1.2.0+4').toString(),
      renewals: renewals,
    );
  }
}

/// Manages the vendor SQLite license & renewal database (`vendor_registry.db`),
/// JSON mirror, website sync, CSV/JSON export, revocation lists, and `version.json`.
class VendorLicenseRegistryService {
  final File? registryFileOverride;
  final File? configFileOverride;
  final File? dbFileOverride;

  const VendorLicenseRegistryService({
    this.registryFileOverride,
    this.configFileOverride,
    this.dbFileOverride,
  });

  static bool _ffiInitialized = false;

  static void _ensureFfi() {
    if (_ffiInitialized) return;
    sqfliteFfiInit();
    _ffiInitialized = true;
  }

  static String computeLicenseKeySha256(String licenseKey) {
    final normalized = licenseKey.trim();
    if (normalized.isEmpty) return '';
    return sha256.convert(utf8.encode(normalized)).toString().toLowerCase();
  }

  static Directory resolvePortableVendorDir() {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final exeDir = File(Platform.resolvedExecutable).parent;
        final probe = File(p.join(exeDir.path, '.vendor_write_test'));
        probe.writeAsStringSync('ok');
        probe.deleteSync();
        return exeDir;
      } catch (_) {
        // Read-only location fallback below
      }
    }
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Directory.current.path;
    final dir = Directory(p.join(base, 'SmartPOS_Vendor'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  File get _registryFile =>
      registryFileOverride ??
      File(p.join(resolvePortableVendorDir().path, 'vendor_licenses.json'));

  File get _configFile =>
      configFileOverride ??
      File(p.join(resolvePortableVendorDir().path, 'vendor_sync_config.json'));

  File get _dbFile {
    if (dbFileOverride != null) return dbFileOverride!;
    if (registryFileOverride != null) {
      return File(
          p.join(registryFileOverride!.parent.path, 'vendor_registry.db'));
    }
    return File(p.join(resolvePortableVendorDir().path, 'vendor_registry.db'));
  }

  String get registryPath => _dbFile.path;
  String get jsonMirrorPath => _registryFile.path;

  Future<T> _withDb<T>(Future<T> Function(Database db) action) async {
    _ensureFfi();
    final dbFile = _dbFile;
    if (!dbFile.parent.existsSync()) {
      dbFile.parent.createSync(recursive: true);
    }
    final db = await databaseFactoryFfi.openDatabase(
      dbFile.path,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
        onCreate: (db, _) async => _createSchema(db),
        onOpen: (db) async => _createSchema(db),
      ),
    );
    try {
      return await action(db);
    } finally {
      await db.close();
    }
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS license_accounts (
        id TEXT PRIMARY KEY,
        license_number TEXT NOT NULL DEFAULT '',
        client_name TEXT NOT NULL,
        company_email TEXT NOT NULL DEFAULT '',
        company_address TEXT NOT NULL DEFAULT '',
        contact_info TEXT NOT NULL DEFAULT '',
        business_type TEXT NOT NULL DEFAULT 'universal',
        system_role TEXT NOT NULL DEFAULT 'primary',
        parent_license_number TEXT NOT NULL DEFAULT '',
        access_mode TEXT NOT NULL DEFAULT 'offline',
        package_tier TEXT NOT NULL DEFAULT 'enterprise',
        enabled_features_json TEXT NOT NULL DEFAULT '["*"]',
        primary_language TEXT NOT NULL DEFAULT '',
        machine_id TEXT NOT NULL,
        tier_code TEXT NOT NULL,
        tier_label TEXT NOT NULL,
        generated_at TEXT NOT NULL,
        next_renewal_date TEXT NOT NULL,
        allow_updates INTEGER NOT NULL DEFAULT 1,
        renewal_count INTEGER NOT NULL DEFAULT 0,
        is_revoked INTEGER NOT NULL DEFAULT 0,
        revoked_at TEXT NOT NULL DEFAULT '',
        revoke_reason TEXT NOT NULL DEFAULT '',
        is_duplicate_flagged INTEGER NOT NULL DEFAULT 0,
        license_key TEXT NOT NULL,
        app_version_issued TEXT NOT NULL DEFAULT '1.2.0+4',
        updated_at TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS license_renewals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id TEXT NOT NULL,
        renewal_seq INTEGER NOT NULL,
        license_number TEXT NOT NULL,
        tier_code TEXT NOT NULL,
        tier_label TEXT NOT NULL,
        package_tier TEXT NOT NULL,
        access_mode TEXT NOT NULL,
        system_role TEXT NOT NULL DEFAULT 'primary',
        parent_license_number TEXT NOT NULL DEFAULT '',
        enabled_features_json TEXT NOT NULL,
        primary_language TEXT NOT NULL DEFAULT '',
        client_name TEXT NOT NULL,
        contact_info TEXT NOT NULL DEFAULT '',
        company_email TEXT NOT NULL DEFAULT '',
        company_address TEXT NOT NULL DEFAULT '',
        business_type TEXT NOT NULL DEFAULT 'universal',
        machine_id TEXT NOT NULL,
        issued_at TEXT NOT NULL,
        expiry_date TEXT NOT NULL,
        allow_updates INTEGER NOT NULL DEFAULT 1,
        is_revoked INTEGER NOT NULL DEFAULT 0,
        revoked_at TEXT NOT NULL DEFAULT '',
        revoke_reason TEXT NOT NULL DEFAULT '',
        license_key TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  /// Generates a clean human-readable serial number for a fresh issue or renewal.
  static String nextLicenseNumber({
    VendorLicenseRecord? existingAccount,
    required List<VendorLicenseRecord> existingRecords,
    DateTime? now,
  }) {
    final dt = now ?? DateTime.now();
    if (existingAccount != null &&
        existingAccount.licenseNumber.trim().isNotEmpty) {
      final base = existingAccount.licenseNumber
          .trim()
          .replaceFirst(RegExp(r'-R\d+$', caseSensitive: false), '');
      final nextSeq = existingAccount.renewalCount + 1;
      return '$base-R$nextSeq';
    }
    final dateTag =
        '${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}';
    var seq = existingRecords.length + 1;
    final used = existingRecords.map((r) => r.licenseNumber).toSet();
    while (used.contains('LIC-$dateTag-${seq.toString().padLeft(4, '0')}')) {
      seq++;
    }
    return 'LIC-$dateTag-${seq.toString().padLeft(4, '0')}';
  }

  Future<void> _migrateLegacyJsonIfEmpty(Database db) async {
    final existingCount =
        (await db.rawQuery('SELECT COUNT(*) as c FROM license_accounts'))
            .first['c'] as num?;
    if ((existingCount?.toInt() ?? 0) > 0) return;
    if (!_registryFile.existsSync()) return;

    try {
      final raw = await _registryFile.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      final List<dynamic> list = decoded is List
          ? decoded
          : (decoded is Map<String, dynamic> && decoded['licenses'] is List
              ? decoded['licenses'] as List<dynamic>
              : const []);
      for (final item in list.whereType<Map>()) {
        final rec =
            VendorLicenseRecord.fromJson(Map<String, dynamic>.from(item));
        await _writeAccountAndRenewals(db, rec);
      }
    } catch (_) {
      // Corrupt legacy file cannot block DB initialization
    }
  }

  Future<void> _writeAccountAndRenewals(
      Database db, VendorLicenseRecord rec) async {
    final nowIso = DateTime.now().toIso8601String();
    final licNo =
        rec.licenseNumber.trim().isNotEmpty ? rec.licenseNumber.trim() : rec.id;
    await db.insert(
      'license_accounts',
      {
        'id': rec.id,
        'license_number': licNo,
        'client_name': rec.clientName,
        'company_email': rec.companyEmail,
        'company_address': rec.companyAddress,
        'contact_info': rec.contactInfo,
        'business_type': rec.businessType,
        'system_role': rec.systemRole,
        'parent_license_number': rec.parentLicenseNumber,
        'access_mode': rec.accessMode,
        'package_tier': rec.packageTier,
        'enabled_features_json': jsonEncode(rec.enabledFeatures),
        'primary_language': rec.primaryLanguage,
        'machine_id': rec.machineId,
        'tier_code': rec.tierCode,
        'tier_label': rec.tierLabel,
        'generated_at': rec.generatedAt,
        'next_renewal_date': rec.nextRenewalDate,
        'allow_updates': rec.allowUpdates ? 1 : 0,
        'renewal_count': rec.renewalCount,
        'is_revoked': rec.isRevoked ? 1 : 0,
        'revoked_at': rec.revokedAt,
        'revoke_reason': rec.revokeReason,
        'is_duplicate_flagged': rec.isDuplicateFlagged ? 1 : 0,
        'license_key': rec.licenseKey,
        'app_version_issued': rec.appVersionIssued,
        'updated_at': nowIso,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    if (rec.renewals.isNotEmpty) {
      await db.delete('license_renewals',
          where: 'account_id = ?', whereArgs: [rec.id]);
      for (final entry in rec.renewals) {
        await db.insert('license_renewals', {
          'account_id': rec.id,
          'renewal_seq': entry.renewalSeq,
          'license_number': entry.licenseNumber,
          'tier_code': entry.tierCode,
          'tier_label': entry.tierLabel,
          'package_tier': entry.packageTier,
          'access_mode': entry.accessMode,
          'system_role': entry.systemRole,
          'parent_license_number': entry.parentLicenseNumber,
          'enabled_features_json': jsonEncode(entry.enabledFeatures),
          'primary_language': entry.primaryLanguage,
          'client_name': entry.clientName,
          'contact_info': entry.contactInfo,
          'company_email': entry.companyEmail,
          'company_address': entry.companyAddress,
          'business_type': entry.businessType,
          'machine_id': entry.machineId,
          'issued_at': entry.issuedAt,
          'expiry_date': entry.expiryDate,
          'allow_updates': entry.allowUpdates ? 1 : 0,
          'is_revoked': entry.isRevoked ? 1 : 0,
          'revoked_at': entry.revokedAt,
          'revoke_reason': entry.revokeReason,
          'license_key': entry.licenseKey,
          'created_at': nowIso,
        });
      }
    } else {
      final count = (await db.rawQuery(
              'SELECT COUNT(*) as c FROM license_renewals WHERE account_id = ?',
              [rec.id]))
          .first['c'] as num?;
      if ((count?.toInt() ?? 0) == 0) {
        await db.insert('license_renewals', {
          'account_id': rec.id,
          'renewal_seq': rec.renewalCount,
          'license_number': licNo,
          'tier_code': rec.tierCode,
          'tier_label': rec.tierLabel,
          'package_tier': rec.packageTier,
          'access_mode': rec.accessMode,
          'system_role': rec.systemRole,
          'parent_license_number': rec.parentLicenseNumber,
          'enabled_features_json': jsonEncode(rec.enabledFeatures),
          'primary_language': rec.primaryLanguage,
          'client_name': rec.clientName,
          'contact_info': rec.contactInfo,
          'company_email': rec.companyEmail,
          'company_address': rec.companyAddress,
          'business_type': rec.businessType,
          'machine_id': rec.machineId,
          'issued_at': rec.generatedAt,
          'expiry_date': rec.nextRenewalDate,
          'allow_updates': rec.allowUpdates ? 1 : 0,
          'is_revoked': rec.isRevoked ? 1 : 0,
          'revoked_at': rec.revokedAt,
          'revoke_reason': rec.revokeReason,
          'license_key': rec.licenseKey,
          'created_at': nowIso,
        });
      }
    }
  }

  Future<List<VendorLicenseRecord>> _readAllFromDb(Database db) async {
    final accountRows = await db.query('license_accounts',
        orderBy: 'updated_at DESC, rowid ASC');
    final renewalRows =
        await db.query('license_renewals', orderBy: 'renewal_seq ASC, id ASC');
    final renewalsByAccount = <String, List<VendorLicenseRenewalEntry>>{};
    for (final row in renewalRows) {
      final entry =
          VendorLicenseRenewalEntry.fromJson(Map<String, dynamic>.from(row));
      renewalsByAccount.putIfAbsent(entry.accountId, () => []).add(entry);
    }

    return accountRows.map((row) {
      final map = Map<String, dynamic>.from(row);
      final rec = VendorLicenseRecord.fromJson(map);
      final hist = renewalsByAccount[rec.id] ?? const [];
      return rec.copyWith(renewals: hist);
    }).toList();
  }

  Future<void> _writeJsonMirror(List<VendorLicenseRecord> records) async {
    try {
      final parent = _registryFile.parent;
      if (!parent.existsSync()) {
        parent.createSync(recursive: true);
      }
      final payload = {
        'schema': 'smartpos_vendor_registry_v2',
        'updated_at': DateTime.now().toIso8601String(),
        'total_clients': records.length,
        'licenses': records.map((r) => r.toJson()).toList(),
      };
      const encoder = JsonEncoder.withIndent('  ');
      await _registryFile.writeAsString(encoder.convert(payload), flush: true);
    } catch (_) {}
  }

  Future<List<VendorLicenseRecord>> loadRecords() async {
    try {
      return await _withDb((db) async {
        await _migrateLegacyJsonIfEmpty(db);
        return _readAllFromDb(db);
      });
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRecords(List<VendorLicenseRecord> records) async {
    await _withDb((db) async {
      await db.transaction((txn) async {
        await txn.delete('license_renewals');
        await txn.delete('license_accounts');
      });
      for (final rec in records) {
        await _writeAccountAndRenewals(db, rec);
      }
    });
    await _writeJsonMirror(records);
  }

  Future<List<VendorLicenseRecord>> upsertRecord(
      VendorLicenseRecord record) async {
    final all = await _withDb((db) async {
      await _migrateLegacyJsonIfEmpty(db);
      await _writeAccountAndRenewals(db, record);
      return _readAllFromDb(db);
    });
    await _writeJsonMirror(all);
    return all;
  }

  /// Records either a brand-new client account OR a renewal on [existingAccount],
  /// incrementing `renewalCount` and appending a [VendorLicenseRenewalEntry] row.
  Future<({VendorLicenseRecord record, List<VendorLicenseRecord> allRecords})>
      issueOrRenewLicense({
    VendorLicenseRecord? existingAccount,
    required String accountId,
    required String licenseNumber,
    required String clientName,
    required String businessType,
    required String accessMode,
    required String packageTier,
    required List<String> enabledFeatures,
    required String primaryLanguage,
    required String contactInfo,
    String companyEmail = '',
    String companyAddress = '',
    String systemRole = 'primary',
    String parentLicenseNumber = '',
    required String machineId,
    required String tierCode,
    required String tierLabel,
    required String generatedAt,
    required String nextRenewalDate,
    required bool allowUpdates,
    required String licenseKey,
  }) async {
    final nextRenewalCount =
        existingAccount != null ? existingAccount.renewalCount + 1 : 0;
    final newEntry = VendorLicenseRenewalEntry(
      accountId: accountId,
      renewalSeq: nextRenewalCount,
      licenseNumber: licenseNumber,
      tierCode: tierCode,
      tierLabel: tierLabel,
      packageTier: packageTier,
      accessMode: accessMode,
      systemRole: systemRole,
      parentLicenseNumber: parentLicenseNumber,
      enabledFeatures: List<String>.from(enabledFeatures),
      primaryLanguage: primaryLanguage,
      clientName: clientName,
      contactInfo: contactInfo,
      companyEmail: companyEmail,
      companyAddress: companyAddress,
      businessType: businessType,
      machineId: machineId,
      issuedAt: generatedAt,
      expiryDate: nextRenewalDate,
      allowUpdates: allowUpdates,
      isRevoked: false,
      licenseKey: licenseKey,
    );

    final priorHistory = existingAccount != null
        ? List<VendorLicenseRenewalEntry>.from(existingAccount.renewals)
        : <VendorLicenseRenewalEntry>[];
    if (existingAccount != null && priorHistory.isEmpty) {
      priorHistory.add(
        VendorLicenseRenewalEntry(
          accountId: accountId,
          renewalSeq: 0,
          licenseNumber: existingAccount.licenseNumber.isNotEmpty
              ? existingAccount.licenseNumber
              : accountId,
          tierCode: existingAccount.tierCode,
          tierLabel: existingAccount.tierLabel,
          packageTier: existingAccount.packageTier,
          accessMode: existingAccount.accessMode,
          systemRole: existingAccount.systemRole,
          parentLicenseNumber: existingAccount.parentLicenseNumber,
          enabledFeatures: existingAccount.enabledFeatures,
          primaryLanguage: existingAccount.primaryLanguage,
          clientName: existingAccount.clientName,
          contactInfo: existingAccount.contactInfo,
          companyEmail: existingAccount.companyEmail,
          companyAddress: existingAccount.companyAddress,
          businessType: existingAccount.businessType,
          machineId: existingAccount.machineId,
          issuedAt: existingAccount.generatedAt,
          expiryDate: existingAccount.nextRenewalDate,
          allowUpdates: existingAccount.allowUpdates,
          isRevoked: existingAccount.isRevoked,
          revokedAt: existingAccount.revokedAt,
          revokeReason: existingAccount.revokeReason,
          licenseKey: existingAccount.licenseKey,
        ),
      );
    }
    priorHistory.add(newEntry);

    final record = VendorLicenseRecord(
      id: accountId,
      licenseNumber: licenseNumber,
      clientName: clientName,
      businessType: businessType,
      accessMode: accessMode,
      packageTier: packageTier,
      enabledFeatures: List<String>.from(enabledFeatures),
      primaryLanguage: primaryLanguage,
      contactInfo: contactInfo,
      companyEmail: companyEmail,
      companyAddress: companyAddress,
      systemRole: systemRole,
      parentLicenseNumber: parentLicenseNumber,
      machineId: machineId,
      tierCode: tierCode,
      tierLabel: tierLabel,
      generatedAt: generatedAt,
      nextRenewalDate: nextRenewalDate,
      allowUpdates: allowUpdates,
      renewalCount: nextRenewalCount,
      isRevoked: false,
      isDuplicateFlagged: false,
      licenseKey: licenseKey,
      renewals: priorHistory,
    );

    final all = await upsertRecord(record);
    return (record: record, allRecords: all);
  }

  /// Marks a license account (and all of its issued renewals when revoking)
  /// as revoked or reinstated, or toggles duplicate-license lockout.
  Future<List<VendorLicenseRecord>> updateSecurityFlags(
    String accountId, {
    bool? isRevoked,
    String revokeReason = '',
    bool? isDuplicateFlagged,
  }) async {
    final all = await _withDb((db) async {
      await _migrateLegacyJsonIfEmpty(db);
      final nowIso = DateTime.now().toIso8601String();
      if (isRevoked != null) {
        await db.update(
          'license_accounts',
          {
            'is_revoked': isRevoked ? 1 : 0,
            'revoked_at': isRevoked ? nowIso : '',
            'revoke_reason': isRevoked ? revokeReason : '',
            'updated_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [accountId],
        );
        await db.update(
          'license_renewals',
          {
            'is_revoked': isRevoked ? 1 : 0,
            'revoked_at': isRevoked ? nowIso : '',
            'revoke_reason': isRevoked ? revokeReason : '',
          },
          where: 'account_id = ?',
          whereArgs: [accountId],
        );
      }
      if (isDuplicateFlagged != null) {
        await db.update(
          'license_accounts',
          {
            'is_duplicate_flagged': isDuplicateFlagged ? 1 : 0,
            'updated_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [accountId],
        );
      }
      return _readAllFromDb(db);
    });
    await _writeJsonMirror(all);
    return all;
  }

  Future<List<VendorLicenseRecord>> deleteRecord(String id) async {
    final all = await _withDb((db) async {
      await db
          .delete('license_renewals', where: 'account_id = ?', whereArgs: [id]);
      await db.delete('license_accounts', where: 'id = ?', whereArgs: [id]);
      return _readAllFromDb(db);
    });
    await _writeJsonMirror(all);
    return all;
  }

  /// Collects all revoked license numbers and key SHA-256 hashes from [records]
  /// (including child secondary terminals linked to a revoked Primary license).
  static List<String> collectRevokedTokens(List<VendorLicenseRecord> records) {
    final revokedPrimaryNumbers = records
        .where((r) => r.isRevoked && r.isPrimary && r.licenseNumber.isNotEmpty)
        .map((r) => r.licenseNumber.trim().toUpperCase())
        .toSet();

    final tokens = <String>{};
    for (final rec in records) {
      final parentRevoked = rec.isSecondary &&
          rec.parentLicenseNumber.trim().isNotEmpty &&
          revokedPrimaryNumbers
              .contains(rec.parentLicenseNumber.trim().toUpperCase());
      if (rec.isRevoked || parentRevoked) {
        if (rec.licenseNumber.trim().isNotEmpty) {
          tokens.add(rec.licenseNumber.trim().toUpperCase());
        }
        final hash = computeLicenseKeySha256(rec.licenseKey);
        if (hash.isNotEmpty) tokens.add(hash);
      }
      for (final entry in rec.renewals) {
        if (entry.isRevoked || rec.isRevoked || parentRevoked) {
          if (entry.licenseNumber.trim().isNotEmpty) {
            tokens.add(entry.licenseNumber.trim().toUpperCase());
          }
          final h = computeLicenseKeySha256(entry.licenseKey);
          if (h.isNotEmpty) tokens.add(h);
        }
      }
    }
    return tokens.toList();
  }

  /// Collects license numbers and key hashes flagged for multi-machine duplication.
  static List<String> collectDuplicateBlockedTokens(
      List<VendorLicenseRecord> records) {
    final tokens = <String>{};
    for (final rec in records) {
      if (rec.isDuplicateFlagged) {
        if (rec.licenseNumber.trim().isNotEmpty) {
          tokens.add(rec.licenseNumber.trim().toUpperCase());
        }
        final hash = computeLicenseKeySha256(rec.licenseKey);
        if (hash.isNotEmpty) tokens.add(hash);
        for (final entry in rec.renewals) {
          if (entry.licenseNumber.trim().isNotEmpty) {
            tokens.add(entry.licenseNumber.trim().toUpperCase());
          }
          final h = computeLicenseKeySha256(entry.licenseKey);
          if (h.isNotEmpty) tokens.add(h);
        }
      }
    }
    return tokens.toList();
  }

  Future<Map<String, String>> loadSyncConfig() async {
    try {
      if (!_configFile.existsSync()) return {};
      final decoded = jsonDecode(await _configFile.readAsString());
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  Future<void> saveSyncConfig({
    required String websiteSyncUrl,
    required String apiToken,
    required String publicUpdateBaseUrl,
  }) async {
    final parent = _configFile.parent;
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }
    const encoder = JsonEncoder.withIndent('  ');
    await _configFile.writeAsString(
      encoder.convert({
        'website_sync_url': websiteSyncUrl.trim(),
        'api_token': apiToken.trim(),
        'public_update_base_url': publicUpdateBaseUrl.trim(),
      }),
      flush: true,
    );
  }

  String buildExportJson(List<VendorLicenseRecord> records) {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert({
      'exported_at': DateTime.now().toIso8601String(),
      'total_clients': records.length,
      'revoked_licenses': collectRevokedTokens(records),
      'blocked_duplicate_licenses': collectDuplicateBlockedTokens(records),
      'licenses': records.map((r) => r.toJson()).toList(),
    });
  }

  String buildExportCsv(List<VendorLicenseRecord> records) {
    String esc(String v) {
      var safe = v;
      if (safe.isNotEmpty &&
          (safe.startsWith('=') ||
              safe.startsWith('+') ||
              safe.startsWith('-') ||
              safe.startsWith('@') ||
              safe.startsWith('\t') ||
              safe.startsWith('\r'))) {
        safe = "'$safe";
      }
      return '"${safe.replaceAll('"', '""')}"';
    }

    final buf = StringBuffer('\uFEFF');
    buf.writeln(
      'id,license_number,system_role,parent_license_number,client_name,contact_info,company_email,company_address,business_type,access_mode,package_tier,enabled_features,primary_language,machine_id,tier_code,tier_label,generated_at,next_renewal_date,renewal_count,allow_updates,is_revoked,status,license_key',
    );
    for (final r in records) {
      buf.writeln([
        esc(r.id),
        esc(r.licenseNumber),
        esc(r.systemRole),
        esc(r.parentLicenseNumber),
        esc(r.clientName),
        esc(r.contactInfo),
        esc(r.companyEmail),
        esc(r.companyAddress),
        esc(r.businessType),
        esc(r.accessMode),
        esc(r.packageTier),
        esc(r.enabledFeatures.join('|')),
        esc(r.primaryLanguage),
        esc(r.machineId),
        esc(r.tierCode),
        esc(r.tierLabel),
        esc(r.generatedAt),
        esc(r.nextRenewalDate),
        esc('${r.renewalCount}'),
        esc(r.allowUpdates ? '1' : '0'),
        esc(r.isRevoked ? '1' : '0'),
        esc(r.statusLabel),
        esc(r.licenseKey),
      ].join(','));
    }
    return buf.toString();
  }

  /// Pushes all vendor license records to the vendor's website endpoint via HTTP POST JSON.
  Future<Map<String, dynamic>> pushRegistryToWebsite({
    required String syncUrl,
    required String apiToken,
    required List<VendorLicenseRecord> records,
  }) async {
    final uri = Uri.tryParse(syncUrl.trim());
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      return {
        'success': false,
        'message': 'Please enter a valid https:// website API URL.',
      };
    }
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (apiToken.trim().isNotEmpty)
          'Authorization': 'Bearer ${apiToken.trim()}',
        if (apiToken.trim().isNotEmpty) 'X-Vendor-Token': apiToken.trim(),
      };
      final response = await http
          .post(
            uri,
            headers: headers,
            body: buildExportJson(records),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return {
          'success': true,
          'status_code': response.statusCode,
          'message':
              'Synced ${records.length} license record(s) to website (HTTP ${response.statusCode}).',
        };
      }
      return {
        'success': false,
        'status_code': response.statusCode,
        'message':
            'Website returned HTTP ${response.statusCode}: ${response.body}',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Website sync failed: $e',
      };
    }
  }

  /// Builds a ready-to-upload `version.json` manifest from a built installer `.exe`.
  static Future<Map<String, dynamic>> buildUpdateManifestForFile({
    required String installerFilePath,
    required String version,
    required int buildNumber,
    required String downloadUrl,
    required String releaseNotes,
    String licenseVerifyUrl = '',
    bool requiresActiveLicense = true,
    List<String> revokedLicenses = const [],
    List<String> blockedDuplicateLicenses = const [],
  }) async {
    final file = File(installerFilePath.trim());
    if (!file.existsSync()) {
      throw FileSystemException('Installer file not found', installerFilePath);
    }
    final bytes = await file.readAsBytes();
    final digest = sha256.convert(bytes).toString().toLowerCase();
    final sizeMb =
        double.parse((bytes.length / (1024 * 1024)).toStringAsFixed(2));
    final today = DateTime.now().toIso8601String().split('T').first;

    return {
      'version': version.trim(),
      'build': buildNumber,
      'release_date': today,
      'download_url': downloadUrl.trim(),
      'sha256': digest,
      'download_size_mb': sizeMb,
      'release_notes': releaseNotes.trim(),
      'requires_active_license': requiresActiveLicense,
      if (licenseVerifyUrl.trim().isNotEmpty)
        'license_verify_url': licenseVerifyUrl.trim(),
      if (revokedLicenses.isNotEmpty) 'revoked_licenses': revokedLicenses,
      if (blockedDuplicateLicenses.isNotEmpty)
        'blocked_duplicate_licenses': blockedDuplicateLicenses,
    };
  }
}
