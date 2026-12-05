import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import '../repositories/base_repository.dart';
import 'app_logger.dart';
import 'database_service.dart';
import 'local_api_service.dart';
import 'qulop_service.dart';

/// Coordinates real-time LAN multi-counter synchronization between:
/// - Salesman Counters (Secondary LAN Terminals generating bills/tokens & querying live stock)
/// - Main Payment Counter / Primary PC (hosting the authoritative DB + WebSocket broadcast hub)
class LanRealtimeService {
  static LanRealtimeService? _instance;
  static LanRealtimeService get instance =>
      _instance ??= LanRealtimeService._();

  LanRealtimeService._();

  final String clientId =
      'lan_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(0x7FFFFFFF)}';

  final StreamController<Map<String, dynamic>> _eventController =
      StreamController<Map<String, dynamic>>.broadcast();
  final ValueNotifier<bool> wsConnected = ValueNotifier<bool>(false);
  final ValueNotifier<int> pendingDraftsCount = ValueNotifier<int>(0);

  Stream<Map<String, dynamic>> get events => _eventController.stream;

  BusinessSettings? _settings;
  WebSocket? _socket;
  Timer? _reconnectTimer;
  bool _disposed = false;
  int _reconnectAttempts = 0;

  String get _host => _settings?.serverHost.trim().isNotEmpty == true
      ? _settings!.serverHost.trim()
      : '127.0.0.1';
  int get _port => (_settings?.serverPort ?? 8080) > 0
      ? (_settings?.serverPort ?? 8080)
      : 8080;
  String get _apiKey => _settings?.syncApiKey.trim() ?? '';

  /// Configures the client according to [settings].
  /// Connects WebSocket when running as a Secondary LAN Terminal (`lan_client`).
  Future<void> configure(BusinessSettings settings,
      {bool autoConnectInTest = false}) async {
    final prevHost = _host;
    final prevPort = _port;
    final prevKey = _apiKey;
    _settings = settings;
    _disposed = false;

    if (settings.isLanSecondaryTerminal &&
        settings.serverHost.trim().isNotEmpty) {
      if (!autoConnectInTest &&
          Platform.environment.containsKey('FLUTTER_TEST')) {
        return;
      }
      final nextHost = settings.serverHost.trim();
      final nextPort = settings.serverPort > 0 ? settings.serverPort : 8080;
      final nextKey = settings.syncApiKey.trim();
      if (_socket != null &&
          wsConnected.value &&
          prevHost == nextHost &&
          prevPort == nextPort &&
          prevKey == nextKey) {
        return;
      }
      await connectToPrimary(
        host: nextHost,
        port: nextPort,
        apiKey: nextKey,
      );
    } else {
      await disconnectClient();
    }
  }

  /// Broadcasts an event raised locally on the Primary PC to in-process listeners.
  void notifyLocalEvent(String type, Map<String, dynamic> data) {
    final evt = <String, dynamic>{
      'type': type,
      'timestamp': DateTime.now().toIso8601String(),
      'data': data,
    };
    if (!_eventController.isClosed) {
      _eventController.add(evt);
    }
    if (type == 'drafts_updated') {
      unawaited(refreshPendingCount());
    }
  }

  /// Refreshes the held/counter queue count from Primary LAN server (if secondary) or local DB.
  Future<int> refreshPendingCount() async {
    try {
      if (_settings?.isLanSecondaryTerminal == true &&
          _settings!.serverHost.trim().isNotEmpty) {
        final remoteDrafts = await fetchCounterDrafts();
        pendingDraftsCount.value = remoteDrafts.length;
        return remoteDrafts.length;
      }
      final db = DatabaseService.instanceOrNull;
      if (db != null) {
        final local = await db.getParkedSales();
        pendingDraftsCount.value = local.length;
        return local.length;
      }
    } catch (e, st) {
      AppLogger.warning('LanRealtimeService',
          'Failed refreshing counter drafts count', e, st);
    }
    return pendingDraftsCount.value;
  }

  Uri _buildUri(
    String path, {
    String? host,
    int? port,
    Map<String, String>? queryParameters,
    bool webSocket = false,
  }) {
    final resolvedHost = (host ?? _host).trim();
    final resolvedPort = port ?? _port;
    return Uri(
      scheme: webSocket ? 'ws' : 'http',
      host: resolvedHost,
      port: resolvedPort,
      path: path,
      queryParameters: queryParameters,
    );
  }

