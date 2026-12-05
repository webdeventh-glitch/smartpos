import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/models.dart';
import '../../repositories/base_repository.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../services/qulop_service.dart';
import '../../services/lan_realtime_service.dart';
import '../../services/mysql_service.dart';
import '../../services/embedded_database_service.dart';
import '../../services/regional_data_service.dart';
import '../../services/currency_rate_service.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/smart_menu_dropdown.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class SetupWizardScreen extends StatefulWidget {
  final BusinessSettings settings;
  final Function(BusinessSettings) onSetupComplete;

  const SetupWizardScreen({
    super.key,
    required this.settings,
    required this.onSetupComplete,
  });

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  int _currentStep = 0;
  bool _isSeeding = false;
  String _seedStatus = '';

  // Step 1: Hardware-Bound Licensing Controllers & State
  late TextEditingController _licenseKeyCtrl;
  String _hardwareId = 'Detecting Hardware ID...';
  String _macAddress = '';
  bool _isVerifyingLicense = false;
  QulopStatus? _licenseStatus;
  String? _licenseError;

  // Step 2: Business Profile & Industry Presets Controllers
  late TextEditingController _bizNameCtrl;
  late TextEditingController _branchCtrl;
  late TextEditingController _taxNumberCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _receiptFooterCtrl;
  late TextEditingController _currencySymCtrl;
  late TextEditingController _currencyCodeCtrl;
  String? _logoPath;
  Uint8List? _logoPreviewBytes;
  bool _isPickingLogo = false;
  String _timeZone = 'Asia/Karachi';
  CurrencyInfo? _selectedCurrency;
  String _primaryLanguage = 'en';
  String _totalInWordsLanguage = 'ur';
  bool _enableSecondaryLanguage = false;
  String _secondaryLanguage = 'ur';

  // Selected Industry Preset (Strict Single Business Mode - ایک وقت میں صرف ایک کاروبار)
  String _selectedPreset = 'universal';
  Set<String> get _selectedPresets => {_selectedPreset};

  // Optional Commercial Feature Modules (toggleable at installation, bounded by license tier)
  static const List<Map<String, String>> _optionalFeatureCatalog = [
    {'id': BusinessSettings.moduleExpenses, 'label': 'Expenses Tracker'},
    {'id': BusinessSettings.moduleReturns, 'label': 'Sales & Purchase Returns'},
    {
      'id': BusinessSettings.modulePrintLabels,
      'label': 'Barcode Labels & Import'
    },
    {
      'id': BusinessSettings.moduleWholesaleTools,
      'label': 'Orders & Price Groups'
    },
    {'id': BusinessSettings.moduleVariations, 'label': 'Product Variations'},
    {'id': BusinessSettings.moduleStockTransfers, 'label': 'Stock Transfers'},
    {'id': BusinessSettings.moduleStockAudit, 'label': 'Stock & Expiry Audit'},
    {
      'id': BusinessSettings.moduleFiscalClosing,
      'label': 'Fiscal Year Closing'
    },
    {
      'id': BusinessSettings.moduleAccountingCrm,
      'label': 'Accounting & Cheques'
    },
    {'id': BusinessSettings.moduleHrm, 'label': 'HR & Payroll'},
    {'id': BusinessSettings.moduleMessaging, 'label': 'SMS & WhatsApp Alerts'},
    {'id': BusinessSettings.moduleFiscalTax, 'label': 'FBR / ZATCA Tax'},
    {'id': BusinessSettings.moduleMultiCurrency, 'label': 'Multi-Currency FX'},
    {
      'id': BusinessSettings.moduleMultiLanguage,
      'label': 'Multi-Language & Bilingual UI'
    },
    {'id': BusinessSettings.moduleLanMultiPc, 'label': 'LAN Multi-Counter'},
    {'id': BusinessSettings.moduleCloudSync, 'label': 'Cloud Hybrid Sync'},
    {'id': BusinessSettings.moduleCloudBackup, 'label': 'Online Cloud Backup'},
    {'id': BusinessSettings.moduleWooCommerce, 'label': 'WooCommerce Store'},
    {'id': BusinessSettings.moduleReporting, 'label': 'Financial Reports'},
  ];

  Set<String> _selectedCommercialModules =
      Set<String>.from(BusinessSettings.commercialFeatureKeys);

  bool _seedSampleData = true;
  bool _isInstallationComplete = false;
  BusinessSettings? _finalizedSettings;
  OverlayEntry? _topNoticeOverlay;
  Timer? _topNoticeTimer;

  // Step 3: Network Topology & Hybrid Database Engine Controllers
  String _deploymentMode =
      'offline_server'; // 'offline_server', 'lan_secondary', 'cloud_hybrid'
  String _primaryDbType = 'mysql'; // 'mysql', 'postgresql', 'sqlite'
  late TextEditingController _serverPortCtrl;
  late TextEditingController _lanClientHostCtrl;
  late TextEditingController _lanClientPortCtrl;
  late TextEditingController _lanHostCtrl;
  late TextEditingController _lanPortCtrl;
  late TextEditingController _lanDbNameCtrl;
  late TextEditingController _lanDbUserCtrl;
  late TextEditingController _lanDbPassCtrl;
  late TextEditingController _cloudUrlCtrl;
  late TextEditingController _cloudApiKeyCtrl;
  late TextEditingController _cloudBranchIdCtrl;

  bool _isTestingConnection = false;
  String? _connectionTestResult;
  bool? _connectionSuccess;

  // Step 4: Super Admin Account Controllers
  late TextEditingController _adminNameCtrl;
  late TextEditingController _adminUserCtrl;
  late TextEditingController _adminEmailCtrl;
  late TextEditingController _adminPhoneCtrl;
  late TextEditingController _adminPassCtrl;
  late TextEditingController _adminConfirmPassCtrl;
  bool _obscurePass = true;
  bool _obscureConfirmPass = true;
  bool _obscureLanDbPass = true;
  bool _isCompact = false;
  bool _isNarrow = false;
  bool _isMobile = false;

  @override
  void initState() {
    super.initState();

    // Step 1 controllers
    _licenseKeyCtrl = TextEditingController(text: widget.settings.purchaseKey);

    // Step 2 controllers
    _bizNameCtrl = TextEditingController(
      text: widget.settings.businessName.isNotEmpty &&
              widget.settings.businessName != 'Smart POS System'
          ? widget.settings.businessName
          : 'Smart POS Retail & Systems',
    );
    _branchCtrl = TextEditingController(
      text: widget.settings.branchName.isNotEmpty
          ? widget.settings.branchName
          : 'Main Branch HQ',
    );
    _taxNumberCtrl = TextEditingController(
        text: widget.settings.taxNumber.isNotEmpty
            ? widget.settings.taxNumber
            : 'NTN-829104-5');
    _phoneCtrl = TextEditingController(
        text: widget.settings.phone.isNotEmpty
            ? widget.settings.phone
            : '+92 300 1234567');
    _emailCtrl = TextEditingController(
        text: widget.settings.email.isNotEmpty
            ? widget.settings.email
            : 'contact@smartpos.com');
    _addressCtrl = TextEditingController(
      text: widget.settings.address.isNotEmpty
          ? widget.settings.address
          : 'Commercial Plaza, Main Boulevard, Lahore',
    );
    _receiptFooterCtrl = TextEditingController(
      text: widget.settings.receiptFooter.isNotEmpty
          ? widget.settings.receiptFooter
          : 'Thank you for choosing Smart POS! Software Warranty & Hardware Guaranteed.',
    );
    _currencySymCtrl = TextEditingController(
        text: widget.settings.currencySymbol.isNotEmpty
            ? widget.settings.currencySymbol
            : 'Rs');
    _currencyCodeCtrl = TextEditingController(
        text: widget.settings.currencyCode.isNotEmpty
            ? widget.settings.currencyCode
            : 'PKR');
    _logoPath = widget.settings.logoPath;
    if (_logoPath != null && _logoPath!.isNotEmpty) {
      File(_logoPath!).readAsBytes().then((bytes) {
        if (mounted && bytes.isNotEmpty) {
          setState(() => _logoPreviewBytes = bytes);
        }
      }).catchError((_) {});
    }
    _timeZone = widget.settings.timeZone.isNotEmpty
        ? widget.settings.timeZone
        : 'Asia/Karachi';
    _selectedCurrency =
        RegionalDataService.findCurrency(_currencyCodeCtrl.text) ??
            RegionalDataService.findCurrency('PKR');
    _primaryLanguage = widget.settings.primaryLanguage.isNotEmpty
        ? widget.settings.primaryLanguage
        : 'en';
    _totalInWordsLanguage = widget.settings.totalInWordsLanguage.isNotEmpty
        ? widget.settings.totalInWordsLanguage
        : (_primaryLanguage == 'en' ? 'en' : _primaryLanguage);
    // Secondary language is ONLY allowed when primary language is 'en'
    _enableSecondaryLanguage = widget.settings.isSecondaryLanguageAllowed
        ? widget.settings.enableSecondaryLanguage
        : false;
    _secondaryLanguage = (widget.settings.secondaryLanguage.isNotEmpty &&
            widget.settings.secondaryLanguage != 'en')
        ? widget.settings.secondaryLanguage
        : 'ur';

    // Parse business industry preset (Single exclusive selection from 16 models)
    final bType = widget.settings.businessType.toLowerCase();
    if (bType.isNotEmpty && allSupportedIndustries.any((i) => i.key == bType)) {
      _selectedPreset = bType;
    } else if (widget.settings.industryPresets.isNotEmpty) {
      final p =
          widget.settings.industryPresets.split(',').first.trim().toLowerCase();
      _selectedPreset =
          allSupportedIndustries.any((i) => i.key == p) ? p : 'universal';
    } else {
      _selectedPreset = 'universal';
    }

    // Step 3 controllers
    _seedSampleData = !widget.settings.isConfigured;
    _deploymentMode = widget.settings.deploymentMode.isNotEmpty
        ? widget.settings.deploymentMode
        : 'offline_server';
    _primaryDbType = widget.settings.primaryDbType.isNotEmpty &&
            widget.settings.primaryDbType != 'postgresql'
        ? widget.settings.primaryDbType
        : 'mysql';
    _serverPortCtrl =
        TextEditingController(text: widget.settings.serverPort.toString());
    _lanClientHostCtrl = TextEditingController(
      text: widget.settings.serverHost.isNotEmpty &&
              widget.settings.serverHost != '127.0.0.1'
          ? widget.settings.serverHost
          : '192.168.1.100',
    );
    _lanClientPortCtrl = TextEditingController(
      text: (widget.settings.serverPort > 0 ? widget.settings.serverPort : 8080)
          .toString(),
    );
    _lanHostCtrl = TextEditingController(
        text: widget.settings.dbHost.isNotEmpty
            ? widget.settings.dbHost
            : 'localhost');
    final builtInPort = widget.settings.embeddedServerPort > 0
        ? widget.settings.embeddedServerPort
        : 3307;
    final defaultDbPort = _primaryDbType == 'postgresql' ? 5432 : builtInPort;
    final initialPort = (!widget.settings.isConfigured &&
            _primaryDbType == 'mysql' &&
            (widget.settings.dbPort <= 0 ||
                (widget.settings.dbPort == 3306 &&
                    !widget.settings.autoStartEmbeddedServer)))
        ? builtInPort
        : (widget.settings.dbPort > 0 ? widget.settings.dbPort : defaultDbPort);
    _lanPortCtrl = TextEditingController(text: initialPort.toString());
    _lanDbNameCtrl = TextEditingController(
        text: widget.settings.dbName.isNotEmpty
            ? widget.settings.dbName
            : 'smartpos');
    _lanDbUserCtrl = TextEditingController(
      text: widget.settings.dbUser.isNotEmpty
          ? widget.settings.dbUser
          : (_primaryDbType == 'postgresql' ? 'postgres' : 'root'),
    );
    _lanDbPassCtrl = TextEditingController(text: widget.settings.dbPassword);
    _cloudUrlCtrl = TextEditingController(
      text: widget.settings.syncServerUrl.isNotEmpty
          ? widget.settings.syncServerUrl
          : 'http://localhost:8000/api',
    );
    _cloudApiKeyCtrl = TextEditingController(text: widget.settings.syncApiKey);
    _cloudBranchIdCtrl =
        TextEditingController(text: widget.settings.syncBranchId.toString());

    // Step 4 controllers (no hardcoded default password/backdoor username)
    _adminNameCtrl = TextEditingController();
    _adminUserCtrl = TextEditingController();
    _adminEmailCtrl = TextEditingController();
    _adminPhoneCtrl = TextEditingController();
    _adminPassCtrl = TextEditingController();
    _adminConfirmPassCtrl = TextEditingController();

    _loadHardwareInfo();
    if (_primaryDbType == 'mysql' && initialPort != 3306) {
      EmbeddedDatabaseService.startServer(port: initialPort);
    }
  }

  @override
  void dispose() {
    _dismissTopNotice();
    _licenseKeyCtrl.dispose();
    _bizNameCtrl.dispose();
    _branchCtrl.dispose();
    _taxNumberCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _receiptFooterCtrl.dispose();
    _currencySymCtrl.dispose();
    _currencyCodeCtrl.dispose();
    _serverPortCtrl.dispose();
    _lanClientHostCtrl.dispose();
    _lanClientPortCtrl.dispose();
    _lanHostCtrl.dispose();
    _lanPortCtrl.dispose();
    _lanDbNameCtrl.dispose();
    _lanDbUserCtrl.dispose();
    _lanDbPassCtrl.dispose();
    _cloudUrlCtrl.dispose();
    _cloudApiKeyCtrl.dispose();
    _cloudBranchIdCtrl.dispose();
    _adminNameCtrl.dispose();
    _adminUserCtrl.dispose();
    _adminEmailCtrl.dispose();
    _adminPhoneCtrl.dispose();
    _adminPassCtrl.dispose();
    _adminConfirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHardwareInfo() async {
    try {
      final hwid = await QulopService.getHardwareId();
      final mac = await QulopService.getDeviceMacAddress();
      if (mounted) {
        setState(() {
          _hardwareId = hwid;
          _macAddress = mac;
        });

        // If license key already exists, verify it right away
        if (_licenseKeyCtrl.text.trim().isNotEmpty) {
          _verifyLicenseKey(_licenseKeyCtrl.text.trim());
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hardwareId = 'HWID-LOCAL-POS-DEV';
          _macAddress = 'C8-3A-35-1C-4B-40';
        });
      }
    }
  }

  Future<void> _verifyLicenseKey(String rawKey) async {
    final key = QulopService.sanitizeKeyInput(rawKey);
    if (key != _licenseKeyCtrl.text && key.isNotEmpty) {
      _licenseKeyCtrl.text = key;
    }
    if (key.isEmpty) {
      setState(() {
        _licenseError = 'Please enter a valid Smart POS License Key.';
        _licenseStatus = null;
      });
      return;
    }

    setState(() {
      _isVerifyingLicense = true;
      _licenseError = null;
    });

    try {
      final status = await QulopService.verifyQulopKey(key);
      if (mounted) {
        setState(() {
          _isVerifyingLicense = false;
          _licenseStatus = status;
          if (!status.isValid) {
            _licenseError = status.message;
          } else {
            QulopService.qulopNotifier.value = status;
            QulopService.syncLicenseFeatureGate();
            // Intersect selectable commercial modules with the active license's entitlements
            _selectedCommercialModules = BusinessSettings.commercialFeatureKeys
                .where(status.isFeatureLicensed)
                .toSet();
            if (!status.allowsMultiLanguage) {
              _primaryLanguage = status.lockedPrimaryLanguage ?? 'en';
              _totalInWordsLanguage = _primaryLanguage;
              _enableSecondaryLanguage = false;
            } else if (status.lockedPrimaryLanguage != null) {
              _primaryLanguage = status.lockedPrimaryLanguage!;
              _totalInWordsLanguage = _primaryLanguage;
              if (_primaryLanguage != 'en') {
                _enableSecondaryLanguage = false;
              }
            }
            if (status.isSecondaryLicense) {
              _deploymentMode = 'lan_secondary';
            } else {
              if (!status.allowsHybridSync &&
                  _deploymentMode == 'cloud_hybrid') {
                _deploymentMode = 'offline_server';
              } else if (status.allowsHybridSync) {
                _deploymentMode = 'cloud_hybrid';
              }
              if (!status
                      .isFeatureLicensed(BusinessSettings.moduleLanMultiPc) &&
                  _deploymentMode == 'lan_secondary') {
                _deploymentMode = 'offline_server';
              }
            }
            if (status.businessType != null &&
                status.businessType!.isNotEmpty &&
                allSupportedIndustries
                    .any((i) => i.key == status.businessType)) {
              _selectedPreset = status.businessType!;
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isVerifyingLicense = false;
          _licenseError = 'Verification failed: $e';
        });
      }
    }
  }

  Future<void> _activateTrialKey() async {
    setState(() => _isVerifyingLicense = true);
    try {
      final trialKey = QulopService.generateHardwareBoundKey(
        clientName: _bizNameCtrl.text.trim().isNotEmpty
            ? _bizNameCtrl.text.trim()
            : 'Smart POS Evaluation',
        hardwareId: _hardwareId,
        tierCode: 'TRL',
      );
      _licenseKeyCtrl.text = trialKey;
      await _verifyLicenseKey(trialKey);
    } finally {
      if (mounted) setState(() => _isVerifyingLicense = false);
    }
  }

  void _dismissTopNotice() {
    _topNoticeTimer?.cancel();
    _topNoticeTimer = null;
    _topNoticeOverlay?.remove();
    _topNoticeOverlay = null;
  }

  void _showTopNotice(
    String message, {
    Color backgroundColor = Colors.redAccent,
    IconData icon = Icons.error_outline,
    Duration duration = const Duration(seconds: 6),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    _dismissTopNotice();
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    final entry = OverlayEntry(
      builder: (ctx) => Positioned(
        top: 16,
        right: 16,
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(icon, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      message,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        _dismissTopNotice();
                        onAction();
                      },
                      child: Text(
                        actionLabel,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          decoration: TextDecoration.underline,
                          decorationColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: _translateLabel('Close'),
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon:
                        const Icon(Icons.close, color: Colors.white, size: 18),
                    onPressed: _dismissTopNotice,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    _topNoticeOverlay = entry;
    overlay.insert(entry);
    _topNoticeTimer = Timer(duration, _dismissTopNotice);
  }

  void _copyHardwareId() {
    Clipboard.setData(ClipboardData(text: _hardwareId));
    _showTopNotice(
      'Hardware ID copied: $_hardwareId',
      backgroundColor: const Color(0xFF10B981),
      icon: Icons.check_circle,
      duration: const Duration(seconds: 3),
    );
  }

  void _changePrimaryDbType(String type) {
    setState(() {
      _primaryDbType = type;
      if (type == 'postgresql') {
        _lanPortCtrl.text = '5432';
        if (_lanDbUserCtrl.text == 'root' || _lanDbUserCtrl.text.isEmpty) {
          _lanDbUserCtrl.text = 'postgres';
        }
      } else if (type == 'mysql') {
        final builtInPort = widget.settings.embeddedServerPort > 0
            ? widget.settings.embeddedServerPort
            : 3307;
        _lanPortCtrl.text = builtInPort.toString();
        if (_lanDbUserCtrl.text == 'postgres' || _lanDbUserCtrl.text.isEmpty) {
          _lanDbUserCtrl.text = 'root';
        }
        EmbeddedDatabaseService.startServer(port: builtInPort);
      }
    });
  }

  Future<void> _testNetworkConnection() async {
    setState(() {
      _isTestingConnection = true;
      _connectionTestResult = null;
      _connectionSuccess = null;
    });

    try {
      if (_primaryDbType == 'sqlite') {
        await Future.delayed(const Duration(milliseconds: 250));
        setState(() {
          _isTestingConnection = false;
          _connectionSuccess = true;
          _connectionTestResult =
              'Local SQLite standalone active! Instant zero-latency offline POS ready.';
        });
        return;
      }

      final host = _lanHostCtrl.text.trim().isNotEmpty
          ? _lanHostCtrl.text.trim()
          : '127.0.0.1';
      final port = int.tryParse(_lanPortCtrl.text.trim()) ??
          (_primaryDbType == 'postgresql' ? 5432 : 3307);
      final user = _lanDbUserCtrl.text.trim().isNotEmpty
          ? _lanDbUserCtrl.text.trim()
          : (_primaryDbType == 'postgresql' ? 'postgres' : 'root');
      final pass = _lanDbPassCtrl.text;
      final dbName = _lanDbNameCtrl.text.trim().isNotEmpty
          ? _lanDbNameCtrl.text.trim()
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
          _isTestingConnection = false;
          _connectionSuccess = res['success'] == true;
          _connectionTestResult = res['message'] as String;
          if (res['success'] == true) {
            final resUser = res['resolvedUser'] as String?;
            if (resUser != null && resUser != _lanDbUserCtrl.text) {
              _lanDbUserCtrl.text = resUser;
            }
          }
        });
        return;
      }

      setState(() {
        _isTestingConnection = false;
        _connectionSuccess = false;
        _connectionTestResult =
            'PostgreSQL wire-protocol sync is not supported in this desktop build. Please select MySQL / MariaDB or SQLite Standalone.';
      });
    } catch (e) {
      setState(() {
        _isTestingConnection = false;
        _connectionSuccess = false;
        _connectionTestResult = 'Database connection check: $e';
      });
    }
  }

  void _selectPreset(String presetKey) {
    setState(() {
      _selectedPreset = presetKey;
    });
  }

  String _determinePrimaryBusinessType() {
    switch (_selectedPreset) {
      case 'pharmacy':
        return 'pharmacy';
      case BusinessSettings.presetMobileElectronics:
      case 'mobile':
      case 'electronics':
        return 'mobile';
      case BusinessSettings.presetSolarHardware:
      case 'solar':
        return 'solar';
      case BusinessSettings.presetRestaurantCafe:
      case 'restaurant':
      case 'cafe':
        return 'restaurant';
      case 'universal':
        return 'universal';
      case 'custom_other':
      case 'other':
      case 'custom':
        return 'custom_other';
      case BusinessSettings.presetRetailSuperStore:
      case 'supermarket':
        return 'supermarket';
      case 'general_store':
      case 'kiryana':
        return 'general_store';
      case 'clothing':
      case 'garments':
        return 'clothing';
      case 'wholesale':
        return 'wholesale';
      case 'repair':
      case 'service':
        return 'repair';
      case 'hotel':
        return 'hotel';
      case 'gym':
        return 'gym';
      case 'manufacturing':
        return 'manufacturing';
      case 'fruit_wholesale':
      case 'fruit_mandi':
        return 'fruit_wholesale';
      case 'poultry':
        return 'poultry';
      case 'accounting_crm':
        return 'accounting_crm';
      case 'woocommerce':
        return 'woocommerce';
      case 'dairy_milk':
      case 'dairy':
        return 'dairy_milk';
      case 'tyres_battery':
      case 'tyres':
        return 'tyres_battery';
      case 'hardware_tools':
      case 'hardware':
        return 'hardware_tools';
      case 'auto_parts':
        return 'auto_parts';
      case 'meat_butchery':
      case 'meat':
        return 'meat_butchery';
      case 'fabrics_textile':
      case 'fabrics':
        return 'fabrics_textile';
      case 'lubricants_oil':
      case 'lubricants':
        return 'lubricants_oil';
      case 'sanitary_tiles':
      case 'sanitary':
        return 'sanitary_tiles';
      default:
        return _selectedPreset.isNotEmpty ? _selectedPreset : 'supermarket';
    }
  }

  List<String> _calculateEnabledModules() {
    final type = _determinePrimaryBusinessType();
    final defaults = BusinessSettings.defaultModulesForBusinessType(type);
    // Keep vertical/industry modules bound to the selected business, plus installer-chosen licensed commercial modules
    final verticalModules = defaults
        .where((m) => !BusinessSettings.commercialFeatureKeys.contains(m));
    final licensedCommercial = _selectedCommercialModules.where(
        (m) => _licenseStatus == null || _licenseStatus!.isFeatureLicensed(m));
    return {...verticalModules, ...licensedCommercial}.toList();
  }

  Future<void> _completeInstallation() async {
    // Validate Step 4 admin username, email, phone & password
    final adminUsername = _adminUserCtrl.text.trim();
    final userErr = InputValidators.username(adminUsername);
    if (userErr != null) {
      _showTopNotice(_translateLabel(userErr));
      return;
    }

    final emailErr = InputValidators.email(_adminEmailCtrl.text);
    if (emailErr != null) {
      _showTopNotice(_translateLabel(emailErr));
      return;
    }

    final phoneErr = InputValidators.phone(_adminPhoneCtrl.text);
    if (phoneErr != null) {
      _showTopNotice(_translateLabel(phoneErr));
      return;
    }

    final bizPhoneErr = InputValidators.phone(_phoneCtrl.text);
    if (bizPhoneErr != null) {
      _showTopNotice(_translateLabel('Business phone: $bizPhoneErr'));
      return;
    }

    final pass = _adminPassCtrl.text.trim();
    final confirm = _adminConfirmPassCtrl.text.trim();
    final strengthErr = AuthService.validatePasswordStrength(pass);
    if (strengthErr != null) {
      _showTopNotice(strengthErr);
      return;
    }
    if (pass != confirm) {
      _showTopNotice(
          _translateLabel('Passwords do not match. Please re-enter.'));
      return;
    }

    setState(() {
      _isSeeding = true;
      _seedStatus =
          'Securing environment & initializing Smart POS enterprise database...';
    });

    try {
      final primaryType = _determinePrimaryBusinessType();
      final enabledModsList = _calculateEnabledModules();
      final setupDisabledList = _optionalFeatureCatalog
          .map((f) => f['id']!)
          .where((id) =>
              (_licenseStatus == null ||
                  _licenseStatus!.isFeatureLicensed(id)) &&
              !_selectedCommercialModules.contains(id))
          .toList();

      // Normalize dbHost if localhost or empty on Windows
      final rawHost = _lanHostCtrl.text.trim();
      final effectiveDbHost = MySqlService.normalizeHost(rawHost);
      final effectiveLanServerHost = _lanClientHostCtrl.text.trim().isNotEmpty
          ? _lanClientHostCtrl.text.trim()
          : '192.168.1.100';

      final resolvedDbPort = int.tryParse(_lanPortCtrl.text.trim()) ?? 3307;
      final isEmbeddedLocalMySql = _primaryDbType == 'mysql' &&
          (effectiveDbHost == '127.0.0.1' || effectiveDbHost == 'localhost') &&
          resolvedDbPort != 3306;

      final taxModuleEnabled =
          enabledModsList.contains(BusinessSettings.moduleFiscalTax);
      final multiCurrencyModuleEnabled =
          enabledModsList.contains(BusinessSettings.moduleMultiCurrency);

      var updated = widget.settings.copyWith(
        id: widget.settings.id,
        businessName: _bizNameCtrl.text.trim().isNotEmpty
            ? _bizNameCtrl.text.trim()
            : 'Smart POS Enterprise',
        branchName: _branchCtrl.text.trim().isNotEmpty
            ? _branchCtrl.text.trim()
            : 'Main Branch HQ',
        currencySymbol: _currencySymCtrl.text.trim().isNotEmpty
            ? _currencySymCtrl.text.trim()
            : 'Rs',
        currencyCode: _currencyCodeCtrl.text.trim().isNotEmpty
            ? _currencyCodeCtrl.text.trim()
            : 'PKR',
        phone: _phoneCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        address: _addressCtrl.text.trim(),
        taxNumber: _taxNumberCtrl.text.trim(),
        receiptFooter: _receiptFooterCtrl.text.trim(),
        purchaseKey: QulopService.sanitizeKeyInput(_licenseKeyCtrl.text),
        hardwareId: _hardwareId,
        trialStartDate: widget.settings.trialStartDate.trim().isNotEmpty
            ? widget.settings.trialStartDate
            : DateTime.now().toIso8601String(),
        businessType: primaryType,
        industryPresets: _selectedPresets.join(','),
        enabledModules: enabledModsList.join(','),
        setupDisabledModules: setupDisabledList.join(','),
        deploymentMode: _deploymentMode,
        serverHost: _deploymentMode == 'lan_secondary'
            ? effectiveLanServerHost
            : '127.0.0.1',
        serverPort: int.tryParse(_deploymentMode == 'lan_secondary'
                ? _lanClientPortCtrl.text.trim()
                : _serverPortCtrl.text.trim()) ??
            8080,
        primaryDbType:
            _primaryDbType == 'postgresql' ? 'sqlite' : _primaryDbType,
        autoStartEmbeddedServer: isEmbeddedLocalMySql,
        embeddedServerPort: isEmbeddedLocalMySql
            ? resolvedDbPort
            : widget.settings.embeddedServerPort,
        dbHost: effectiveDbHost,
        dbPort: resolvedDbPort,
        dbName: _lanDbNameCtrl.text.trim().isNotEmpty
            ? _lanDbNameCtrl.text.trim()
            : 'smartpos',
        dbUser: _lanDbUserCtrl.text.trim().isNotEmpty
            ? _lanDbUserCtrl.text.trim()
            : 'root',
        dbPassword: _lanDbPassCtrl.text,
        syncMode: _deploymentMode == 'cloud_hybrid' &&
                (_licenseStatus?.allowsHybridSync ?? false)
            ? (_licenseStatus?.allowsOnlineApi == true ? 'online' : 'hybrid')
            : 'offline',
        syncServerUrl: _cloudUrlCtrl.text.trim(),
        syncApiKey: _cloudApiKeyCtrl.text.trim(),
        syncBranchId: int.tryParse(_cloudBranchIdCtrl.text.trim()) ?? 1,
        timeZone: _timeZone,
        logoPath: _logoPath ?? '',
        isConfigured: widget.settings.isConfigured,
        enableTax: taxModuleEnabled,
        defaultTaxRate: taxModuleEnabled ? widget.settings.defaultTaxRate : 0.0,
        showTaxBreakdownOnReceipt: taxModuleEnabled
            ? widget.settings.showTaxBreakdownOnReceipt
            : false,
        taxInclusivePricing:
            taxModuleEnabled ? widget.settings.taxInclusivePricing : false,
        fiscalComplianceMode:
            taxModuleEnabled ? widget.settings.fiscalComplianceMode : 'none',
        multiCurrencyEnabled: multiCurrencyModuleEnabled,
        showTotalInWords: true,
        primaryLanguage: _primaryLanguage,
        totalInWordsLanguage: _totalInWordsLanguage,
        enableSecondaryLanguage:
            _primaryLanguage == 'en' ? _enableSecondaryLanguage : false,
        secondaryLanguage: _secondaryLanguage,
        exchangeRatesJson: CurrencyRateService.encodeRatesJson(
          CurrencyRateService.defaultRatesForBase(
              _currencyCodeCtrl.text.trim().isNotEmpty
                  ? _currencyCodeCtrl.text.trim()
                  : 'PKR'),
        ),
      );

      if (_licenseStatus != null && _licenseStatus!.isValid) {
        if (_licenseStatus!.isSecondaryLicense) {
          setState(() => _seedStatus =
              'Verifying active Primary POS Server & inheriting license modules...');
          final primaryState = await LanRealtimeService.instance
              .fetchPrimaryLicenseEntitlements(settings: updated);
          if (!primaryState.isOperational) {
            throw StateError(
              primaryState.errorMessage ??
                  'Secondary terminal cannot complete setup without an active, licensed Primary POS Server.',
            );
          }
        }
        updated = QulopService.applyLicenseToSettings(updated, _licenseStatus!);
      }

      setState(() =>
          _seedStatus = 'Writing system configuration and hardware profile...');
      final db = await DatabaseService.initialize();

      // Verify SuperAdmin authorization BEFORE mutating business_settings.
      // Refuse unauthenticated creation or overwrite if a SuperAdmin already exists in `users`.
      final existingUsers = await db.getUsers();
      final existingSuperAdmins =
          existingUsers.where((u) => u.isSuperAdmin).toList();
      if (existingSuperAdmins.isNotEmpty) {
        final sessionAdmin = AuthService.currentUser;
        final isAuthorizedSession =
            sessionAdmin != null && sessionAdmin.isSuperAdmin;
        final matchesExistingSuperAdmin = existingSuperAdmins.any(
          (sa) =>
              sa.isActive &&
              sa.username.toLowerCase() == adminUsername.toLowerCase() &&
              AuthService.verifyPassword(pass, sa.password),
        );
        if (!isAuthorizedSession && !matchesExistingSuperAdmin) {
          throw StateError(
            'A SuperAdmin account already exists. Authenticate as SuperAdmin before reconfiguring.',
          );
        }
      }

      final finalized = await BaseRepository.runWithSystemServiceAuth(() async {
        if (existingSuperAdmins.isEmpty && !widget.settings.isConfigured) {
          for (final existing in existingUsers) {
            if (existing.id != null &&
                existing.username.toLowerCase() !=
                    adminUsername.toLowerCase()) {
              await db.deleteUser(existing.id!);
            }
          }
        }

        await db.updateBusinessSettings(updated);

        User activeUser;
        if (existingSuperAdmins.isNotEmpty &&
            existingSuperAdmins.every((sa) =>
                sa.username.toLowerCase() != adminUsername.toLowerCase())) {
          // Preserve existing primary superadmin without creating a second unapproved superadmin
          activeUser = AuthService.currentUser?.isSuperAdmin == true
              ? AuthService.currentUser!
              : existingSuperAdmins.first;
        } else {
          final hashedPassword = AuthService.hashPassword(pass);
          final adminUser = User(
            name: _adminNameCtrl.text.trim().isNotEmpty
                ? _adminNameCtrl.text.trim()
                : 'Super Administrator',
            username: adminUsername,
            password: hashedPassword,
            email: _adminEmailCtrl.text.trim(),
            phone: _adminPhoneCtrl.text.trim(),
            role: 'superadmin',
            status: 'active',
            branchId: 1,
            branchName: updated.branchName,
            canEditPrice: true,
            canGiveDiscount: true,
            maxDiscountPercent: 100.0,
            canViewCostPrice: true,
            canDeleteSale: true,
            canProcessReturn: true,
            canAccessKhata: true,
            canAccessInventory: true,
            canAccessReports: true,
            canAccessSettings: true,
            canManageUsers: true,
            mustChangePassword: false,
            passwordChangedAt: DateTime.now().toIso8601String(),
          );
          final savedUserId = await db.addUser(
            adminUser,
            replaceExisting: existingSuperAdmins.isNotEmpty,
          );
          activeUser = adminUser.copyWith(id: savedUserId);
        }

        // Audit initial setup event
        try {
          await db.logAuditAction(
            action: 'system_initialized',
            entityType: 'settings',
            entityId: '1',
            userName: activeUser.username,
            details:
                'Smart POS initial installation wizard completed. Presets: ${_selectedPresets.join(", ")}.',
          );
        } catch (e) {
          debugPrint('Audit logging notice: $e');
        }

        BusinessSettings finalCfg = updated.copyWith(isConfigured: true);

        // 1. Seed initial data into local SQLite first if sample catalog requested
        if (_seedSampleData) {
          setState(() => _seedStatus =
              'Seeding starter commercial catalog for "$primaryType" into local database...');
          await db.seedInitialDataForBusinessType(businessType: primaryType);
        }

        // 2. Provision MySQL enterprise schema and mirror catalog if MySQL is selected
        if (_primaryDbType == 'mysql') {
          setState(() => _seedStatus =
              'Provisioning MySQL database "${updated.dbName}" on ${updated.dbHost}:${updated.dbPort}...');
          final mySqlRes = await MySqlService.initializeDatabaseAndTables(
            host: updated.dbHost,
            port: updated.dbPort,
            user: updated.dbUser,
            password: updated.dbPassword,
            databaseName: updated.dbName,
            initialSettings: updated,
            initialAdminUser: activeUser,
          );

          if (mySqlRes['success'] != true) {
            if (!mounted) {
              throw Exception(
                  mySqlRes['message'] ?? 'Failed to initialize MySQL schema.');
            }

            final useSqliteFallback = await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                title: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.amber, size: 28),
                    const SizedBox(width: 10),
                    Text(_translateLabel('MySQL Connection Notice')),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mySqlRes['message']?.toString() ??
                          'Unable to connect to MySQL database server.',
                      style:
                          const TextStyle(fontSize: 13, color: Colors.black87),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Text(
                        _translateLabel(
                            'Smart POS includes a high-speed embedded SQLite database engine that works offline with zero setup required.\n\nWould you like to launch using Standalone SQLite Mode now?'),
                        style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF065F46),
                            height: 1.4),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(_translateLabel('Back to Settings')),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                    label:
                        Text(_translateLabel('Switch to SQLite & Launch POS')),
                  ),
                ],
              ),
            );

            if (useSqliteFallback == true) {
              _primaryDbType = 'sqlite';
              finalCfg =
                  updated.copyWith(primaryDbType: 'sqlite', isConfigured: true);
              await db.updateBusinessSettings(finalCfg);
            } else {
              throw Exception(
                  mySqlRes['message'] ?? 'Failed to initialize MySQL schema.');
            }
          } else {
            // MySQL provisioned successfully!
            final resUser = mySqlRes['resolvedUser'] as String?;
            if (resUser != null && resUser != updated.dbUser) {
              updated = updated.copyWith(dbUser: resUser);
              finalCfg = finalCfg.copyWith(dbUser: resUser);
              _lanDbUserCtrl.text = resUser;
            }
            // Push starter catalog (products, categories, brands, units, contacts) to MySQL
            if (_seedSampleData) {
              setState(() => _seedStatus =
                  'Synchronizing starter commercial catalog into MySQL tables...');
              await MySqlService.syncAllLocalCatalogToMySql(
                settings: updated,
                localDb: db,
              );
            }
          }
        }

        await db.updateBusinessSettings(finalCfg);
        PosLocalization.setActiveSettings(finalCfg);
        return finalCfg;
      });
      if (db.dbFilePath != null) {
        await db.checkpointWal();
      }

      // Explicitly ensure user is NOT auto-logged in, ensuring direct landing on Login Screen
      AuthService.currentUserNotifier.value = null;

      if (mounted) {
        setState(() {
          _isSeeding = false;
          _isInstallationComplete = true;
          _finalizedSettings = finalized;
        });
      }
    } catch (e, stack) {
      debugPrint('Setup wizard error: $e\n$stack');
      if (mounted) {
        setState(() {
          _isSeeding = false;
        });
        _showTopNotice(
          'Installation Failed: $e',
          duration: const Duration(seconds: 12),
          actionLabel: _translateLabel('Details'),
          onAction: () {
            if (!mounted) return;
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(_translateLabel('Installation Error')),
                content: SingleChildScrollView(child: Text('$e\n\n$stack')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(_translateLabel('Close'))),
                ],
              ),
            );
          },
        );
      }
    }
  }

  void _nextStep() {
    if (_currentStep == 0) {
      // Step 1: Validate license
      if (_licenseStatus == null || !_licenseStatus!.isValid) {
        _showTopNotice(_translateLabel(
            'A verified License Key or Active Free Trial is required to proceed.'));
        return;
      }
    } else if (_currentStep == 1) {
      // Step 2: Validate business name
      if (_bizNameCtrl.text.trim().isEmpty) {
        _showTopNotice(_translateLabel('Please enter Business / Store Name.'));
        return;
      }
      if (_selectedPresets.isEmpty) {
        _showTopNotice(_translateLabel(
            'Please select at least one Business Industry Preset.'));
        return;
      }
    } else if (_currentStep == 2) {
      // Step 3: Validate network inputs
      if (_deploymentMode == 'lan_secondary' &&
          _lanClientHostCtrl.text.trim().isEmpty) {
        _showTopNotice(_translateLabel(
            'Please provide Primary Server IP for LAN terminal mode.'));
        return;
      }
    }

    setState(() => _currentStep++);
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _isNarrow = constraints.maxWidth < 720;
            _isMobile = constraints.maxWidth < 500;
            _isCompact = constraints.maxWidth < 860;

            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: _isMobile ? 8 : (_isCompact ? 14 : 24),
                  vertical: _isMobile ? 8 : (_isCompact ? 14 : 24),
                ),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 880),
                  width: double.infinity,
                  padding: EdgeInsets.all(_isMobile
                      ? 12
                      : (_isNarrow ? 16 : (_isCompact ? 20 : 28))),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black12,
                          blurRadius: 28,
                          offset: Offset(0, 10))
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Header Branding
                      Row(
                        children: [
                          Container(
                            width: _isMobile ? 44 : 52,
                            height: _isMobile ? 44 : 52,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF4F46E5)
                                      .withValues(alpha: 0.18),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                              border: Border.all(
                                  color: const Color(0xFF4F46E5)
                                      .withValues(alpha: 0.25)),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.asset(
                                'assets/images/smartpos_icon.png',
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Smart POS',
                                      style: TextStyle(
                                        fontSize: _isMobile ? 18 : 22,
                                        fontWeight: FontWeight.w900,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                        letterSpacing: -0.5,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF4F46E5)
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: const Color(0xFF4F46E5)
                                                .withValues(alpha: 0.3)),
                                      ),
                                      child: const Text(
                                        'ENTERPRISE v2026',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F46E5),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Multi-Industry Commercial POS Ecosystem — Guided System Installation',
                                  style: TextStyle(
                                      fontSize: _isMobile ? 11 : 12,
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

                      // Responsive Step Progress Indicators
                      if (_isNarrow)
                        Column(
                          children: [
                            Row(
                              children: [
                                _stepPill(0, '1. License Lock',
                                    Icons.verified_user_rounded, isDark),
                                const SizedBox(width: 8),
                                _stepPill(1, '2. Business & Presets',
                                    Icons.storefront_rounded, isDark),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                _stepPill(2, '3. Topology & DB',
                                    Icons.hub_rounded, isDark),
                                const SizedBox(width: 8),
                                _stepPill(3, '4. Master Admin',
                                    Icons.admin_panel_settings_rounded, isDark),
                              ],
                            ),
                          ],
                        )
                      else
                        Row(
                          children: [
                            _stepPill(0, '1. License Lock',
                                Icons.verified_user_rounded, isDark),
                            const SizedBox(width: 8),
                            _stepPill(1, '2. Business & Presets',
                                Icons.storefront_rounded, isDark),
                            const SizedBox(width: 8),
                            _stepPill(2, '3. Topology & DB', Icons.hub_rounded,
                                isDark),
                            const SizedBox(width: 8),
                            _stepPill(3, '4. Master Admin',
                                Icons.admin_panel_settings_rounded, isDark),
                          ],
                        ),
                      const Divider(height: 32),

                      // Step Content Body
                      if (_isSeeding) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: CircularProgressIndicator(
                                      color: Color(0xFF4F46E5), strokeWidth: 4),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  _seedStatus,
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A)),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _primaryDbType == 'mysql'
                                      ? 'Please wait, enterprise MySQL configuration & table provisioning in progress...'
                                      : 'Please wait, high-speed database transaction in progress...',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.grey),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (_isInstallationComplete) ...[
                        _buildInstallationCompleteScreen(isDark),
                      ] else if (_currentStep == 0) ...[
                        _buildStep1License(isDark),
                      ] else if (_currentStep == 1) ...[
                        _buildStep2BusinessProfile(isDark),
                      ] else if (_currentStep == 2) ...[
                        _buildStep3Topology(isDark),
                      ] else ...[
                        _buildStep4Admin(isDark),
                      ],

                      // Bottom Action Buttons
                      if (!_isSeeding && !_isInstallationComplete) ...[
                        Divider(height: _isCompact ? 22 : 36),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (_currentStep > 0)
                              OutlinedButton.icon(
                                onPressed: _prevStep,
                                icon: Icon(Icons.arrow_back,
                                    size: _isCompact ? 14 : 16),
                                label: Text(_translateLabel('Back')),
                                style: OutlinedButton.styleFrom(
                                  padding: EdgeInsets.symmetric(
                                      horizontal: _isCompact ? 14 : 20,
                                      vertical: _isCompact ? 10 : 14),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10)),
                                ),
                              )
                            else
                              const SizedBox.shrink(),
                            ElevatedButton.icon(
                              onPressed: _currentStep == 3
                                  ? _completeInstallation
                                  : _nextStep,
                              icon: Icon(
                                  _currentStep == 3
                                      ? Icons.rocket_launch_rounded
                                      : Icons.arrow_forward,
                                  size: _isCompact ? 16 : 18),
                              label: Text(
                                _translateLabel(_currentStep == 3
                                    ? 'Complete Installation & Launch'
                                    : 'Continue to Next Step'),
                                style: TextStyle(
                                    fontSize: _isCompact ? 12 : 14,
                                    fontWeight: FontWeight.bold),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                foregroundColor: Colors.white,
                                padding: EdgeInsets.symmetric(
                                    horizontal: _isCompact ? 18 : 28,
                                    vertical: _isCompact ? 10 : 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                elevation: 2,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ================= STEP 1: Hardware-Bound License Activation =================
  Widget _buildStep1License(bool isDark) {
    final isValid = _licenseStatus != null && _licenseStatus!.isValid;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.security_rounded,
                color: Color(0xFF4F46E5), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _translateLabel(
                    'Step 1: Machine Hardware-Bound License Activation'),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _translateLabel(
              'Every system (Primary Server or Secondary LAN Terminal) requires an activated license cryptographically bound to this machine.'),
          style: TextStyle(
              fontSize: 13,
              color:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        ),
        const SizedBox(height: 20),

        // Machine Hardware ID Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.fingerprint_rounded,
                    color: Color(0xFF4F46E5), size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        _translateLabel(
                            'Detected Host Machine Hardware ID (HWID):'),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey)),
                    const SizedBox(height: 4),
                    SelectableText(
                      _hardwareId,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                          fontFamily: 'monospace'),
                    ),
                    if (_macAddress.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text('Physical MAC: $_macAddress',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey)),
                    ],
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _copyHardwareId,
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(_translateLabel('Copy HWID')),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // License Key Input
        _fieldLabel('Smart POS Activation Key *', isDark),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _licenseKeyCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g. QULOP-LFT-XXXX-XXXX or SPOS-YRL-...',
                  prefixIcon: const Icon(Icons.key_rounded, size: 20),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.paste_rounded, size: 18),
                    tooltip:
                        _translateLabel('Paste license key from clipboard'),
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) {
                        _licenseKeyCtrl.text =
                            QulopService.sanitizeKeyInput(data!.text!);
                        if (mounted) {
                          setState(() => _licenseError = null);
                        }
                      }
                    },
                  ),
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: (_) {
                  if (_licenseError != null) {
                    setState(() => _licenseError = null);
                  }
                },
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: _isVerifyingLicense
                  ? null
                  : () => _verifyLicenseKey(_licenseKeyCtrl.text),
              icon: _isVerifyingLicense
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.verified_rounded, size: 18),
              label: Text(_translateLabel('Verify & Activate')),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // One-Click Free Trial Alternative Button
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: _isVerifyingLicense ? null : _activateTrialKey,
                icon: const Icon(Icons.auto_awesome,
                    color: Color(0xFF4F46E5), size: 18),
                label: Text(_translateLabel(
                    'Activate Instant 30-Day Free Trial (Hardware Bound)')),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF4F46E5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
              Text(_translateLabel('No internet required for activation'),
                  style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.grey : const Color(0xFF64748B))),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // License Status / Verification Result Banner
        if (_licenseError != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.redAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded,
                    color: Colors.redAccent, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _licenseError!,
                    style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ] else if (isValid && _licenseStatus != null) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: const Color(0xFF10B981).withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: Color(0xFF10B981), size: 32),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            _licenseStatus!.tierLabel,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF10B981)),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(_translateLabel('HARDWARE BOUND'),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: _licenseStatus!.allowsHybridSync
                                  ? const Color(0xFF4F46E5)
                                  : const Color(0xFF475569),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _licenseStatus!.accessMode.toUpperCase(),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: _licenseStatus!.isFullFeatured
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFD97706),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              _licenseStatus!.packageTierLabel.toUpperCase(),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _licenseStatus!.isLifetime
                            ? 'Licensed to: ${_licenseStatus!.clientName ?? "Registered Customer"} • Lifetime Perpetual'
                            : 'Licensed to: ${_licenseStatus!.clientName ?? "Registered Customer"} • ${_licenseStatus!.remainingDays} days remaining',
                        style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF334155)),
                      ),
                      if (_licenseStatus!.expiryDate != null &&
                          !_licenseStatus!.isLifetime)
                        Text(
                          'Valid until: ${_licenseStatus!.expiryDate!.toIso8601String().split("T").first}',
                          style:
                              const TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ================= STEP 2: Business Profile & Industry Presets =================
  Future<void> _pickAndCacheLogo() async {
    if (_isPickingLogo) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isPickingLogo = true);
    try {
      final picked = await NativeFileHelper.pickBusinessLogo();
      if (!mounted || picked == null) return;
      Uint8List? bytes;
      try {
        bytes = await File(picked).readAsBytes();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _logoPath = picked;
        _logoPreviewBytes = bytes;
      });
    } finally {
      if (mounted) {
        setState(() => _isPickingLogo = false);
      }
    }
  }

  Widget _buildStep2BusinessProfile(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.storefront_rounded,
                color: Color(0xFF4F46E5), size: 20),
            const SizedBox(width: 8),
            Text(
              _translateLabel('Step 2: Business Profile & Industry Workflows'),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _translateLabel(
              'Select one or multiple industry presets to enable domain-specific POS workflows (barcodes, IMEI, solar BOM, restaurant KOT).'),
          style: TextStyle(
              fontSize: 13,
              color:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        ),
        const SizedBox(height: 20),

        // Business Profile Form with Logo Header
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Logo Picker Card
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _fieldLabel('Business Logo', isDark),
                Container(
                  width: 140,
                  height: 125,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: (_logoPreviewBytes != null &&
                              _logoPreviewBytes!.isNotEmpty) ||
                          (_logoPath != null &&
                              _logoPath!.isNotEmpty &&
                              File(_logoPath!).existsSync())
                      ? Stack(
                          alignment: Alignment.center,
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(6),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: (_logoPreviewBytes != null &&
                                        _logoPreviewBytes!.isNotEmpty)
                                    ? Image.memory(
                                        _logoPreviewBytes!,
                                        fit: BoxFit.contain,
                                        width: 128,
                                        height: 110,
                                        cacheWidth: 280,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(
                                          Icons.broken_image_outlined,
                                          size: 36,
                                          color: Colors.grey,
                                        ),
                                      )
                                    : Image.file(
                                        File(_logoPath!),
                                        fit: BoxFit.contain,
                                        width: 128,
                                        height: 110,
                                        cacheWidth: 280,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(
                                          Icons.broken_image_outlined,
                                          size: 36,
                                          color: Colors.grey,
                                        ),
                                      ),
                              ),
                            ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: InkWell(
                                onTap: () => setState(() {
                                  _logoPath = null;
                                  _logoPreviewBytes = null;
                                }),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Colors.redAccent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.close,
                                      size: 14, color: Colors.white),
                                ),
                              ),
                            ),
                          ],
                        )
                      : InkWell(
                          onTap: _isPickingLogo ? null : _pickAndCacheLogo,
                          borderRadius: BorderRadius.circular(12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_photo_alternate_outlined,
                                  size: 36,
                                  color: isDark
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF94A3B8)),
                              const SizedBox(height: 6),
                              Text(
                                _translateLabel('Upload Logo'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF4F46E5),
                                ),
                              ),
                              Text(
                                'PNG, JPG, WEBP',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: isDark
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                if ((_logoPreviewBytes != null &&
                        _logoPreviewBytes!.isNotEmpty) ||
                    (_logoPath != null &&
                        _logoPath!.isNotEmpty &&
                        File(_logoPath!).existsSync())) ...[
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: _isPickingLogo ? null : _pickAndCacheLogo,
                    icon: const Icon(Icons.edit, size: 12),
                    label: const Text('Change', style: TextStyle(fontSize: 11)),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(width: 16),

            // Store Name, Branch, NTN, and Phone
            Expanded(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('Business / Store Name *', isDark),
                            TextFormField(
                              controller: _bizNameCtrl,
                              decoration: const InputDecoration(
                                  hintText:
                                      'e.g. Al-Madina Super Store & Electronics',
                                  isDense: true),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('Branch / Outlet', isDark),
                            TextFormField(
                              controller: _branchCtrl,
                              decoration: const InputDecoration(
                                  hintText: 'e.g. Main Branch HQ',
                                  isDense: true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (_licenseStatus?.isFeatureLicensed(
                              BusinessSettings.moduleFiscalTax) ??
                          true) ...[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _fieldLabel('NTN / Tax ID', isDark),
                              TextFormField(
                                controller: _taxNumberCtrl,
                                decoration: const InputDecoration(
                                    hintText: 'e.g. NTN: 948102-1',
                                    isDense: true),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel('Contact Phone', isDark),
                            TextFormField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              inputFormatters: InputValidators.phoneFormatters,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              validator: (v) => InputValidators.phone(v),
                              decoration: const InputDecoration(
                                  hintText: '+92 300 1234567', isDense: true),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Quick Currency Presets for Fast Regional Onboarding
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in const [
              (
                code: 'PKR',
                symbol: 'Rs',
                label: 'Pakistani Rupee (PKR / Rs)',
                icon: FontAwesomeIcons.coins,
                accent: Color(0xFF4F46E5),
                lightBg: Color(0xFFEEF2FF),
              ),
              (
                code: 'SAR',
                symbol: 'SAR',
                label: 'Saudi Riyal (SAR)',
                icon: FontAwesomeIcons.coins,
                accent: Color(0xFFD97706),
                lightBg: Color(0xFFFEF3C7),
              ),
              (
                code: 'AED',
                symbol: 'AED',
                label: 'UAE Dirham (AED)',
                icon: FontAwesomeIcons.coins,
                accent: Color(0xFF0284C7),
                lightBg: Color(0xFFE0F2FE),
              ),
              (
                code: 'USD',
                symbol: '\$',
                label: 'US Dollar (USD / \$)',
                icon: FontAwesomeIcons.dollarSign,
                accent: Color(0xFF10B981),
                lightBg: Color(0xFFD1FAE5),
              ),
              (
                code: 'GBP',
                symbol: '£',
                label: 'British Pound (GBP / £)',
                icon: FontAwesomeIcons.sterlingSign,
                accent: Color(0xFF7C3AED),
                lightBg: Color(0xFFEDE9FE),
              ),
              (
                code: 'EUR',
                symbol: '€',
                label: 'Euro (EUR / €)',
                icon: FontAwesomeIcons.euroSign,
                accent: Color(0xFF0D9488),
                lightBg: Color(0xFFCCFBF1),
              ),
            ])
              ActionChip(
                avatar: FaIcon(
                  preset.icon,
                  size: 11,
                  color: (_currencyCodeCtrl.text == preset.code && isDark)
                      ? Colors.white
                      : preset.accent,
                ),
                label: Text(
                  preset.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _currencyCodeCtrl.text == preset.code
                        ? (isDark ? Colors.white : const Color(0xFF0F172A))
                        : (isDark
                            ? const Color(0xFFE2E8F0)
                            : const Color(0xFF334155)),
                  ),
                ),
                backgroundColor: _currencyCodeCtrl.text == preset.code
                    ? (isDark
                        ? preset.accent.withValues(alpha: 0.26)
                        : preset.lightBg)
                    : (isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF1F5F9)),
                side: BorderSide(
                  color: _currencyCodeCtrl.text == preset.code
                      ? preset.accent
                      : (isDark ? const Color(0xFF334155) : Colors.transparent),
                ),
                onPressed: () {
                  setState(() {
                    _currencySymCtrl.text = preset.symbol;
                    _currencyCodeCtrl.text = preset.code;
                    _selectedCurrency =
                        RegionalDataService.findCurrency(preset.code);
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Searchable Currency and Searchable Time Zone
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Searchable Currency Box
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: _fieldLabel('Official Currency *', isDark),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: InkWell(
                          onTap: () {
                            showDialog(
                              context: context,
                              builder: (_) => CurrencySearchDialog(
                                initialCode: _currencyCodeCtrl.text,
                                onSelected: (info) {
                                  setState(() {
                                    _selectedCurrency = info;
                                    _currencySymCtrl.text = info.symbol;
                                    _currencyCodeCtrl.text = info.code;
                                  });
                                },
                              ),
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.search,
                                  size: 14, color: Color(0xFF4F46E5)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _translateLabel('Search 130+ Currencies'),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF4F46E5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (_) => CurrencySearchDialog(
                          initialCode: _currencyCodeCtrl.text,
                          onSelected: (info) {
                            setState(() {
                              _selectedCurrency = info;
                              _currencySymCtrl.text = info.symbol;
                              _currencyCodeCtrl.text = info.code;
                            });
                          },
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF4F46E5)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const FaIcon(
                              FontAwesomeIcons.coins,
                              color: Color(0xFF4F46E5),
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF4F46E5)
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        _currencyCodeCtrl.text,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4F46E5),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Symbol: ${_currencySymCtrl.text}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _selectedCurrency?.name ??
                                      'Pakistani Rupee (Pakistan)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down,
                              color: Color(0xFF4F46E5)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),

            // Searchable Timezone Box
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: _fieldLabel('Regional Time Zone *', isDark),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: InkWell(
                          onTap: () {
                            showDialog(
                              context: context,
                              builder: (_) => TimeZoneSearchDialog(
                                initialId: _timeZone,
                                onSelected: (tz) {
                                  setState(() {
                                    _timeZone = tz.id;
                                  });
                                },
                              ),
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.search,
                                  size: 14, color: Color(0xFF0284C7)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _translateLabel('Search 80+ Timezones'),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0284C7),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (_) => TimeZoneSearchDialog(
                          initialId: _timeZone,
                          onSelected: (tz) {
                            setState(() {
                              _timeZone = tz.id;
                            });
                          },
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(Icons.schedule,
                                size: 18, color: Color(0xFF0284C7)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _timeZone,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.bold,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F172A),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0284C7)
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        RegionalDataService.findTimeZone(
                                                    _timeZone)
                                                ?.offset ??
                                            'GMT+5',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0284C7),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  RegionalDataService.findTimeZone(_timeZone)
                                          ?.city ??
                                      _timeZone,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down,
                              color: Color(0xFF0284C7)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Primary Language & Secondary Language Configuration (Respects License Language Mode)
        Builder(
          builder: (context) {
            final licenseAllowsMultiLang =
                _licenseStatus?.allowsMultiLanguage ?? true;
            final moduleMultiLangActive = licenseAllowsMultiLang &&
                _selectedCommercialModules
                    .contains(BusinessSettings.moduleMultiLanguage);
            final activeLangOption =
                PosLocalization.supportedLanguages.firstWhere(
              (l) => l.code == _primaryLanguage,
              orElse: () => PosLocalization.supportedLanguages.first,
            );

            if (!licenseAllowsMultiLang) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.language,
                          color: Color(0xFF10B981), size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Software Language', isDark),
                          Text(
                            '${activeLangOption.name} (${activeLangOption.nativeName}) — Single-language license',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'LICENSED',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Row 1: Primary Language
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(Icons.language,
                            color: Color(0xFF10B981), size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _fieldLabel('Primary Language', isDark),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'Main',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _primaryLanguage == 'en' && moduleMultiLangActive
                                  ? 'Default system language. Secondary language can optionally be enabled.'
                                  : 'Pure single-language mode: 100% of menus, screens, and receipts will run in this language.',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SmartMenuDropdown<String>(
                        value: _primaryLanguage,
                        items: PosLocalization.supportedLanguages
                            .map((l) => l.code)
                            .toList(),
                        compact: true,
                        isExpanded: false,
                        menuMinWidth: 210,
                        textStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                        labelBuilder: (code) {
                          final lang =
                              PosLocalization.supportedLanguages.firstWhere(
                            (l) => l.code == code,
                            orElse: () =>
                                PosLocalization.supportedLanguages.first,
                          );
                          return '${lang.name} (${lang.nativeName})';
                        },
                        onChanged: (val) {
                          setState(() {
                            _primaryLanguage = val;
                            _totalInWordsLanguage = val;
                            // If primary is NOT english, strictly disable secondary language!
                            if (_primaryLanguage != 'en') {
                              _enableSecondaryLanguage = false;
                            }
                          });
                        },
                      ),
                    ],
                  ),
                  if (_primaryLanguage == 'en' && moduleMultiLangActive) ...[
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    // Secondary Language Toggle (Optional, English removed from options)
                    Row(
                      children: [
                        Checkbox(
                          value: _enableSecondaryLanguage,
                          activeColor: const Color(0xFF4F46E5),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4)),
                          onChanged: (val) {
                            setState(
                                () => _enableSecondaryLanguage = val ?? false);
                          },
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setState(() => _enableSecondaryLanguage =
                                  !_enableSecondaryLanguage);
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Enable Secondary Language (Optional)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: _enableSecondaryLanguage
                                            ? const Color(0xFF4F46E5)
                                                .withValues(alpha: 0.12)
                                            : (isDark
                                                ? Colors.white10
                                                : const Color(0xFFF1F5F9)),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        _enableSecondaryLanguage
                                            ? 'Active'
                                            : 'Unchecked (Clean UI)',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: _enableSecondaryLanguage
                                              ? const Color(0xFF4F46E5)
                                              : (isDark
                                                  ? Colors.white54
                                                  : Colors.black45),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  _enableSecondaryLanguage
                                      ? 'Display bilingual labels and secondary translations on receipts'
                                      : 'When unchecked, only primary language is shown across the app',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_enableSecondaryLanguage) ...[
                          const SizedBox(width: 10),
                          SmartMenuDropdown<String>(
                            value: _secondaryLanguage != 'en'
                                ? _secondaryLanguage
                                : 'ur',
                            items: PosLocalization.secondaryLanguageOptions
                                .map((l) => l.code)
                                .toList(),
                            compact: true,
                            isExpanded: false,
                            menuMinWidth: 210,
                            textStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                            labelBuilder: (code) {
                              final lang = PosLocalization
                                  .secondaryLanguageOptions
                                  .firstWhere(
                                (l) => l.code == code,
                                orElse: () => PosLocalization
                                    .secondaryLanguageOptions.first,
                              );
                              return '${lang.name} (${lang.nativeName})';
                            },
                            onChanged: (val) =>
                                setState(() => _secondaryLanguage = val),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        SizedBox(height: _isCompact ? 10 : 14),

        // Contact Email and Address
        Row(
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Contact Email', isDark),
                  TextFormField(
                    controller: _emailCtrl,
                    decoration: const InputDecoration(
                        hintText: 'admin@smartpos.com', isDense: true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Physical Address', isDark),
                  TextFormField(
                    controller: _addressCtrl,
                    decoration: const InputDecoration(
                        hintText: 'Commercial Plaza, Sector 4, Main Boulevard',
                        isDense: true),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        _fieldLabel('Receipt Footer Note', isDark),
        TextFormField(
          controller: _receiptFooterCtrl,
          decoration: const InputDecoration(
              hintText: 'Thank you for your business! Please visit again.',
              isDense: true),
        ),
        const SizedBox(height: 24),

        // Industry Presets Dropdown Selector (Single Exclusive Selection from all 16 supported models)
        Row(
          children: [
            const Icon(Icons.business_center_rounded,
                color: Color(0xFF4F46E5), size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _translateLabel(
                    'Select Business Industry Model (16 Supported Industries):'),
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A)),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.3)),
              ),
              child: Text(
                _translateLabel('1 Business Model At A Time'),
                style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF10B981)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Dropdown Form Field for All 16 Business Models
        SmartMenuDropdown<String>(
          value: allSupportedIndustries.any((i) => i.key == _selectedPreset)
              ? _selectedPreset
              : 'universal',
          items: allSupportedIndustries.map((i) => i.key).toList(),
          decoration: InputDecoration(
            labelText: 'Business Industry / Domain Preset *',
            isDense: true,
            filled: true,
            fillColor:
                isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            prefixIcon:
                const Icon(Icons.category_rounded, color: Color(0xFF4F46E5)),
          ),
          labelBuilder: (key) {
            final ind = allSupportedIndustries.firstWhere(
              (i) => i.key == key,
              orElse: () => allSupportedIndustries.first,
            );
            return ind.title;
          },
          selectedBuilder: (ctx, key) {
            final ind = allSupportedIndustries.firstWhere(
              (i) => i.key == key,
              orElse: () => allSupportedIndustries.first,
            );
            return Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ind.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: FaIcon(ind.icon, size: 13, color: ind.color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    ind.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: ind.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    ind.category,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: ind.color),
                  ),
                ),
              ],
            );
          },
          itemBuilder: (ctx, key, _) {
            final ind = allSupportedIndustries.firstWhere(
              (i) => i.key == key,
              orElse: () => allSupportedIndustries.first,
            );
            return Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ind.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: FaIcon(ind.icon, size: 13, color: ind.color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    ind.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: ind.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    ind.category,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: ind.color),
                  ),
                ),
              ],
            );
          },
          onChanged: (val) => _selectPreset(val),
        ),
        const SizedBox(height: 12),

        // Selected Business Features Banner
        _buildSelectedIndustryPreviewCard(isDark),
        const SizedBox(height: 16),

        // Optional Commercial Modules Customization (Strictly scoped to modules enabled in the license)
        Builder(
          builder: (context) {
            final licensedCatalog = _optionalFeatureCatalog
                .where((feat) =>
                    _licenseStatus?.isFeatureLicensed(feat['id']!) ?? true)
                .toList();
            if (licensedCatalog.isEmpty) {
              return const SizedBox.shrink();
            }
            return Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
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
                          const Icon(Icons.extension_rounded,
                              color: Color(0xFF4F46E5), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _translateLabel(
                                  'Licensed Feature Modules (Toggle Active Modules)'),
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A)),
                            ),
                          ),
                          Text(
                            '${_selectedCommercialModules.where((id) => licensedCatalog.any((f) => f['id'] == id)).length}/${licensedCatalog.length} Active',
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF10B981)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _translateLabel(
                            'Only modules included in your software license are shown below. Uncheck any licensed module you do not want active yet.'),
                        style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: licensedCatalog.map((feat) {
                          final fId = feat['id']!;
                          final fLabel = feat['label']!;
                          final isSelected =
                              _selectedCommercialModules.contains(fId);
                          return FilterChip(
                            selected: isSelected,
                            label: Text(
                              fLabel,
                              style: TextStyle(
                                fontSize: 11,
                                color: isSelected
                                    ? const Color(0xFF4F46E5)
                                    : (isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF475569)),
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selectedColor:
                                const Color(0xFF4F46E5).withValues(alpha: 0.14),
                            checkmarkColor: const Color(0xFF4F46E5),
                            onSelected: (val) {
                              setState(() {
                                if (val) {
                                  _selectedCommercialModules.add(fId);
                                } else {
                                  _selectedCommercialModules.remove(fId);
                                  if (fId ==
                                      BusinessSettings.moduleMultiLanguage) {
                                    _enableSecondaryLanguage = false;
                                  }
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            );
          },
        ),

        // Sample Data Seed Option
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: _seedSampleData
                ? (isDark ? const Color(0xFF1E1B4B) : const Color(0xFFEEF2FF))
                : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _seedSampleData
                  ? const Color(0xFF6366F1)
                  : (isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1)),
              width: _seedSampleData ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Checkbox(
                value: _seedSampleData,
                onChanged: (val) =>
                    setState(() => _seedSampleData = val ?? false),
                activeColor: const Color(0xFF4F46E5),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _translateLabel(
                                'Pre-load Starter Products, Categories & Suppliers'),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _translateLabel('RECOMMENDED'),
                            style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF10B981)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _translateLabel(
                          'Seeds realistic merchandise, units, and vendor contacts for your selected business so the POS is immediately ready for sales and testing.'),
                      style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedIndustryPreviewCard(bool isDark) {
    final ind = allSupportedIndustries.firstWhere(
      (i) => i.key == _selectedPreset,
      orElse: () => allSupportedIndustries.first,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ind.color.withValues(alpha: 0.4), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: ind.color.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: ind.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: FaIcon(ind.icon, color: ind.color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ind.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: ind.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _translateLabel('ACTIVE EXCLUSIVE'),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          color: ind.color,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  ind.features,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF475569),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ================= STEP 3: Network Topology & Hybrid Database Engine =================
  Widget _buildStep3Topology(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.hub_rounded, color: Color(0xFF4F46E5), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _translateLabel(
                    'Step 3: Network Topology & Hybrid Database Engine'),
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _translateLabel(
              'Select how this Smart POS machine interacts with your store network (Server, LAN Terminal, or Cloud Hybrid).'),
          style: TextStyle(
              fontSize: 13,
              color:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        ),
        const SizedBox(height: 20),

        // Topology Mode Cards (Strictly filtered by active license)
        Builder(
          builder: (context) {
            final isSecondaryOnly = _licenseStatus?.isSecondaryLicense == true;
            final allowLan = isSecondaryOnly ||
                (_licenseStatus?.isFeatureLicensed(
                        BusinessSettings.moduleLanMultiPc) ??
                    true);
            final allowHybrid = !isSecondaryOnly &&
                (_licenseStatus?.allowsHybridSync ?? false) &&
                (_licenseStatus
                        ?.isFeatureLicensed(BusinessSettings.moduleCloudSync) ??
                    false);
            return Row(
              children: [
                if (!isSecondaryOnly)
                  Expanded(
                    child: _topologyModeCard(
                      mode: 'offline_server',
                      title: 'Mode 1: Offline Primary Server',
                      badge: 'Default / Recommended',
                      desc: allowLan
                          ? 'Runs locally on this PC using high-speed MySQL/SQLite. Hosts embedded REST/WebSocket API server for LAN terminals and Mobile Apps.'
                          : 'Runs locally on this PC using high-speed MySQL/SQLite in standalone offline mode.',
                      icon: Icons.dns_rounded,
                      isDark: isDark,
                    ),
                  ),
                if (allowLan) ...[
                  if (!isSecondaryOnly) const SizedBox(width: 12),
                  Expanded(
                    child: _topologyModeCard(
                      mode: 'lan_secondary',
                      title: isSecondaryOnly
                          ? 'Mode 2: Secondary LAN Terminal (Required)'
                          : 'Mode 2: Offline LAN Secondary',
                      badge: isSecondaryOnly
                          ? 'Primary Server Required'
                          : 'Client Terminal',
                      desc:
                          'Connects over local Wi-Fi / Ethernet to Primary Server PC and automatically inherits Primary Server license features & restrictions.',
                      icon: Icons.computer_rounded,
                      isDark: isDark,
                    ),
                  ),
                ],
                if (allowHybrid) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _topologyModeCard(
                      mode: 'cloud_hybrid',
                      title: _licenseStatus?.allowsOnlineApi == true
                          ? 'Mode 3: Full Online / Cloud API'
                          : 'Mode 3: Online Cloud-Synced (Hybrid)',
                      badge: _licenseStatus?.allowsOnlineApi == true
                          ? 'Full Online License'
                          : 'Hybrid License Active',
                      desc:
                          'Syncs with remote webpixels.net cloud backend & Android Owner App. Works offline with SQLite queue and auto-syncs when online.',
                      icon: Icons.cloud_sync_rounded,
                      isDark: isDark,
                      enabled: true,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        // Mode-Specific Details
        if (_deploymentMode == 'offline_server' &&
            (_licenseStatus
                    ?.isFeatureLicensed(BusinessSettings.moduleLanMultiPc) ??
                true)) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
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
                    const Icon(Icons.check_circle_outline,
                        color: Color(0xFF10B981), size: 18),
                    const SizedBox(width: 8),
                    Text(
                        _translateLabel(
                            'Primary Server & Mobile REST API Server Configuration'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Local Embedded API Server Port', isDark),
                          TextFormField(
                            controller: _serverPortCtrl,
                            decoration: const InputDecoration(
                                hintText: '8080', isDense: true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Text(
                          _translateLabel(
                              'LAN Secondary Terminals & the Flutter Mobile App on the same Wi-Fi will connect to this PC'),
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ] else if (_deploymentMode == 'lan_secondary') ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_translateLabel('Connect to Primary Server Machine:'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Primary Server Local IP *', isDark),
                          TextFormField(
                            controller: _lanClientHostCtrl,
                            decoration: const InputDecoration(
                                hintText: '192.168.1.100', isDense: true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('API Port', isDark),
                          TextFormField(
                            controller: _lanClientPortCtrl,
                            decoration: const InputDecoration(
                                hintText: '8080', isDense: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_translateLabel('Cloud Sync Server Configuration:'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Remote Cloud API URL *', isDark),
                          TextFormField(
                            controller: _cloudUrlCtrl,
                            decoration: const InputDecoration(
                                hintText: 'https://api.smartpos.com/api',
                                isDense: true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Branch ID', isDark),
                          TextFormField(
                            controller: _cloudBranchIdCtrl,
                            decoration: const InputDecoration(
                                hintText: '1', isDense: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _fieldLabel('Cloud API Secret Key', isDark),
                TextFormField(
                  controller: _cloudApiKeyCtrl,
                  decoration: const InputDecoration(
                      hintText: 'Bearer token or API Secret Key',
                      isDense: true),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 20),

        // Primary Central Database Selection (Admin Choice)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.storage_rounded,
                      color: Color(0xFF4F46E5), size: 20),
                  const SizedBox(width: 8),
                  Text(
                    _translateLabel(
                        'Primary Central Database Engine (Admin Choice)'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _translateLabel(
                    'Choose MySQL or PostgreSQL as the central enterprise database. SQLite is always active locally for instant offline transactions and auto-syncs when the primary server is reached.'),
                style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),

              // 3 Engine Selector Cards (Responsive)
              LayoutBuilder(
                builder: (context, dbConstraints) {
                  final isDbStack = dbConstraints.maxWidth < 620;

                  final mysqlCard = _dbEngineSelectorCard(
                    type: 'mysql',
                    title: 'MySQL / MariaDB',
                    badge: 'Built-in • Recommended',
                    port: '3307',
                    color: const Color(0xFF0284C7),
                    isDark: isDark,
                  );
                  final postgresCard = _dbEngineSelectorCard(
                    type: 'postgresql',
                    title: 'PostgreSQL',
                    badge: 'Enterprise',
                    port: '5432',
                    color: const Color(0xFF3B82F6),
                    isDark: isDark,
                  );
                  final sqliteCard = _dbEngineSelectorCard(
                    type: 'sqlite',
                    title: 'SQLite Standalone',
                    badge: 'Local Embedded',
                    port: 'Embedded',
                    color: const Color(0xFF10B981),
                    isDark: isDark,
                  );

                  if (isDbStack) {
                    return Column(
                      children: [
                        mysqlCard,
                        const SizedBox(height: 10),
                        postgresCard,
                        const SizedBox(height: 10),
                        sqliteCard,
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: mysqlCard),
                      const SizedBox(width: 12),
                      Expanded(child: postgresCard),
                      const SizedBox(width: 12),
                      Expanded(child: sqliteCard),
                    ],
                  );
                },
              ),

              if (_primaryDbType != 'sqlite') ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Primary Database Host / IP', isDark),
                          TextFormField(
                            controller: _lanHostCtrl,
                            decoration: const InputDecoration(
                                hintText: 'localhost or 192.168.1.100',
                                isDense: true),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Port', isDark),
                          TextFormField(
                            controller: _lanPortCtrl,
                            decoration: InputDecoration(
                              hintText: _primaryDbType == 'postgresql'
                                  ? '5432'
                                  : '3307',
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Database Name', isDark),
                          TextFormField(
                            controller: _lanDbNameCtrl,
                            decoration: const InputDecoration(
                                hintText: 'smartpos', isDense: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('DB Username', isDark),
                          TextFormField(
                            controller: _lanDbUserCtrl,
                            decoration: InputDecoration(
                              hintText: _primaryDbType == 'postgresql'
                                  ? 'postgres'
                                  : 'root',
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('DB Password', isDark),
                          TextFormField(
                            controller: _lanDbPassCtrl,
                            obscureText: _obscureLanDbPass,
                            decoration: InputDecoration(
                              hintText: 'Leave empty if no password',
                              isDense: true,
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_lanDbPassCtrl.text.isNotEmpty)
                                    IconButton(
                                      tooltip: PosLocalization.tr(
                                          'Clear password for Laragon / XAMPP default root'),
                                      icon: const Icon(Icons.backspace_outlined,
                                          size: 16, color: Colors.orange),
                                      onPressed: () {
                                        setState(() {
                                          _lanDbPassCtrl.clear();
                                        });
                                      },
                                    ),
                                  IconButton(
                                    icon: Icon(
                                      _obscureLanDbPass
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _obscureLanDbPass = !_obscureLanDbPass;
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _translateLabel(
                            'Tip: SmartPOS Built-in MySQL auto-starts on port 3307 (leave password empty — auto-secured). For external Laragon / XAMPP, use port 3306.'),
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    if (_lanDbPassCtrl.text.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _lanDbPassCtrl.clear();
                          });
                        },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: Colors.orange.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.clear,
                                  size: 12, color: Colors.orange),
                              const SizedBox(width: 4),
                              Text(
                                _translateLabel('Clear for Laragon'),
                                style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.orange),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],

              const SizedBox(height: 16),
              // Architecture Resilience Callout
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: isDark ? 0.15 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.sync_rounded,
                        color: Color(0xFF10B981), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _translateLabel(
                                'Offline-First Local SQLite Sync Guarantee'),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _translateLabel(
                                'All point-of-sale transactions write to SQLite locally first. Even if your central database server or network is temporarily down, cashiers can continue billing without interruption.'),
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.35,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF475569),
                            ),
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

        const SizedBox(height: 16),

        // Test Connection Action
        Row(
          children: [
            ElevatedButton.icon(
              onPressed: _isTestingConnection ? null : _testNetworkConnection,
              icon: _isTestingConnection
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.network_check_rounded, size: 18),
              label: Text(_primaryDbType == 'sqlite'
                  ? 'Check Local Engine'
                  : 'Test $_primaryDbType Connection'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(width: 16),
            if (_connectionTestResult != null)
              Expanded(
                child: Text(
                  _connectionTestResult!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: (_connectionSuccess == true)
                        ? const Color(0xFF10B981)
                        : Colors.orangeAccent,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _dbEngineSelectorCard({
    required String type,
    required String title,
    required String badge,
    required String port,
    required Color color,
    required bool isDark,
  }) {
    final isSelected = _primaryDbType == type;
    return InkWell(
      onTap: () => _changePrimaryDbType(type),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: isDark ? 0.25 : 0.1)
              : (isDark ? const Color(0xFF1E293B) : Colors.white),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? color
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: isSelected
                          ? color
                          : (isDark ? Colors.white : const Color(0xFF0F172A)),
                    ),
                  ),
                ),
                if (isSelected)
                  Icon(Icons.check_circle_rounded, color: color, size: 16),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: color),
                  ),
                ),
                Text(
                  'Port: $port',
                  style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _topologyModeCard({
    required String mode,
    required String title,
    required String badge,
    required String desc,
    required IconData icon,
    required bool isDark,
    bool enabled = true,
  }) {
    final isSelected = _deploymentMode == mode;

    return InkWell(
      onTap: enabled
          ? () => setState(() {
                _deploymentMode = mode;
                _connectionTestResult = null;
              })
          : () {
              _showTopNotice(
                _translateLabel(
                    'This deployment mode requires a Hybrid or Full Online license key from your software provider.'),
                backgroundColor: Colors.orange,
              );
            },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        height: 170,
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                  ? const Color(0xFF1E1B4B).withValues(alpha: 0.6)
                  : const Color(0xFFEEF2FF))
              : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF4F46E5)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isSelected ? 2.0 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon,
                    color: isSelected ? const Color(0xFF4F46E5) : Colors.grey,
                    size: 22),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF4F46E5)
                        : Colors.grey.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? Colors.white : Colors.grey,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isSelected
                    ? const Color(0xFF4F46E5)
                    : (isDark ? Colors.white : const Color(0xFF0F172A)),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                desc,
                style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    height: 1.3),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ================= STEP 4: Super Admin Account Creation =================
  Widget _buildStep4Admin(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.admin_panel_settings_rounded,
                color: Color(0xFF4F46E5), size: 20),
            const SizedBox(width: 8),
            Text(
              _translateLabel('Step 4: Super Admin Master Credentials'),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _translateLabel(
              'Create the sole initial owner/superadmin account. Passwords are hashed using Argon2id with a unique per-user random salt before saving.'),
          style: TextStyle(
              fontSize: 13,
              color:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Admin Full Name *', isDark),
                  TextFormField(
                    controller: _adminNameCtrl,
                    decoration: const InputDecoration(
                        hintText: 'e.g. Irfan Khan',
                        prefixIcon: Icon(Icons.person, size: 18),
                        isDense: true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Master Username *', isDark),
                  TextFormField(
                    controller: _adminUserCtrl,
                    inputFormatters: InputValidators.usernameFormatters,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: InputValidators.username,
                    decoration: const InputDecoration(
                        hintText: 'e.g. admin / owner',
                        prefixIcon: Icon(Icons.alternate_email, size: 18),
                        isDense: true),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Email Address', isDark),
                  TextFormField(
                    controller: _adminEmailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    inputFormatters: InputValidators.emailFormatters,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (v) => InputValidators.email(v),
                    decoration: const InputDecoration(
                        hintText: 'admin@smartpos.com',
                        prefixIcon: Icon(Icons.email, size: 18),
                        isDense: true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Mobile Number', isDark),
                  TextFormField(
                    controller: _adminPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: InputValidators.phoneFormatters,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (v) => InputValidators.phone(v),
                    decoration: const InputDecoration(
                        hintText: '+92 300 1234567',
                        prefixIcon: Icon(Icons.phone, size: 18),
                        isDense: true),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Master Password *', isDark),
                  TextFormField(
                    controller: _adminPassCtrl,
                    obscureText: _obscurePass,
                    decoration: InputDecoration(
                      hintText: 'Enter strong password',
                      prefixIcon: const Icon(Icons.lock, size: 18),
                      suffixIcon: IconButton(
                        icon: Icon(
                            _obscurePass
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 18),
                        onPressed: () =>
                            setState(() => _obscurePass = !_obscurePass),
                      ),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('Confirm Master Password *', isDark),
                  TextFormField(
                    controller: _adminConfirmPassCtrl,
                    obscureText: _obscureConfirmPass,
                    decoration: InputDecoration(
                      hintText: 'Confirm password',
                      prefixIcon: const Icon(Icons.lock_outline, size: 18),
                      suffixIcon: IconButton(
                        icon: Icon(
                            _obscureConfirmPass
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 18),
                        onPressed: () => setState(
                            () => _obscureConfirmPass = !_obscureConfirmPass),
                      ),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.shield_rounded,
                  color: Color(0xFF10B981), size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _translateLabel(
                      'Security Shield Active: Passwords are protected with Argon2id + unique random salt and stored credentials are encrypted with AES-256-GCM.'),
                  style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF047857),
                      fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ================= UI Helper Widgets =================
  Widget _stepPill(int step, String label, IconData icon, bool isDark) {
    final isActive = !_isInstallationComplete && _currentStep == step;
    final isDone = _isInstallationComplete || _currentStep > step;
    final translatedLabel = _translateLabel(label);

    return Expanded(
      child: InkWell(
        onTap: () {
          // Allow jumping back to earlier steps only before completion
          if (!_isInstallationComplete && step < _currentStep) {
            setState(() => _currentStep = step);
          }
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(
              vertical: _isCompact ? 7 : 10, horizontal: _isCompact ? 6 : 8),
          decoration: BoxDecoration(
            color: isActive
                ? const Color(0xFF4F46E5)
                : isDone
                    ? const Color(0xFF10B981).withValues(alpha: 0.15)
                    : (isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF4F46E5)
                  : isDone
                      ? const Color(0xFF10B981)
                      : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isDone ? Icons.check_circle_rounded : icon,
                size: _isCompact ? 13 : 16,
                color: isActive
                    ? Colors.white
                    : isDone
                        ? const Color(0xFF10B981)
                        : (isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
              ),
              SizedBox(width: _isCompact ? 4 : 6),
              Flexible(
                child: Text(
                  translatedLabel,
                  style: TextStyle(
                    fontSize: _isCompact ? 10 : 11,
                    fontWeight: FontWeight.bold,
                    color: isActive
                        ? Colors.white
                        : isDone
                            ? const Color(0xFF10B981)
                            : (isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInstallationCompleteScreen(bool isDark) {
    final primaryType = _selectedPreset
        .replaceAll('preset_', '')
        .replaceAll('_', ' ')
        .toUpperCase();
    final dbModeStr = _primaryDbType == 'mysql'
        ? 'Enterprise Primary Server (MySQL: ${_lanDbNameCtrl.text.trim()} @ ${_lanHostCtrl.text.trim()}:${_lanPortCtrl.text.trim()})'
        : 'High-Speed Embedded SQLite Database Engine';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Success Icon Badge
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF10B981).withValues(alpha: 0.12),
              border: Border.all(color: const Color(0xFF10B981), width: 3),
            ),
            child: const Center(
              child: Icon(Icons.check_circle_rounded,
                  color: Color(0xFF10B981), size: 46),
            ),
          ),
          const SizedBox(height: 16),

          Text(
            _translateLabel('Installation & Setup Completed!'),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
              letterSpacing: -0.5,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            _translateLabel(
                'System installation and database configuration completed successfully.'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),

          // Summary details card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                _buildSummaryRow(
                  icon: Icons.storefront_rounded,
                  label: 'Store / Business Name',
                  value: _bizNameCtrl.text.trim().isNotEmpty
                      ? _bizNameCtrl.text.trim()
                      : 'Smart POS Retail',
                  isDark: isDark,
                ),
                const Divider(height: 18),
                _buildSummaryRow(
                  icon: Icons.category_rounded,
                  label: 'Industry Profile',
                  value: '$primaryType Presets & Modules',
                  isDark: isDark,
                ),
                const Divider(height: 18),
                _buildSummaryRow(
                  icon: Icons.dns_rounded,
                  label: 'Database Engine',
                  value: dbModeStr,
                  isDark: isDark,
                ),
                const Divider(height: 18),
                _buildSummaryRow(
                  icon: Icons.inventory_2_rounded,
                  label: 'Commercial Catalog',
                  value: _seedSampleData
                      ? 'Starter products, categories & suppliers pre-loaded'
                      : 'Clean blank database initialized',
                  isDark: isDark,
                ),
                const Divider(height: 18),
                _buildSummaryRow(
                  icon: Icons.admin_panel_settings_rounded,
                  label: 'Master Admin Username',
                  value: _adminUserCtrl.text.trim().isNotEmpty
                      ? _adminUserCtrl.text.trim()
                      : '(required)',
                  isDark: isDark,
                  isHighlight: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Security Login Instructions Notice
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: const Color(0xFF4F46E5).withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded,
                    color: Color(0xFF4F46E5), size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _translateLabel('Direct Login Bypassed for Security'),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Color(0xFF4F46E5)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _translateLabel(
                            'Please click below to navigate to the official Login Screen and authenticate using your new administrator credentials.'),
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFFCBD5E1)
                                : const Color(0xFF475569)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Proceed to Login Button
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: () {
                AuthService.currentUserNotifier.value = null;
                final targetSettings = (_finalizedSettings ?? widget.settings)
                    .copyWith(isConfigured: true);
                widget.onSetupComplete(targetSettings);
              },
              icon: const Icon(Icons.login_rounded, size: 20),
              label: Text(
                _translateLabel('Proceed to Login Screen'),
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
    bool isHighlight = false,
  }) {
    return Row(
      children: [
        Icon(icon,
            size: 18,
            color: isHighlight
                ? const Color(0xFF4F46E5)
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B))),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
              fontSize: 12,
              color:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isHighlight ? FontWeight.bold : FontWeight.w600,
              color: isHighlight
                  ? const Color(0xFF4F46E5)
                  : (isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  String _translateLabel(String label) {
    return PosLocalization.tr(
      label,
      primaryOverride: _primaryLanguage,
      secondaryOverride: _secondaryLanguage,
      enableSecondaryOverride:
          _primaryLanguage == 'en' ? _enableSecondaryLanguage : false,
    );
  }

  Widget _fieldLabel(String label, bool isDark) {
    final translated = _translateLabel(label);
    return Padding(
      padding: EdgeInsets.only(bottom: _isCompact ? 4 : 6),
      child: Text(
        translated,
        style: TextStyle(
          fontSize: _isCompact ? 11 : 12,
          fontWeight: FontWeight.bold,
          color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
        ),
      ),
    );
  }
}
