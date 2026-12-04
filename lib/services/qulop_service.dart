import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/export.dart';
import '../models/models.dart';
import 'app_logger.dart';

enum QulopTier {
  trial,
  quarterly,
  halfYearly,
  yearly,
  custom,
  lifetime,
  expired,
  invalid,
}

/// Live license & feature authority retrieved by Secondary terminals from the Primary LAN Server.
class PrimaryServerLicenseState {
  final bool isReachable;
  final bool primaryValid;
  final bool primaryRevoked;
  final bool allowLanTerminals;
  final String licenseNumber;
  final Set<String> activeLicensedFeatures;
  final bool multiCurrencyEnabled;
  final bool enableTax;
  final String primaryLanguage;
  final bool allowsMultiLanguage;
  final String primaryHardwareId;
  final String? errorMessage;

  const PrimaryServerLicenseState({
    required this.isReachable,
    this.primaryValid = false,
    this.primaryRevoked = false,
    this.allowLanTerminals = false,
    this.licenseNumber = '',
    this.activeLicensedFeatures = const {},
    this.multiCurrencyEnabled = false,
    this.enableTax = false,
    this.primaryLanguage = 'en',
    this.allowsMultiLanguage = false,
    this.primaryHardwareId = '',
    this.errorMessage,
  });

  bool get isOperational =>
      isReachable && primaryValid && !primaryRevoked && allowLanTerminals;
}

class QulopStatus {
  final bool isValid;
  final QulopTier tier;
  final String tierLabel;
  final String message;
  final String? clientName;
  final String? targetMac;
  final String? businessType;
  final String licenseNumber;
  final String systemRole; // 'primary' | 'secondary'
  final String parentLicenseNumber;
  final int renewalCount;
  final String accessMode; // 'offline', 'hybrid', 'online'
  final String
      packageTier; // 'starter', 'standard', 'pro', 'enterprise', 'custom'
  final Set<String> licensedFeatures; // {'*'} means Full Featured
  final String?
      licensedPrimaryLanguage; // Locked primary language when multi-language is disabled
  final bool allowUpdates;
  final DateTime? issueDate;
  final DateTime? expiryDate;
  final int remainingDays;
  final bool isNearExpiry; // true if 7 days or less remaining

  const QulopStatus({
    required this.isValid,
    required this.tier,
    required this.tierLabel,
    required this.message,
    this.clientName,
    this.targetMac,
    this.businessType,
    this.licenseNumber = '',
    this.systemRole = 'primary',
    this.parentLicenseNumber = '',
    this.renewalCount = 0,
    this.accessMode = 'offline',
    this.packageTier = 'enterprise',
    this.licensedFeatures = const {'*'},
    this.licensedPrimaryLanguage,
    this.allowUpdates = true,
    this.issueDate,
    this.expiryDate,
    this.remainingDays = 0,
    this.isNearExpiry = false,
  });

  bool get isTrial => tier == QulopTier.trial;
  bool get isLifetime => tier == QulopTier.lifetime;
  bool get isFullFeatured => licensedFeatures.contains('*');
  bool get isSecondaryLicense => systemRole.trim().toLowerCase() == 'secondary';
  bool get isPrimaryLicense => !isSecondaryLicense;
  bool get allowsHybridSync => accessMode == 'hybrid' || accessMode == 'online';
  bool get allowsOnlineApi => accessMode == 'online';
  bool get allowsMultiLanguage {
    if (isSecondaryLicense) {
      final primary = QulopService.primaryAuthorityNotifier.value;
      if (primary != null) {
        if (!primary.isOperational || !primary.allowsMultiLanguage) {
          return false;
        }
      }
    }
    return isFeatureLicensed(BusinessSettings.moduleMultiLanguage);
  }

  String? get lockedPrimaryLanguage {
    if (isSecondaryLicense) {
      final primary = QulopService.primaryAuthorityNotifier.value;
      if (primary != null &&
          !primary.allowsMultiLanguage &&
          primary.primaryLanguage.trim().isNotEmpty) {
        return primary.primaryLanguage.trim().toLowerCase();
      }
    }
    return (licensedPrimaryLanguage != null &&
            licensedPrimaryLanguage!.trim().isNotEmpty)
        ? licensedPrimaryLanguage!.trim().toLowerCase()
        : null;
  }

  bool get isPrimaryLanguageLocked => isValid && !allowsMultiLanguage;
  String get accessModeLabel => QulopService.getAccessModeLabel(accessMode);
  String get packageTierLabel => QulopService.getPackageTierLabel(packageTier);
  QulopTier get type => tier;

  /// Returns true if [moduleKey] is permitted by the active commercial package
  /// and (for Secondary terminals) by the connected Primary Server authority.
  bool isFeatureLicensed(String moduleKey) {
    if (!isValid) return false;
    final key = moduleKey.trim().toLowerCase();
    if (key == BusinessSettings.moduleCloudSync && !allowsHybridSync) {
      return false;
    }
    if (isSecondaryLicense) {
      final primary = QulopService.primaryAuthorityNotifier.value;
      if (primary != null) {
        if (!primary.isOperational) return false;
        if (BusinessSettings.commercialFeatureKeys.contains(key) &&
            !primary.activeLicensedFeatures.contains(key)) {
          return false;
        }
      }
    }
    if (isFullFeatured) return true;
    if (!BusinessSettings.commercialFeatureKeys.contains(key)) {
      return true;
    }
    if (licensedFeatures.isEmpty) return false;
    return licensedFeatures.contains(key);
  }
}

class QulopService {
  // Asymmetric ECDSA P-256 (secp256r1) Vendor Public Key ONLY — private signing key lives strictly in tool/
  static const String _vendorPublicKeyXHex =
      '2385997EB792A709328BE2563B62EF2A300B11033E9A4DC8F344746D620B807B';
  static const String _vendorPublicKeyYHex =
      'CCCC0A9B510D8F2AD5BA04229A006299DE3B3FCCCD80ADE89FFFC328504E5E10';
  // Device-trial HMAC key used ONLY for 30-day self-issued TRL trials (cannot unlock non-TRL tiers)
  static const String _localTrialHmacKey = 'SMARTPOS_LOCAL_TRIAL_30D_ONLY_V2';

  static final ECDomainParameters _p256Domain = ECCurve_secp256r1();
  static BigInt? _debugEphemeralTestD;
  static final List<ECPublicKey> _debugTestPublicKeys = [];

  static ECPublicKey get _vendorPublicKey {
    final point = _p256Domain.curve.createPoint(
      BigInt.parse(_vendorPublicKeyXHex, radix: 16),
      BigInt.parse(_vendorPublicKeyYHex, radix: 16),
    );
    return ECPublicKey(point, _p256Domain);
  }

  static BigInt _getOrCreateDebugTestPrivateD() {
    if (kReleaseMode) {
      throw StateError(
        'Commercial license signing requires vendor ECDSA private key outside release app.',
      );
    }
    if (_debugEphemeralTestD != null) return _debugEphemeralTestD!;
    final rng = FortunaRandom();
    final seedRng = Random.secure();
    final seed = Uint8List.fromList(
      List<int>.generate(32, (_) => seedRng.nextInt(256)),
    );
    rng.seed(KeyParameter(seed));
    final gen = ECKeyGenerator()
      ..init(ParametersWithRandom(ECKeyGeneratorParameters(_p256Domain), rng));
    final pair = gen.generateKeyPair();
    final priv = pair.privateKey;
    final pub = pair.publicKey;
    _debugEphemeralTestD = priv.d!;
    _debugTestPublicKeys.add(pub);
    return _debugEphemeralTestD!;
  }