  Map<String, String> _headers([String? apiKeyOverride]) {
    final key = (apiKeyOverride ?? _apiKey).trim();
    return <String, String>{
      'Content-Type': 'application/json',
      if (key.isNotEmpty) 'Authorization': 'Bearer $key',
    };
  }

  /// Opens a persistent WebSocket listener to the Primary Server `/ws` hub.
  Future<bool> connectToPrimary({
    required String host,
    required int port,
    String apiKey = '',
  }) async {
    await disconnectClient(clearSettings: false);
    _disposed = false;
    try {
      final token = apiKey.trim();
      final uri = _buildUri(
        '/ws',
        host: host,
        port: port,
        queryParameters: token.isNotEmpty ? {'token': token} : null,
        webSocket: true,
      );
      final socket = await WebSocket.connect(uri.toString())
          .timeout(const Duration(seconds: 4));
      _socket = socket;
      _reconnectAttempts = 0;
      wsConnected.value = true;

      socket.listen(
        (dynamic raw) {
          if (raw is! String) return;
          try {
            final parsed = jsonDecode(raw) as Map<String, dynamic>;
            final type = parsed['type'] as String? ?? '';
            if (type == 'drafts_updated') {
              unawaited(refreshPendingCount());
            } else if (type == 'stock_delta') {
              final rawData = parsed['data'];
              final data = (rawData is Map<String, dynamic>)
                  ? rawData
                  : <String, dynamic>{};
              final prodId = (data['product_id'] as num?)?.toInt();
              final sku = (data['sku'] as String? ?? '').trim();
              final barcode = (data['barcode'] as String? ?? '').trim();
              final delta = (data['delta'] as num?)?.toDouble();
              final varId = (data['variation_id'] as num?)?.toInt();
              final locId = (data['location_id'] as num?)?.toInt();
              final originClientId = data['origin_client_id'] as String?;
              // Skip applying our own stock_delta echo when this Secondary terminal
              // already persists its own local sale record on checkout!
              final isSelfEcho =
                  originClientId != null && originClientId == clientId;
              if (!isSelfEcho &&
                  (prodId != null || sku.isNotEmpty || barcode.isNotEmpty) &&
                  delta != null &&
                  delta != 0.0 &&
                  !LocalApiService.instance.isRunning) {
                final db = DatabaseService.instanceOrNull;
                if (db != null) {
                  unawaited(() async {
                    int? resolvedId = prodId;
                    if (sku.isNotEmpty || barcode.isNotEmpty) {
                      final rows = await db.db.query(
                        'products',
                        columns: ['id'],
                        where:
                            '(sku != "" AND LOWER(sku) = ?) OR (barcode != "" AND LOWER(barcode) = ?)',
                        whereArgs: [
                          (sku.isNotEmpty ? sku : barcode).toLowerCase(),
                          (barcode.isNotEmpty ? barcode : sku).toLowerCase(),
                        ],
                        limit: 1,
                      );
                      if (rows.isNotEmpty) {
                        resolvedId = (rows.first['id'] as num).toInt();
                      }
                    }
                    if (resolvedId != null) {
                      await BaseRepository.runWithSystemServiceAuth(
                        () => db.applyRemoteStockDelta(
                          productId: resolvedId!,
                          variationId: varId,
                          delta: delta,
                          locationId: locId,
                        ),
                      );
                    }
                  }());
                }
              }
            }
            if (!_eventController.isClosed) {
              _eventController.add(parsed);
            }
          } catch (_) {}
        },
        onDone: () {
          wsConnected.value = false;
          _scheduleReconnect(host: host, port: port, apiKey: apiKey);
        },
        onError: (_) {
          wsConnected.value = false;
          _scheduleReconnect(host: host, port: port, apiKey: apiKey);
        },
        cancelOnError: true,
      );
      return true;
    } catch (e) {
      wsConnected.value = false;
      _scheduleReconnect(host: host, port: port, apiKey: apiKey);
      return false;
    }
  }

  void _scheduleReconnect({
    required String host,
    required int port,
    required String apiKey,
  }) {
    if (_disposed || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _reconnectTimer?.cancel();
    _reconnectAttempts++;
    final seconds =
        _reconnectAttempts <= 2 ? 2 : (_reconnectAttempts <= 5 ? 5 : 10);
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      if (!_disposed) {
        unawaited(connectToPrimary(host: host, port: port, apiKey: apiKey));
      }
    });
  }

  Future<void> disconnectClient({bool clearSettings = false}) async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (_socket != null) {
      try {
        await _socket!.close();
      } catch (_) {}
      _socket = null;
    }
    wsConnected.value = false;
    if (clearSettings) _settings = null;
  }

  /// Fetches the authoritative license & feature snapshot from the Primary LAN Server
  /// and applies Primary restrictions onto [QulopService.primaryAuthorityNotifier].
  Future<PrimaryServerLicenseState> fetchPrimaryLicenseEntitlements({
    required BusinessSettings settings,
    String? host,
    int? port,
    String? apiKey,
    http.Client? httpClient,
  }) async {
    final resolvedHost = (host ?? settings.serverHost).trim();
    final resolvedPort =
        port ?? (settings.serverPort > 0 ? settings.serverPort : 8080);
    final resolvedKey = (apiKey ?? settings.syncApiKey).trim();

    if (resolvedHost.isEmpty) {
      const missing = PrimaryServerLicenseState(
        isReachable: false,
        errorMessage: 'Primary Server IP/Host is not configured.',
      );
      QulopService.primaryAuthorityNotifier.value = missing;
      QulopService.syncLicenseFeatureGate();
      return missing;
    }

    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;
    try {
      final hwId = await QulopService.getHardwareId();
      final lic = QulopService.qulopNotifier.value;
      final uri = _buildUri(
        '/api/v1/license/entitlements',
        host: resolvedHost,
        port: resolvedPort,
      );
      final resp = await client
          .post(
            uri,
            headers: _headers(resolvedKey),
            body: jsonEncode({
              'hardware_id': hwId,
              'license_key_hash':
                  QulopService.computeKeyHash(settings.purchaseKey),
              'license_number': lic?.licenseNumber ?? '',
              'system_role': lic?.systemRole ?? 'secondary',
              'parent_license_number': lic?.parentLicenseNumber ?? '',
            }),
          )
          .timeout(const Duration(seconds: 4));

      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 409 && decoded['duplicate_detected'] == true) {
        final msg = (decoded['error'] ??
                'Duplicate license detected on LAN. Software locked.')
            .toString();
        await QulopService.recordRemoteLockout(
          licenseKey: settings.purchaseKey,
          licenseNumber: lic?.licenseNumber ?? '',
          reason: msg,
          lockType: 'duplicate',
        );
        final locked = PrimaryServerLicenseState(
          isReachable: true,
          primaryValid: false,
          primaryRevoked: true,
          errorMessage: msg,
        );
        QulopService.primaryAuthorityNotifier.value = locked;
        QulopService.syncLicenseFeatureGate();
        return locked;
      }

      if (resp.statusCode == 200 && decoded['success'] == true) {
        final rawFeatures = decoded['active_licensed_features'];
        final activeSet = rawFeatures is List
            ? rawFeatures.map((e) => e.toString().trim().toLowerCase()).toSet()
            : <String>{};
        final state = PrimaryServerLicenseState(
          isReachable: true,
          primaryValid: decoded['primary_valid'] == true,
          primaryRevoked: decoded['primary_revoked'] == true,
          allowLanTerminals: decoded['allow_lan_terminals'] == true,
          licenseNumber: (decoded['license_number'] ?? '').toString(),
          activeLicensedFeatures: activeSet,
          multiCurrencyEnabled: decoded['multi_currency_enabled'] == true,
          enableTax: decoded['enable_tax'] == true,
          primaryLanguage: (decoded['primary_language'] ?? 'en')
              .toString()
              .trim()
              .toLowerCase(),
          allowsMultiLanguage: decoded['allows_multi_language'] == true,
          primaryHardwareId: (decoded['primary_hardware_id'] ?? '').toString(),
        );
        QulopService.primaryAuthorityNotifier.value = state;
        QulopService.syncLicenseFeatureGate();
        return state;
      }

      final errMsg = (decoded['error'] ??
              'Primary server returned HTTP ${resp.statusCode}')
          .toString();
      final rejected = PrimaryServerLicenseState(
        isReachable: true,
        primaryValid: false,
        errorMessage: errMsg,
      );
      QulopService.primaryAuthorityNotifier.value = rejected;
      QulopService.syncLicenseFeatureGate();
      return rejected;
    } catch (e) {
      final unreachable = PrimaryServerLicenseState(
        isReachable: false,
        errorMessage:
            'Unable to reach Primary Server at $resolvedHost:$resolvedPort ($e)',
      );
      QulopService.primaryAuthorityNotifier.value = unreachable;
      QulopService.syncLicenseFeatureGate();
      return unreachable;
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Queries live stock and variation match from Primary LAN Server by barcode/SKU.
  Future<({bool reachable, Product? product, ProductVariation? variation})>
      fetchLiveProductByCode(
    String code, {
    String? host,
    int? port,
    String? apiKey,
  }) async {
    try {
      final uri = _buildUri(
        '/api/v1/products/by-code',
        host: host,
        port: port,
        queryParameters: {'code': code},
      );
      final resp = await http
          .get(uri, headers: _headers(apiKey))
          .timeout(const Duration(seconds: 3));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final pMap = decoded['product'] as Map<String, dynamic>?;
        final vMap = decoded['variation'] as Map<String, dynamic>?;
        return (
          reachable: true,
          product: pMap != null ? Product.fromMap(pMap) : null,
          variation: vMap != null ? ProductVariation.fromMap(vMap) : null,
        );
      }
      if (resp.statusCode == 404) {
        return (reachable: true, product: null, variation: null);
      }
      return (reachable: false, product: null, variation: null);
    } catch (_) {
      return (reachable: false, product: null, variation: null);
    }
  }

  /// Pushes a Salesman Counter token / held bill directly to Primary Server queue.
  Future<({bool success, int? draftId, String? tokenNote, String? error})>
      pushCounterDraft(
    ParkedSale parked, {
    String counterName = '',
    String? host,
    int? port,
    String? apiKey,
  }) async {
    try {
      final uri = _buildUri('/api/v1/drafts', host: host, port: port);
      final payload = <String, dynamic>{
        ...parked.toMap(),
        'counter_name': counterName,
      }..remove('id');

      final resp = await http
          .post(uri, headers: _headers(apiKey), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 4));
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 201 && decoded['success'] == true) {
        await refreshPendingCount();
        return (
          success: true,
          draftId: (decoded['id'] as num?)?.toInt(),
          tokenNote: decoded['token_note'] as String?,
          error: null,
        );
      }
      return (
        success: false,
        draftId: null,
        tokenNote: null,
        error: decoded['error'] as String? ?? 'HTTP ${resp.statusCode}',
      );
    } catch (e) {
      return (
        success: false,
        draftId: null,
        tokenNote: null,
        error: e.toString(),
      );
    }
  }

  /// Fetches live pending counter tokens / held bills from Primary Server.
  Future<List<ParkedSale>> fetchCounterDrafts({
    String? host,
    int? port,
    String? apiKey,
  }) async {
    try {
      final uri = _buildUri('/api/v1/drafts', host: host, port: port);
      final resp = await http
          .get(uri, headers: _headers(apiKey))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final rows = (decoded['data'] as List<dynamic>? ?? const []);
      return rows
          .whereType<Map<String, dynamic>>()
          .map(ParkedSale.fromMap)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Removes a settled/resumed token from Primary Server queue.
  Future<bool> deleteCounterDraft(
    int id, {
    String? host,
    int? port,
    String? apiKey,
  }) async {
    try {
      final uri = _buildUri('/api/v1/drafts/$id', host: host, port: port);
      final resp = await http
          .delete(uri, headers: _headers(apiKey))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        await refreshPendingCount();
        return decoded['success'] == true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Pushes a finalized sale from a Secondary LAN Counter straight to Primary Server
  /// so stock and registers stay 100% real-time across all store counters.
  Future<({bool success, String? invoiceNo, int? saleId, String? error})>
      pushOrderToPrimary({
    required Sale sale,
    required List<CartItem> items,
    List<Map<String, dynamic>>? splitTenders,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String chequeDocumentPath = '',
    int pointsRedeemed = 0,
    int pointsEarned = 0,
    String? host,
    int? port,
    String? apiKey,
  }) async {
    try {
      final uri = _buildUri('/api/v1/orders', host: host, port: port);
      final body = {
        'origin_client_id': clientId,
        'customer_id': sale.customerId,
        'customer_name': sale.customerName,
        'location_id': sale.locationId,
        'subtotal': sale.subtotal,
        'discount': sale.discount,
        'tax_amount': sale.taxAmount,
        'tax_rate': sale.taxRate,
        'shipping': sale.shipping,
        'total_amount': sale.totalAmount,
        'paid_amount': sale.paidAmount,
        'payment_method': sale.paymentMethod,
        'sale_status': sale.saleStatus,
        'note': sale.note,
        'commission_agent_id': sale.commissionAgentId,
        'commission_agent_name': sale.commissionAgentName,
        'commission_percent': sale.commissionPercent,
        'commission_amount': sale.commissionAmount,
        'representative_name': sale.representativeName,
        'cheque_number': chequeNumber,
        'bank_name': bankName,
        'cheque_due_date': chequeDueDate,
        'cheque_document_path': chequeDocumentPath,
        'loyalty_points_redeemed': pointsRedeemed,
        'loyalty_points_earned': pointsEarned,
        'split_tenders': splitTenders,
        'items': items
            .map((i) => {
                  'product_id': i.product.id,
                  'product_name': i.product.name,
                  'sku': i.product.sku,
                  'barcode': i.product.barcode,
                  'variation_id': i.variationId,
                  'variation_name': i.variationName,
                  'unit_name': i.selectedUnitName,
                  'unit_multiplier': i.unitMultiplier,
                  'purchase_price': i.product.purchasePrice,
                  'unit_cost_at_sale': i.unitCostAtSale,
                  'quantity': i.quantity,
                  'bonus_quantity': i.bonusQuantity,
                  'unit_price': i.unitPrice,
                  'discount': i.calculatedDiscount,
                  'discount_type': i.discountType,
                  'discount_value': i.discountValue,
                  'tax_inclusive': i.taxInclusive,
                  'tax_amount': i.taxAmount,
                  'net_tax_amount': i.netTaxAmount,
                  'tax_name': i.taxName,
                  'batch_number': i.batchNumber,
                  'expiry_date': i.expiryDate,
                })
            .toList(),
      };
      final resp = await http
          .post(uri, headers: _headers(apiKey), body: jsonEncode(body))
          .timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      if ((resp.statusCode == 200 || resp.statusCode == 201) &&
          decoded['success'] == true) {
        return (
          success: true,
          invoiceNo: decoded['invoice_no'] as String?,
          saleId: (decoded['sale_id'] as num?)?.toInt(),
          error: null,
        );
      }
      return (
        success: false,
        invoiceNo: null,
        saleId: null,
        error: decoded['error'] as String? ?? 'HTTP ${resp.statusCode}',
      );
    } catch (e) {
      return (
        success: false,
        invoiceNo: null,
        saleId: null,
        error: e.toString(),
      );
    }
  }

  /// Pushes a real-time stock delta adjustment to Primary Server (which broadcasts to all other counters).
  Future<({bool success, double? newStock, String? error})>
      broadcastStockDelta({
    required int productId,
    int? variationId,
    required double delta,
    int? locationId,
    String? host,
    int? port,
    String? apiKey,
  }) async {
    try {
      final uri = _buildUri('/api/v1/stock/delta', host: host, port: port);
      final body = {
        'origin_client_id': clientId,
        'product_id': productId,
        'variation_id': variationId,
        'delta': delta,
        'location_id': locationId,
      };
      final resp = await http
          .post(uri, headers: _headers(apiKey), body: jsonEncode(body))
          .timeout(const Duration(seconds: 4));
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && decoded['success'] == true) {
        return (
          success: true,
          newStock: (decoded['new_stock'] as num?)?.toDouble(),
          error: null,
        );
      }
      return (
        success: false,
        newStock: null,
        error: decoded['error'] as String? ?? 'HTTP ${resp.statusCode}',
      );
    } catch (e) {
      return (
        success: false,
        newStock: null,
        error: e.toString(),
      );
    }
  }

  /// Helper called whenever local Primary DB finishes a sale, return, or parked bill mutation.
  static void emitPrimaryMutation(String type, Map<String, dynamic> data) {
    LocalApiService.instance.broadcastEvent(type, data);
  }
}