  static String _signEcdsaP256(String canonicalInput, BigInt privD) {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64));
    signer.init(true,
        PrivateKeyParameter<ECPrivateKey>(ECPrivateKey(privD, _p256Domain)));
    final sig = signer.generateSignature(
        Uint8List.fromList(utf8.encode(canonicalInput))) as ECSignature;
    final rHex = sig.r.toRadixString(16).padLeft(64, '0').toUpperCase();
    final sHex = sig.s.toRadixString(16).padLeft(64, '0').toUpperCase();
    return '${rHex}_$sHex';
  }

  static bool _verifyEcdsaP256(String canonicalInput, String sigToken) {
    final parts = sigToken.split('_');
    if (parts.length != 2) return false;
    final r = BigInt.tryParse(parts[0], radix: 16);
    final s = BigInt.tryParse(parts[1], radix: 16);
    if (r == null || s == null || r <= BigInt.zero || s <= BigInt.zero) {
      return false;
    }
    final msgBytes = Uint8List.fromList(utf8.encode(canonicalInput));
    final ecSig = ECSignature(r, s);
    final candidates = <ECPublicKey>[
      _vendorPublicKey,
      if (!kReleaseMode) ..._debugTestPublicKeys,
    ];
    for (final pub in candidates) {
      final verifier = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64));
      verifier.init(false, PublicKeyParameter<ECPublicKey>(pub));
      if (verifier.verifySignature(msgBytes, ecSig)) {
        return true;
      }
    }
    return false;
  }

  /// Reactive Qulop notifier for real-time app lockout & banners
  static final ValueNotifier<QulopStatus?> qulopNotifier =
      ValueNotifier<QulopStatus?>(null);

  /// Live Primary LAN Server license entitlement state (used on Secondary terminals).
  static final ValueNotifier<PrimaryServerLicenseState?>
      primaryAuthorityNotifier =
      ValueNotifier<PrimaryServerLicenseState?>(null);

  static final Map<String, Map<String, String>> _remoteLockMap = {};
  static bool _remoteLocksLoaded = false;

  @visibleForTesting
  static String? lockStoragePathOverride;

  @visibleForTesting
  static void resetRemoteLocksForTest() {
    _remoteLockMap.clear();
    _remoteLocksLoaded = false;
    primaryAuthorityNotifier.value = null;
  }

  static String computeKeyHash(String rawKey) {
    final clean = sanitizeKeyInput(rawKey);
    if (clean.isEmpty) return '';
    return sha256.convert(utf8.encode(clean)).toString().toLowerCase();
  }

  static File? _resolveLockFile() {
    try {
      if (lockStoragePathOverride != null &&
          lockStoragePathOverride!.isNotEmpty) {
        return File(lockStoragePathOverride!);
      }
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final base = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Platform.environment['HOME'];
      if (base == null || base.trim().isEmpty) return null;
      final dir = Directory('$base${Platform.pathSeparator}SmartPOS');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}.qulop_locks.json');
    } catch (_) {
      return null;
    }
  }

  static Map<String, Map<String, String>> _readLockMap() {
    if (_remoteLocksLoaded) return _remoteLockMap;
    _remoteLocksLoaded = true;
    try {
      final f = _resolveLockFile();
      if (f != null && f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync());
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              _remoteLockMap[k.toString()] =
                  v.map((ik, iv) => MapEntry(ik.toString(), iv.toString()));
            }
          });
        }
      }
    } catch (e, st) {
      AppLogger.warning('QulopService',
          'Could not read persisted remote license locks', e, st);
    }
    return _remoteLockMap;
  }

  static void _saveLockMap() {
    try {
      final f = _resolveLockFile();
      if (f != null) {
        if (!f.parent.existsSync()) f.parent.createSync(recursive: true);
        f.writeAsStringSync(jsonEncode(_remoteLockMap), flush: true);
      }
    } catch (e, st) {
      AppLogger.warning(
          'QulopService', 'Could not persist remote license lock state', e, st);
    }
  }

  /// Checks whether [rawKey] or [licenseNumber] has been locally locked due to
  /// vendor revocation or duplicate multi-system detection.
  static Map<String, String>? findLockForLicense({
    required String rawKey,
    String licenseNumber = '',
  }) {
    final locks = _readLockMap();
    final keyHash = computeKeyHash(rawKey);
    if (keyHash.isNotEmpty && locks.containsKey(keyHash)) {
      return locks[keyHash];
    }
    final cleanNo = licenseNumber.trim().toUpperCase();
    if (cleanNo.isNotEmpty && locks.containsKey('NO:$cleanNo')) {
      return locks['NO:$cleanNo'];
    }
    return null;
  }

  /// Persists a remote revocation or duplicate-license lockout and immediately flips
  /// [qulopNotifier] to an invalid lockout status so MainShell locks out at once.
  static Future<void> recordRemoteLockout({
    required String licenseKey,
    String licenseNumber = '',
    required String reason,
    String lockType = 'revoked', // 'revoked' | 'duplicate'
  }) async {
    _readLockMap();
    final keyHash = computeKeyHash(licenseKey);
    final cleanNo = licenseNumber.trim().toUpperCase();
    final entry = <String, String>{
      'lock_type': lockType,
      'license_number': cleanNo,
      'reason': reason,
      'locked_at': DateTime.now().toUtc().toIso8601String(),
    };
    if (keyHash.isNotEmpty) {
      _remoteLockMap[keyHash] = entry;
    }
    if (cleanNo.isNotEmpty) {
      _remoteLockMap['NO:$cleanNo'] = entry;
    }
    _remoteLocksLoaded = true;
    _saveLockMap();

    final prev = qulopNotifier.value;
    qulopNotifier.value = QulopStatus(
      isValid: false,
      tier: QulopTier.invalid,
      tierLabel: lockType == 'duplicate'
          ? 'Duplicate License Locked'
          : 'License Revoked',
      message: reason,
      clientName: prev?.clientName,
      targetMac: prev?.targetMac,
      businessType: prev?.businessType,
      licenseNumber: cleanNo.isNotEmpty ? cleanNo : (prev?.licenseNumber ?? ''),
      systemRole: prev?.systemRole ?? 'primary',
      parentLicenseNumber: prev?.parentLicenseNumber ?? '',
      renewalCount: prev?.renewalCount ?? 0,
    );
    syncLicenseFeatureGate();
  }

  /// Clock provider (overridable in tests for deterministic rollback verification).
  static DateTime Function() nowProvider = DateTime.now;

  static DateTime? _lastSeenAt;
  static bool _lastSeenLoaded = false;

  @visibleForTesting
  static String? lastSeenStoragePathOverride;

  @visibleForTesting
  static void resetClockGuardForTest({DateTime? seedLastSeenAt}) {
    _lastSeenAt = seedLastSeenAt;
    _lastSeenLoaded = seedLastSeenAt != null;
    nowProvider = DateTime.now;
  }

  static File? _resolveLastSeenFile() {
    try {
      if (lastSeenStoragePathOverride != null &&
          lastSeenStoragePathOverride!.isNotEmpty) {
        return File(lastSeenStoragePathOverride!);
      }
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final base = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Platform.environment['HOME'];
      if (base == null || base.trim().isEmpty) return null;
      final dir = Directory('$base${Platform.pathSeparator}SmartPOS');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}.qulop_clock');
    } catch (_) {
      return null;
    }
  }

  static DateTime? _readLastSeenAt() {
    if (_lastSeenLoaded) return _lastSeenAt;
    _lastSeenLoaded = true;
    try {
      final f = _resolveLastSeenFile();
      if (f != null && f.existsSync()) {
        final raw = f.readAsStringSync().trim();
        final parsed = DateTime.tryParse(raw);
        if (parsed != null) {
          _lastSeenAt = parsed;
        }
      }
    } catch (e, st) {
      AppLogger.warning(
          'QulopService', 'Could not read monotonic last_seen_at file', e, st);
    }
    return _lastSeenAt;
  }

  static void _advanceLastSeenAt(DateTime now) {
    final prev = _readLastSeenAt();
    if (prev != null && !now.isAfter(prev)) return;
    _lastSeenAt = now;
    _lastSeenLoaded = true;
    try {
      final f = _resolveLastSeenFile();
      if (f != null) {
        f.writeAsStringSync(now.toUtc().toIso8601String(), flush: true);
      }
    } catch (e, st) {
      AppLogger.warning('QulopService',
          'Could not persist monotonic last_seen_at file', e, st);
    }
  }

  /// Backward compatibility notifier
  static ValueNotifier<QulopStatus?> get licenseNotifier => qulopNotifier;

  static String? _cachedHardwareId;
  static String? _cachedMacAddress;
  static Set<String>? _cachedAllHardwareIds;

  static bool _isDegenerateHex(String hex) {
    return hex.isEmpty ||
        hex.replaceAll('0', '').isEmpty ||
        hex.replaceAll('F', '').isEmpty;
  }

  static String? _formatHwIdFromRaw(String raw, {int minHexLen = 12}) {
    final lower = raw.toLowerCase();
    if (raw.trim().isEmpty || lower.contains('error')) return null;
    final clean = raw.replaceAll(RegExp(r'[^A-Fa-f0-9]'), '').toUpperCase();
    if (clean.length < minHexLen || _isDegenerateHex(clean)) return null;
    return 'HWID-${clean.substring(0, clean.length >= 16 ? 16 : clean.length)}';
  }

  static Future<String?> _readWindowsMotherboardUuid() async {
    // 1a. Fast native WMIC path (~50ms, avoids PowerShell cold-boot latency)
    try {
      final wmic = await Process.run('wmic', ['csproduct', 'get', 'uuid'])
          .timeout(const Duration(seconds: 3));
      if (wmic.exitCode == 0 && wmic.stdout != null) {
        final lines = wmic.stdout
            .toString()
            .split(RegExp(r'[\r\n]+'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && l.toLowerCase() != 'uuid');
        for (final line in lines) {
          final parsed = _formatHwIdFromRaw(line);
          if (parsed != null) return parsed;
        }
      }
    } catch (_) {
      // WMIC is absent on newer Windows 11 builds; fall back to PowerShell CIM.
    }

    // 1b. PowerShell CIM fallback with generous 12s timeout for cold CLR boot
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        '(Get-CimInstance -ClassName Win32_ComputerSystemProduct).UUID'
      ]).timeout(const Duration(seconds: 12));
      if (res.exitCode == 0 && res.stdout != null) {
        return _formatHwIdFromRaw(res.stdout.toString().trim());
      }
    } catch (e, st) {
      AppLogger.warning(
          'QulopService', 'WMI motherboard UUID lookup failed', e, st);
    }
    return null;
  }

  static Future<String?> _readWindowsRegistryMachineGuid() async {
    try {
      final res = await Process.run('reg', [
        'query',
        r'HKLM\SOFTWARE\Microsoft\Cryptography',
        '/v',
        'MachineGuid',
      ]).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0 && res.stdout != null) {
        final match = RegExp(r'MachineGuid\s+REG_SZ\s+([A-Za-z0-9-]+)',
                caseSensitive: false)
            .firstMatch(res.stdout.toString());
        if (match != null) {
          return _formatHwIdFromRaw(match.group(1)!);
        }
      }
    } catch (e, st) {
      AppLogger.warning(
          'QulopService', 'Registry MachineGuid lookup failed', e, st);
    }
    return null;
  }

  static Future<String?> _readWindowsFixedDiskSerial() async {
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        r"(Get-CimInstance -ClassName Win32_DiskDrive | Where-Object { $_.MediaType -match 'Fixed' } | Select-Object -First 1).SerialNumber"
      ]).timeout(const Duration(seconds: 12));
      if (res.exitCode == 0 && res.stdout != null) {
        final fixed =
            _formatHwIdFromRaw(res.stdout.toString().trim(), minHexLen: 6);
        if (fixed != null) return fixed;
      }
    } catch (e, st) {
      AppLogger.warning('QulopService', 'WMI disk serial lookup failed', e, st);
    }
    return null;
  }

  /// Collects all normalized local hardware identifiers (`HWID...` & hex MACs)
  /// so transient timeouts or OS upgrades do not break keys locked to this PC.
  static Future<Set<String>> _getAllLocalHardwareSignatures() async {
    if (_cachedAllHardwareIds != null) return _cachedAllHardwareIds!;
    final signatures = <String>{};
    final mac = await getDeviceMacAddress();
    final cleanMac = normalizeMac(mac);
    if (cleanMac.isNotEmpty) {
      signatures.add(cleanMac);
      signatures.add('HWID$cleanMac');
    }
    if (Platform.isWindows) {
      final results = await Future.wait<String?>([
        _readWindowsMotherboardUuid(),
        _readWindowsRegistryMachineGuid(),
        _readWindowsFixedDiskSerial(),
      ]);
      for (final r in results) {
        if (r != null && r.isNotEmpty) {
          signatures.add(normalizeMac(r));
          signatures.add(_legacyHexNormalize(r));
        }
      }
    }
    _cachedAllHardwareIds = Set<String>.unmodifiable(signatures);
    return _cachedAllHardwareIds!;
  }

  /// Detects the physical Hardware ID (Motherboard UUID -> Registry MachineGuid -> Fixed Disk -> MAC).
  static Future<String> getHardwareId() async {
    if (_cachedHardwareId != null) return _cachedHardwareId!;
    try {
      if (Platform.isWindows) {
        // 1. Primary: Motherboard UUID (fast WMIC -> 12s PowerShell CIM)
        final uuidHw = await _readWindowsMotherboardUuid();
        if (uuidHw != null) {
          _cachedHardwareId = uuidHw;
          return _cachedHardwareId!;
        }

        // 2. Deterministic ~10ms Windows Registry MachineGuid (immune to USB/NIC changes)
        final regHw = await _readWindowsRegistryMachineGuid();
        if (regHw != null) {
          _cachedHardwareId = regHw;
          return _cachedHardwareId!;
        }

        // 3. Fixed Disk Drive Serial fallback
        final diskHw = await _readWindowsFixedDiskSerial();
        if (diskHw != null) {
          _cachedHardwareId = diskHw;
          return _cachedHardwareId!;
        }
      }
    } catch (e, st) {
      AppLogger.warning('QulopService',
          'Hardware ID detection failed, falling back to MAC', e, st);
    }

    // 4. Fallback to physical MAC address
    final mac = await getDeviceMacAddress();
    final clean = normalizeMac(mac);
    _cachedHardwareId = 'HWID-$clean';
    return _cachedHardwareId!;
  }

  /// Detects the physical MAC address of the running host machine
  static Future<String> getDeviceMacAddress() async {
    if (_cachedMacAddress != null) return _cachedMacAddress!;
    try {
      if (Platform.isWindows) {
        final result = await Process.run('getmac', ['/fo', 'csv', '/nh'])
            .timeout(const Duration(seconds: 4));
        if (result.exitCode == 0 && result.stdout != null) {
          final lines = result.stdout.toString().split('\n');
          for (var line in lines) {
            line = line.trim();
            if (line.isEmpty) continue;
            final parts = line.split(',');
            if (parts.isNotEmpty) {
              final rawMac = parts[0].replaceAll('"', '').trim();
              final macPattern =
                  RegExp(r'^([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})$');
              if (macPattern.hasMatch(rawMac) &&
                  !line.toLowerCase().contains('disconnected')) {
                _cachedMacAddress = rawMac.toUpperCase();
                return _cachedMacAddress!;
              }
            }
          }
          for (var line in lines) {
            final parts = line.split(',');
            if (parts.isNotEmpty) {
              final rawMac = parts[0].replaceAll('"', '').trim();
              final macPattern =
                  RegExp(r'^([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})$');
              if (macPattern.hasMatch(rawMac)) {
                _cachedMacAddress = rawMac.toUpperCase();
                return _cachedMacAddress!;
              }
            }
          }
        }
      }
    } catch (e, st) {
      AppLogger.warning('QulopService',
          'MAC address detection failed, using fallback identifier', e, st);
    }

    _cachedMacAddress = 'C8-3A-35-1C-4B-40';
    return _cachedMacAddress!;
  }

  /// Normalizes MAC address, Hardware ID (`HWID-...`), or wildcard (`ANY`/`WILDCARD`) string
  static String normalizeMac(String mac) {
    final upper = mac.trim().toUpperCase();
    if (upper == 'ANY' || upper == 'WILDCARD') {
      return upper;
    }
    if (upper.startsWith('HWID')) {
      final suffix = upper.substring(4).replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
      return 'HWID$suffix';
    }
    return upper.replaceAll(RegExp(r'[^A-Fa-f0-9]'), '');
  }

  static String _legacyHexNormalize(String value) {
    return value.replaceAll(RegExp(r'[^A-Fa-f0-9]'), '').toUpperCase();
  }

  /// Removes WhatsApp markdown backticks and accidental whitespace/newlines from pasted keys.
  static String sanitizeKeyInput(String rawKey) {
    return rawKey.replaceAll('`', '').replaceAll(RegExp(r'\s+'), '').trim();
  }

  /// Supported deployment/access license modes
  static const List<String> supportedAccessModes = [
    'offline',
    'hybrid',
    'online',
  ];

  static String normalizeAccessMode(String? raw) {
    final val = (raw ?? '').trim().toLowerCase();
    if (val == 'hybrid' || val == 'online' || val == 'offline') {
      return val;
    }
    return 'offline';
  }

  static String getAccessModeLabel(String mode) {
    switch (normalizeAccessMode(mode)) {
      case 'hybrid':
        return 'Hybrid (Desktop + Mobile Cloud Sync)';
      case 'online':
        return 'Full Online (Cloud API Mode)';
      case 'offline':
      default:
        return 'Offline Desktop Only';
    }
  }

  /// Commercial Package Tiers for monetized feature gating
  static const String pkgStarter = 'starter';
  static const String pkgStandard = 'standard';
  static const String pkgPro = 'pro';
  static const String pkgEnterprise = 'enterprise';
  static const String pkgCustom = 'custom';

  static String getPackageTierLabel(String pkg) {
    switch (pkg.trim().toLowerCase()) {
      case pkgStarter:
        return 'Starter (Core Counter POS)';
      case pkgStandard:
        return 'Standard Store';
      case pkgPro:
        return 'Pro Business';
      case pkgCustom:
        return 'Custom Package';
      case pkgEnterprise:
      default:
        return 'Enterprise (Full Featured)';
    }
  }

  /// Default commercial feature modules included in each package tier.
  static List<String> featuresForPackageTier(String pkg) {
    switch (pkg.trim().toLowerCase()) {
      case pkgStarter:
        return [
          BusinessSettings.moduleExpenses,
          BusinessSettings.moduleReturns,
          BusinessSettings.modulePrintLabels,
        ];
      case pkgStandard:
        return [
          BusinessSettings.moduleExpenses,
          BusinessSettings.moduleReturns,
          BusinessSettings.modulePrintLabels,
          BusinessSettings.moduleWholesaleTools,
          BusinessSettings.moduleVariations,
          BusinessSettings.moduleStockTransfers,
          BusinessSettings.moduleStockAudit,
          BusinessSettings.moduleFiscalClosing,
          BusinessSettings.moduleReporting,
          BusinessSettings.moduleLanMultiPc,
        ];
      case pkgPro:
        return [
          BusinessSettings.moduleExpenses,
          BusinessSettings.moduleReturns,
          BusinessSettings.modulePrintLabels,
          BusinessSettings.moduleWholesaleTools,
          BusinessSettings.moduleVariations,
          BusinessSettings.moduleStockTransfers,
          BusinessSettings.moduleStockAudit,
          BusinessSettings.moduleFiscalClosing,
          BusinessSettings.moduleReporting,
          BusinessSettings.moduleLanMultiPc,
          BusinessSettings.moduleMessaging,
          BusinessSettings.moduleAccountingCrm,
          BusinessSettings.moduleMultiCurrency,
          BusinessSettings.moduleMultiLanguage,
          BusinessSettings.moduleFiscalTax,
          BusinessSettings.moduleCloudBackup,
        ];
      case pkgEnterprise:
      default:
        return const ['*'];
    }
  }

  /// Ensures [BusinessSettings.isModuleEnabled] and language rules check active license entitlements live.
  /// Fails closed when no verified license/trial status has been established.
  static void syncLicenseFeatureGate() {
    BusinessSettings.licenseFeatureGate = (moduleKey) {
      final status = qulopNotifier.value;
      if (status == null) return false;
      return status.isFeatureLicensed(moduleKey);
    };
    BusinessSettings.licenseAllowsMultiLanguageProvider = () {
      final status = qulopNotifier.value;
      if (status == null) return true;
      return status.allowsMultiLanguage;
    };
    BusinessSettings.licensedPrimaryLanguageProvider = () {
      final status = qulopNotifier.value;
      return status?.lockedPrimaryLanguage;
    };
  }

  /// Enforces all license restrictions onto [settings], turning off unpaid modules,
  /// multi-currency, hybrid cloud sync, fiscal tax, and locking primary language if
  /// multi-language is disabled by the license.
  /// When [previousStatus] or [unlockNewlyLicensedFeatures] is provided during a
  /// license upgrade/renewal, newly entitled modules and controls are enabled automatically.
  static BusinessSettings applyLicenseToSettings(
    BusinessSettings settings,
    QulopStatus status, {
    QulopStatus? previousStatus,
    bool unlockNewlyLicensedFeatures = false,
  }) {
    if (!status.isValid) return settings;

    final filteredModules = Set<String>.from(settings.activeModules);
    if (!status.isFullFeatured) {
      filteredModules.removeWhere(
        (m) =>
            BusinessSettings.commercialFeatureKeys.contains(m) &&
            !status.isFeatureLicensed(m),
      );
    }
    if (!status.allowsHybridSync) {
      filteredModules.remove(BusinessSettings.moduleCloudSync);
    }

    if (unlockNewlyLicensedFeatures || previousStatus != null) {
      final candidateFeatures = status.isFullFeatured
          ? BusinessSettings.commercialFeatureKeys
          : status.licensedFeatures;
      for (final feat in candidateFeatures) {
        final key = feat.trim().toLowerCase();
        if (!BusinessSettings.commercialFeatureKeys.contains(key)) continue;
        if (!status.isFeatureLicensed(key)) continue;
        if (settings.isConfigured &&
            settings.isModuleDisabledAtInstallation(key)) {
          continue;
        }
        final isNewlyGranted = unlockNewlyLicensedFeatures ||
            (previousStatus != null &&
                (!previousStatus.isValid ||
                    !previousStatus.isFeatureLicensed(key)));
        if (isNewlyGranted) {
          filteredModules.add(key);
        }
      }
    }

    final primaryAuth =
        status.isSecondaryLicense ? primaryAuthorityNotifier.value : null;
    if (primaryAuth != null && primaryAuth.isOperational) {
      filteredModules.removeWhere(
        (m) =>
            BusinessSettings.commercialFeatureKeys.contains(m) &&
            !primaryAuth.activeLicensedFeatures.contains(m),
      );
    }

    final allowCurrency =
        status.isFeatureLicensed(BusinessSettings.moduleMultiCurrency);
    final allowTax = status.isFeatureLicensed(BusinessSettings.moduleFiscalTax);
    final allowHybrid = status.allowsHybridSync &&
        status.isFeatureLicensed(BusinessSettings.moduleCloudSync);
    final allowLan =
        status.isFeatureLicensed(BusinessSettings.moduleLanMultiPc);
    final allowMultiLang = status.allowsMultiLanguage;

    final wasCurrencyAllowed = previousStatus != null &&
        previousStatus.isValid &&
        previousStatus.isFeatureLicensed(BusinessSettings.moduleMultiCurrency);
    final nextMultiCurrency = allowCurrency
        ? ((primaryAuth != null &&
                primaryAuth.isOperational &&
                !primaryAuth.multiCurrencyEnabled)
            ? false
            : (((previousStatus != null && !wasCurrencyAllowed) ||
                    unlockNewlyLicensedFeatures)
                ? true
                : settings.multiCurrencyEnabled))
        : false;

    final wasTaxAllowed = previousStatus != null &&
        previousStatus.isValid &&
        previousStatus.isFeatureLicensed(BusinessSettings.moduleFiscalTax);
    final nextEnableTax = allowTax
        ? ((primaryAuth != null &&
                primaryAuth.isOperational &&
                !primaryAuth.enableTax)
            ? false
            : (((previousStatus != null && !wasTaxAllowed) ||
                    unlockNewlyLicensedFeatures)
                ? true
                : settings.enableTax))
        : false;

    String nextDeploymentMode = settings.deploymentMode;
    if (status.isSecondaryLicense) {
      nextDeploymentMode = 'lan_secondary';
    } else {
      if (!allowHybrid && nextDeploymentMode == 'cloud_hybrid') {
        nextDeploymentMode = 'offline_server';
      }
      if (!allowLan && nextDeploymentMode == 'lan_secondary') {
        nextDeploymentMode = 'offline_server';
      }
    }

    final nextSyncMode = allowHybrid
        ? (status.allowsOnlineApi &&
                (nextDeploymentMode == 'cloud_hybrid' ||
                    settings.syncMode == 'online')
            ? 'online'
            : (nextDeploymentMode == 'cloud_hybrid' ||
                    settings.syncMode == 'hybrid' ||
                    settings.syncMode == 'online'
                ? 'hybrid'
                : settings.syncMode))
        : 'offline';

    final nextPrimaryLang = !allowMultiLang
        ? (status.lockedPrimaryLanguage ??
            (settings.primaryLanguage.trim().isNotEmpty
                ? settings.primaryLanguage.trim().toLowerCase()
                : 'en'))
        : (settings.primaryLanguage.trim().isNotEmpty
            ? settings.primaryLanguage.trim().toLowerCase()
            : 'en');
    final nextTotalWordsLang =
        !allowMultiLang ? nextPrimaryLang : settings.totalInWordsLanguage;
    final nextEnableSecondary = (!allowMultiLang || nextPrimaryLang != 'en')
        ? false
        : settings.enableSecondaryLanguage;

    return settings.copyWith(
      enabledModules: settings.isConfigured
          ? settings.enforceSingleBusinessModules(filteredModules.join(','))
          : filteredModules.join(','),
      multiCurrencyEnabled: nextMultiCurrency,
      enableTax: nextEnableTax,
      defaultTaxRate: allowTax ? settings.defaultTaxRate : 0.0,
      showTaxBreakdownOnReceipt:
          allowTax ? settings.showTaxBreakdownOnReceipt : false,
      taxInclusivePricing: allowTax ? settings.taxInclusivePricing : false,
      fiscalComplianceMode: allowTax ? settings.fiscalComplianceMode : 'none',
      deploymentMode: nextDeploymentMode,
      syncMode: nextSyncMode,
      primaryLanguage: nextPrimaryLang,
      totalInWordsLanguage: nextTotalWordsLang,
      enableSecondaryLanguage: nextEnableSecondary,
    );
  }

  /// Map 3-letter tier code to human-readable label
  static String getTierLabel(String code) {
    switch (code.toUpperCase()) {
      case 'TRL':
        return '30-Day Free Trial';
      case 'QTR':
        return 'Quarterly (3 Months)';
      case 'HLF':
        return 'Half-Yearly (6 Months)';
      case 'YRL':
        return 'Yearly (12 Months)';
      case 'CST':
        return 'Custom Date Subscription';
      case 'LFT':
        return 'Lifetime Perpetual';
      default:
        return 'Standard Plan';
    }
  }

  /// Vendor Suite: Generates a cryptographically signed Qulop key
  static String generatePurchaseKey({
    required String clientName,
    required String macAddress,
    required String tierCode, // TRL, QTR, HLF, YRL, CST, LFT
    String businessType = '',
    String licenseNumber = '',
    String systemRole = 'primary', // 'primary' | 'secondary'
    String parentLicenseNumber = '',
    int renewalNumber = 0,
    String accessMode = 'offline', // 'offline', 'hybrid', 'online'
    String packageTier = pkgEnterprise,
    List<String> enabledFeatures = const ['*'],
    String primaryLanguage = '',
    bool allowUpdates = true,
    DateTime? expiryDate,
    DateTime? customExpiryDate,
    int? customDays,
    DateTime? issueDate,
    String? ecdsaPrivateKeyDHex,
  }) {
    issueDate ??= DateTime.now();
    final cleanMac = normalizeMac(macAddress);
    final normalizedMode = normalizeAccessMode(accessMode);
    final normalizedRole = systemRole.trim().toLowerCase() == 'secondary'
        ? 'secondary'
        : 'primary';
    final cleanLicenseNo = licenseNumber.trim().toUpperCase();
    final cleanParentLicenseNo = parentLicenseNumber.trim().toUpperCase();
    final normalizedPkg = packageTier.trim().toLowerCase().isEmpty
        ? pkgEnterprise
        : packageTier.trim().toLowerCase();
    final cleanFeatures = enabledFeatures
        .map((f) => f.trim().toLowerCase())
        .where((f) => f.isNotEmpty)
        .toSet()
        .toList();
    final cleanLang = primaryLanguage.trim().toLowerCase();
    final isFull = normalizedPkg == pkgEnterprise &&
        (cleanFeatures.isEmpty || cleanFeatures.contains('*'));

    DateTime finalExpiry;
    if (tierCode.toUpperCase() == 'LFT') {
      finalExpiry = DateTime(9999, 12, 31);
    } else if (customExpiryDate != null) {
      finalExpiry = customExpiryDate;
    } else if (expiryDate != null) {
      finalExpiry = expiryDate;
    } else if (customDays != null) {
      finalExpiry = issueDate.add(Duration(days: customDays));
    } else {
      switch (tierCode.toUpperCase()) {
        case 'TRL':
          finalExpiry = issueDate.add(const Duration(days: 30));
          break;
        case 'QTR':
          finalExpiry = issueDate.add(const Duration(days: 90));
          break;
        case 'HLF':
          finalExpiry = issueDate.add(const Duration(days: 180));
          break;
        case 'YRL':
          finalExpiry = issueDate.add(const Duration(days: 365));
          break;
        default:
          finalExpiry = issueDate.add(const Duration(days: 365));
      }
    }

    final payload = <String, dynamic>{
      'c': clientName.trim(),
      'm': cleanMac,
      't': tierCode.toUpperCase(),
      'i': issueDate.toIso8601String().split('T').first,
      'e': tierCode.toUpperCase() == 'LFT'
          ? '9999-12-31'
          : finalExpiry.toIso8601String().split('T').first,
      if (businessType.trim().isNotEmpty) 'b': businessType.trim(),
      if (cleanLicenseNo.isNotEmpty) 'id': cleanLicenseNo,
      if (normalizedRole == 'secondary') 'r': 'secondary',
      if (cleanParentLicenseNo.isNotEmpty) 'pr': cleanParentLicenseNo,
      if (renewalNumber > 0) 'rn': renewalNumber,
      if (normalizedMode != 'offline') 's': normalizedMode,
      if (!isFull) 'p': normalizedPkg,
      if (!isFull) 'f': cleanFeatures,
      if (cleanLang.isNotEmpty) 'l': cleanLang,
      if (!allowUpdates) 'u': 0,
    };

    final payloadJson = jsonEncode(payload);
    final payloadBase64 = base64Url.encode(utf8.encode(payloadJson));
    final normalizedTier = tierCode.toUpperCase();
    final canonicalInput = '$normalizedTier:$payloadBase64';

    if (ecdsaPrivateKeyDHex != null && ecdsaPrivateKeyDHex.trim().isNotEmpty) {
      final privD = BigInt.parse(ecdsaPrivateKeyDHex.trim(), radix: 16);
      final sig = _signEcdsaP256(canonicalInput, privD);
      return 'QULOP-$normalizedTier-$sig-$payloadBase64';
    }

    if (normalizedTier == 'TRL') {
      // Self-issued 30-day device trial (cannot be elevated to non-TRL or >31 days)
      final hmac = Hmac(sha256, utf8.encode(_localTrialHmacKey));
      final digest = hmac.convert(utf8.encode(canonicalInput));
      final signatureHex = digest.toString().substring(0, 16).toUpperCase();
      return 'QULOP-TRL-$signatureHex-$payloadBase64';
    }

    // Commercial tiers require ECDSA P-256 private key (in debug/test only, uses ephemeral in-memory test keypair)
    final privD = _getOrCreateDebugTestPrivateD();
    final sig = _signEcdsaP256(canonicalInput, privD);
    return 'QULOP-$normalizedTier-$sig-$payloadBase64';
  }

  /// Generates a key bound directly to the hardware ID
  static String generateHardwareBoundKey({
    required String clientName,
    required String hardwareId,
    required String tierCode,
    String businessType = '',
    String licenseNumber = '',
    String systemRole = 'primary',
    String parentLicenseNumber = '',
    int renewalNumber = 0,
    String accessMode = 'offline',
    String packageTier = pkgEnterprise,
    List<String> enabledFeatures = const ['*'],
    String primaryLanguage = '',
    bool allowUpdates = true,
    DateTime? expiryDate,
    DateTime? customExpiryDate,
    int? customDays,
    DateTime? issueDate,
    String? ecdsaPrivateKeyDHex,
  }) {
    return generatePurchaseKey(
      clientName: clientName,
      macAddress: hardwareId,
      tierCode: tierCode,
      businessType: businessType,
      licenseNumber: licenseNumber,
      systemRole: systemRole,
      parentLicenseNumber: parentLicenseNumber,
      renewalNumber: renewalNumber,
      accessMode: accessMode,
      packageTier: packageTier,
      enabledFeatures: enabledFeatures,
      primaryLanguage: primaryLanguage,
      allowUpdates: allowUpdates,
      expiryDate: expiryDate,
      customExpiryDate: customExpiryDate,
      customDays: customDays,
      issueDate: issueDate,
      ecdsaPrivateKeyDHex: ecdsaPrivateKeyDHex,
    );
  }

  /// Validates a Qulop key against the current host machine MAC/HWID and expiration.
  /// Pass [ignoreHardwareCheck] = true when inspecting key metadata on a vendor PC.
  static Future<QulopStatus> verifyQulopKey(
    String rawKey, {
    String? hostMacOverride,
    bool ignoreHardwareCheck = false,
  }) async {
    final key = sanitizeKeyInput(rawKey);
    if (key.isEmpty) {
      return const QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Invalid',
        message: 'License key cannot be empty.',
      );
    }

    // Support QULOP-, SPOS-, and legacy prefixes
    final isQulop = key.startsWith('QULOP-');
    final isLegacySPOS = key.startsWith('SPOS-');
    final isLegacyNEX = key.startsWith('NEXPOS-');

    if (!isQulop && !isLegacySPOS && !isLegacyNEX) {
      return const QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Invalid Key',
        message: 'Invalid key prefix. Valid key must start with QULOP-.',
      );
    }

    final parts = key.split('-');
    if (parts.length < 4) {
      return const QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Corrupted Key',
        message: 'Key structure is malformed or corrupted.',
      );
    }

    final tierCode = parts[1].toUpperCase();
    final signature = parts[2].toUpperCase();
    final payloadBase64 = parts.sublist(3).join('-');
    final canonicalInput = '$tierCode:$payloadBase64';

    // 1. Asymmetric ECDSA P-256 verification (supports all tiers using embedded public key ONLY)
    bool validSignature = _verifyEcdsaP256(canonicalInput, signature);

    // 2. Self-issued local 30-day TRL trial HMAC verification (strictly capped to tierCode == 'TRL')
    bool usedLocalTrialSig = false;
    if (!validSignature && tierCode == 'TRL' && signature.length == 16) {
      final hmac = Hmac(sha256, utf8.encode(_localTrialHmacKey));
      final expected = hmac
          .convert(utf8.encode(canonicalInput))
          .toString()
          .substring(0, 16)
          .toUpperCase();
      if (signature == expected) {
        validSignature = true;
        usedLocalTrialSig = true;
      }
    }

    if (!validSignature) {
      return const QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Forgery Detected',
        message: 'Cryptographic signature is invalid. Key has been altered.',
      );
    }

    // Decode payload
    Map<String, dynamic> data;
    try {
      final jsonStr =
          utf8.decode(base64Url.decode(base64Url.normalize(payloadBase64)));
      data = jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (e, st) {
      AppLogger.warning(
          'QulopService', 'Failed decoding license payload', e, st);
      return const QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Corrupted Payload',
        message: 'Unable to decode security payload.',
      );
    }

    // Enforce signed tier binding so swapping TRL -> LFT in the key prefix is always caught as forgery
    final signedTier = (data['t'] as String? ?? '').trim().toUpperCase();
    if (signedTier.isEmpty || signedTier != tierCode) {
      return const QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Forgery Detected',
        message:
            'License tier prefix does not match signed payload. Key has been altered.',
      );
    }

    if (usedLocalTrialSig) {
      final iDt = DateTime.tryParse(data['i'] as String? ?? '');
      final eDt = DateTime.tryParse(data['e'] as String? ?? '');
      if (iDt == null || eDt == null || eDt.difference(iDt).inDays > 31) {
        return const QulopStatus(
          isValid: false,
          tier: QulopTier.invalid,
          tierLabel: 'Forgery Detected',
          message: 'Trial license duration exceeds allowed 30-day limit.',
        );
      }
    }

    final clientName = data['c'] as String? ?? 'Valued Client';
    final targetMac = (data['m'] as String? ?? '').trim().toUpperCase();
    final expiryStr = data['e'] as String? ?? '';
    final issueStr = data['i'] as String? ?? '';
    final businessType = (data['b'] as String?)?.trim();
    final licenseNumber = (data['id'] as String? ?? '').trim().toUpperCase();
    final systemRole =
        (data['r'] as String?)?.trim().toLowerCase() == 'secondary'
            ? 'secondary'
            : 'primary';
    final parentLicenseNumber =
        (data['pr'] as String? ?? '').trim().toUpperCase();
    final renewalCount = (data['rn'] as num?)?.toInt() ?? 0;

    if (!ignoreHardwareCheck) {
      final remoteLock = findLockForLicense(
        rawKey: key,
        licenseNumber: licenseNumber,
      );
      if (remoteLock != null) {
        final lockType = remoteLock['lock_type'] ?? 'revoked';
        final reason = remoteLock['reason']?.trim().isNotEmpty == true
            ? remoteLock['reason']!
            : (lockType == 'duplicate'
                ? 'This license was locked due to duplicate installation on multiple systems.'
                : 'This software license has been revoked by the vendor.');
        return QulopStatus(
          isValid: false,
          tier: QulopTier.invalid,
          tierLabel: lockType == 'duplicate'
              ? 'Duplicate License Locked'
              : 'License Revoked',
          message: reason,
          clientName: clientName,
          targetMac: targetMac,
          businessType: businessType,
          licenseNumber: licenseNumber,
          systemRole: systemRole,
          parentLicenseNumber: parentLicenseNumber,
          renewalCount: renewalCount,
        );
      }
    }

    final accessMode = normalizeAccessMode(data['s'] as String?);
    final packageTier =
        (data['p'] as String?)?.trim().toLowerCase() ?? pkgEnterprise;
    final rawFeatures = data['f'];
    final Set<String> licensedFeatures;
    if (rawFeatures is List) {
      licensedFeatures = rawFeatures
          .map((e) => e.toString().trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toSet();
    } else if (packageTier == pkgEnterprise) {
      licensedFeatures = const {'*'};
    } else {
      licensedFeatures = featuresForPackageTier(packageTier)
          .map((e) => e.toLowerCase())
          .toSet();
    }
    final rawPrimaryLang = (data['l'] as String?)?.trim().toLowerCase();
    final licensedPrimaryLanguage =
        (rawPrimaryLang != null && rawPrimaryLang.isNotEmpty)
            ? rawPrimaryLang
            : null;
    final allowUpdates = data['u'] != 0 && data['u'] != false;

    // Hardware Lock Check
    final isWildcard = targetMac == 'WILDCARD' || targetMac == 'ANY';
    final cleanTarget = normalizeMac(targetMac);

    if (!ignoreHardwareCheck) {
      final currentMac = hostMacOverride != null
          ? normalizeMac(hostMacOverride)
          : normalizeMac(await getDeviceMacAddress());
      final currentHwId =
          hostMacOverride != null ? '' : normalizeMac(await getHardwareId());

      // Accept legacy keys where 'HWID-' had non-hex letters stripped to 'D...'
      final legacyTargetHex = _legacyHexNormalize(targetMac);
      final legacyHwHex =
          currentHwId.isNotEmpty ? _legacyHexNormalize(currentHwId) : '';

      bool isMatched = isWildcard ||
          (cleanTarget.isNotEmpty &&
              (cleanTarget == currentMac ||
                  (currentHwId.isNotEmpty &&
                      (cleanTarget == currentHwId ||
                          (legacyTargetHex.isNotEmpty &&
                              legacyTargetHex == legacyHwHex)))));

      if (!isMatched && hostMacOverride == null && cleanTarget.isNotEmpty) {
        final localSigs = await _getAllLocalHardwareSignatures();
        isMatched = localSigs.contains(cleanTarget) ||
            (legacyTargetHex.isNotEmpty && localSigs.contains(legacyTargetHex));
      }

      if (!isMatched) {
        final machineSummary = currentHwId.isNotEmpty
            ? '$currentHwId / MAC $currentMac'
            : currentMac;
        return QulopStatus(
          isValid: false,
          tier: QulopTier.invalid,
          tierLabel: 'Hardware Mismatch',
          message:
              'This key is locked to machine ($targetMac). Current machine is ($machineSummary).',
          clientName: clientName,
          targetMac: targetMac,
        );
      }
    }

    DateTime? expiryDate;
    if (tierCode == 'LFT') {
      expiryDate = DateTime(9999, 12, 31);
    } else {
      try {
        expiryDate = DateTime.parse(expiryStr);
      } catch (e, st) {
        AppLogger.warning(
            'QulopService', 'Invalid license expiry date "$expiryStr"', e, st);
        expiryDate = null;
      }
      if (expiryDate == null) {
        return QulopStatus(
          isValid: false,
          tier: QulopTier.invalid,
          tierLabel: 'Corrupted Key',
          message: 'License expiration date "$expiryStr" is invalid.',
          clientName: clientName,
          targetMac: targetMac,
        );
      }
    }

    final now = nowProvider();
    final today = DateTime(now.year, now.month, now.day);

    // Anti-Clock Rollback: Check against monotonic last_seen_at watermark and license issue date
    final lastSeen = _readLastSeenAt();
    if (lastSeen != null &&
        detectClockRollback(now, lastKnownActiveDate: lastSeen)) {
      return QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Clock Rollback Detected',
        message:
            'System clock has been set backward earlier than last recorded activity (${lastSeen.toIso8601String().split('T').first}). Please correct your system clock.',
        clientName: clientName,
        targetMac: targetMac,
        issueDate: DateTime.tryParse(issueStr),
      );
    }
    final issueDate = DateTime.tryParse(issueStr);
    if (issueDate != null &&
        detectClockRollback(now, lastKnownActiveDate: issueDate)) {
      return QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Clock Rollback Detected',
        message:
            'System clock has been set backward earlier than license issue date (${issueDate.toIso8601String().split('T').first}). Please correct your system clock.',
        clientName: clientName,
        targetMac: targetMac,
        issueDate: issueDate,
      );
    }

    if (expiryDate.isBefore(today)) {
      return QulopStatus(
        isValid: false,
        tier: QulopTier.expired,
        tierLabel: '${getTierLabel(tierCode)} (Expired)',
        message:
            'Your software subscription expired on ${expiryDate.toIso8601String().split('T').first}. Please renew.',
        clientName: clientName,
        targetMac: targetMac,
        expiryDate: expiryDate,
        remainingDays: 0,
      );
    }

    final remaining = expiryDate.difference(today).inDays;
    final isNearExpiry = remaining <= 7 && tierCode != 'LFT';

    QulopTier qulopTier;
    switch (tierCode) {
      case 'TRL':
        qulopTier = QulopTier.trial;
        break;
      case 'QTR':
        qulopTier = QulopTier.quarterly;
        break;
      case 'HLF':
        qulopTier = QulopTier.halfYearly;
        break;
      case 'YRL':
        qulopTier = QulopTier.yearly;
        break;
      case 'CST':
        qulopTier = QulopTier.custom;
        break;
      case 'LFT':
        qulopTier = QulopTier.lifetime;
        break;
      default:
        qulopTier = QulopTier.yearly;
    }

    _advanceLastSeenAt(now);
    return QulopStatus(
      isValid: true,
      tier: qulopTier,
      tierLabel: getTierLabel(tierCode),
      message: 'Active & Verified',
      clientName: clientName,
      targetMac: targetMac,
      businessType: businessType,
      licenseNumber: licenseNumber,
      systemRole: systemRole,
      parentLicenseNumber: parentLicenseNumber,
      renewalCount: renewalCount,
      accessMode: accessMode,
      packageTier: packageTier,
      licensedFeatures: licensedFeatures,
      licensedPrimaryLanguage: licensedPrimaryLanguage,
      allowUpdates: allowUpdates,
      issueDate: DateTime.tryParse(issueStr),
      expiryDate: expiryDate,
      remainingDays: remaining,
      isNearExpiry: isNearExpiry,
    );
  }

  /// Evaluates current business settings against Qulop rules
  static Future<QulopStatus> checkCurrentQulop(
      BusinessSettings settings) async {
    syncLicenseFeatureGate();
    final currentMac = await getDeviceMacAddress();

    // 1. Check if user already installed a paid/custom Qulop key
    if (settings.purchaseKey.trim().isNotEmpty) {
      final verification = await verifyQulopKey(settings.purchaseKey);
      qulopNotifier.value = verification;
      return verification;
    }

    // 2. Default: Evaluate 30-Day Free Trial
    DateTime trialStart;
    if (settings.trialStartDate.trim().isNotEmpty) {
      try {
        trialStart = DateTime.parse(settings.trialStartDate);
      } catch (e, st) {
        AppLogger.warning(
            'QulopService',
            'Invalid trialStartDate "${settings.trialStartDate}", using now',
            e,
            st);
        trialStart = DateTime.now();
      }
    } else {
      trialStart = DateTime.now();
    }

    // Anti-Clock Rollback: Check against both monotonic last_seen_at and trialStartDate
    final now = nowProvider();
    final lastSeen = _readLastSeenAt();
    if (lastSeen != null &&
        detectClockRollback(now, lastKnownActiveDate: lastSeen)) {
      final status = QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Clock Rollback Detected',
        message:
            'System clock has been set backward earlier than last recorded activity. Please correct your system clock to continue.',
        clientName: settings.businessName,
        targetMac: currentMac,
        issueDate: trialStart,
      );
      qulopNotifier.value = status;
      return status;
    }
    if (settings.trialStartDate.trim().isNotEmpty &&
        detectClockRollback(now, lastKnownActiveDate: trialStart)) {
      final status = QulopStatus(
        isValid: false,
        tier: QulopTier.invalid,
        tierLabel: 'Clock Rollback Detected',
        message:
            'System clock has been set backward earlier than initial trial installation. Please correct your system clock to continue.',
        clientName: settings.businessName,
        targetMac: currentMac,
        issueDate: trialStart,
      );
      qulopNotifier.value = status;
      return status;
    }

    final trialExpiry = trialStart.add(const Duration(days: 30));
    final today = DateTime(now.year, now.month, now.day);
    final expiryDay =
        DateTime(trialExpiry.year, trialExpiry.month, trialExpiry.day);

    final remaining = expiryDay.difference(today).inDays;

    if (remaining <= 0) {
      final status = QulopStatus(
        isValid: false,
        tier: QulopTier.expired,
        tierLabel: '30-Day Free Trial (Expired)',
        message:
            'Your 30-Day Free Trial expired on ${expiryDay.toIso8601String().split('T').first}. Please enter your Software License Key.',
        clientName: settings.businessName,
        targetMac: currentMac,
        issueDate: trialStart,
        expiryDate: trialExpiry,
        remainingDays: 0,
      );
      qulopNotifier.value = status;
      return status;
    }

    _advanceLastSeenAt(now);
    final status = QulopStatus(
      isValid: true,
      tier: QulopTier.trial,
      tierLabel: '30-Day Free Trial',
      message: '$remaining trial days remaining',
      clientName: settings.businessName,
      targetMac: currentMac,
      issueDate: trialStart,
      expiryDate: trialExpiry,
      remainingDays: remaining,
      isNearExpiry: remaining <= 7,
    );
    qulopNotifier.value = status;
    return status;
  }

  /// Static aliases for backward compatibility
  static Future<QulopStatus> verifyLicenseKey(String key,
          {String? hostMacOverride}) =>
      verifyQulopKey(key, hostMacOverride: hostMacOverride);

  static Future<QulopStatus> checkCurrentLicense(BusinessSettings settings) =>
      checkCurrentQulop(settings);

  /// Anti-Clock Tampering Check (Detects system clock rollback)
  static bool detectClockRollback(DateTime currentNow,
      {DateTime? lastKnownActiveDate}) {
    if (lastKnownActiveDate == null) return false;
    // Allow a grace window of 12 hours for time zone shifts, but flag backward jumps beyond that
    return currentNow
        .isBefore(lastKnownActiveDate.subtract(const Duration(hours: 12)));
  }

  /// Generates a ready-to-send WhatsApp / SMS message template for the customer
  static String generateWhatsAppTemplate({
    required String clientName,
    required String macAddress,
    required String tierLabel,
    required String key,
    required String expiryDateStr,
    String vendorContact =
        '+92 313 8437438 / WhatsApp: +92 320 1166949 (webpixels.net)',
  }) {
    return '''
*SMART POS OFFICIAL SOFTWARE LICENSE*
Dear *$clientName*,
Thank you for choosing *Smart POS System*! Your software license subscription has been generated.

*Subscription Details:*
• *Plan:* $tierLabel
• *Machine Hardware ID:* $macAddress
• *Valid Until:* $expiryDateStr

*Your Software Activation Key:*
`$key`

*How to Activate:*
1. Open *Smart POS System* on your PC.
2. Go to *Settings > License & Activation* (or paste into the activation screen).
3. Paste the key above and click *"Activate License"*.

For technical support or renewals, WhatsApp us: $vendorContact
''';
  }
}

/// Backward compatibility aliases for existing tests & references
typedef LicenseService = QulopService;
typedef LicenseStatus = QulopStatus;
typedef LicenseType = QulopTier;
