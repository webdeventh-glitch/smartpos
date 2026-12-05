import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import '../models/models.dart';
import '../repositories/base_repository.dart';
import 'app_logger.dart';
import 'backup_update_service.dart';
import 'database_service.dart';
import 'lan_realtime_service.dart';
import 'qulop_service.dart';

/// Lightweight embedded REST + WebSocket API service inside Smart POS Desktop.
/// Enables Secondary LAN Counters (Salesman Counters -> Main Payment Counter)
/// and companion Mobile Apps to query stock, sync held/token bills, and push orders in real time.
class LocalApiService {
  static LocalApiService? _instance;
  static LocalApiService get instance => _instance ??= LocalApiService._();

  LocalApiService._();

  HttpServer? _server;
  final Set<WebSocket> _wsClients = <WebSocket>{};
  final Map<String, Set<String>> _lanLicensePeers = <String, Set<String>>{};
  int _port = 8080;
  bool _isRunning = false;
  DateTime? _startedAt;

  static Map<String, dynamic> customerDisplayState = {
    'businessName': 'Smart POS',
    'customerName': 'Walk-in Customer',
    'items': <Map<String, dynamic>>[],
    'subtotal': 0.0,
    'discount': 0.0,
    'tax': 0.0,
    'grandTotal': 0.0,
    'amountPaid': 0.0,
    'changeDue': 0.0,
    'currency': 'Rs.',
    'status': 'idle',
  };

  /// Updates live cart state broadcasted to customer-facing dual screens.
  static void updateCustomerDisplayCart({
    required String businessName,
    required String customerName,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    required double discount,
    required double tax,
    required double grandTotal,
    double amountPaid = 0.0,
    double changeDue = 0.0,
    String currency = 'Rs.',
    String status = 'in_progress',
  }) {
    customerDisplayState = {
      'businessName': businessName,
      'customerName': customerName,
      'items': items,
      'subtotal': subtotal,
      'discount': discount,
      'tax': tax,
      'grandTotal': grandTotal,
      'amountPaid': amountPaid,
      'changeDue': changeDue,
      'currency': currency,
      'status': status,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    instance.broadcastEvent('customer_display_updated', customerDisplayState);
  }

  bool get isRunning => _isRunning;
  int get port => _server?.port ?? _port;
  DateTime? get startedAt => _startedAt;
  int get connectedClientCount => _wsClients.length;

  /// Broadcasts a real-time JSON event to all connected LAN WebSocket counters
  /// and notifies local listeners running in this Primary PC process.
  void broadcastEvent(String type, Map<String, dynamic> data) {
    final payload = <String, dynamic>{
      'type': type,
      'timestamp': DateTime.now().toIso8601String(),
      'data': data,
    };
    LanRealtimeService.instance.notifyLocalEvent(type, data);
    if (_wsClients.isEmpty) return;

    final encoded = jsonEncode(payload);
    for (final client in _wsClients.toList()) {
      try {
        if (client.readyState == WebSocket.open) {
          client.add(encoded);
        } else {
          _wsClients.remove(client);
        }
      } catch (e, st) {
        AppLogger.warning(
            'LocalApiService', 'Dropping dead WS LAN counter client', e, st);
        _wsClients.remove(client);
      }
    }
  }

  /// Starts the embedded HTTP + WebSocket API server
  Future<bool> startServer({int port = 8080}) async {
    if (_isRunning) return true;
    _port = port;

    try {
      DatabaseService.onRealtimeEvent = broadcastEvent;
      _server = await HttpServer.bind(InternetAddress.anyIPv4, _port);
      _port = _server!.port;
      _isRunning = true;
      _startedAt = DateTime.now();

      _server!.listen((HttpRequest request) async {
        _handleRequest(request);
      });

      return true;
    } catch (e, st) {
      AppLogger.error('LocalApiService',
          'Failed starting local API server on port $_port', e, st);
      _isRunning = false;
      return false;
    }
  }

  /// Stops the embedded server and closes any live WebSocket connections.
  Future<void> stopServer() async {
    for (final ws in _wsClients.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _wsClients.clear();
    if (_server != null) {
      await _server!.close(force: true);
      _server = null;
    }
    _isRunning = false;
    _startedAt = null;
  }

  static const int maxRequestBodyBytes = 1024 * 1024; // 1 MB cap

  /// Generates a cryptographically strong 32-hex LAN API key.
  static String generateSecureApiKey() {
    final rng = Random.secure();
    return List<int>.generate(16, (_) => rng.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static bool _constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) return false;
    int diff = 0;
    for (int i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  static bool _isLoopbackRequest(HttpRequest request) {
    final addr = request.connectionInfo?.remoteAddress.address ?? '';
    return addr == '127.0.0.1' || addr == '::1' || addr == 'localhost';
  }

  bool _isAuthorized(
    HttpRequest request,
    String configuredKey, {
    bool requireNonEmptyKey = false,
    bool allowQueryToken = false,
  }) {
    if (configuredKey.isEmpty) {
      if (requireNonEmptyKey) return false;
      // Never allow remote non-loopback LAN access without an explicit API key
      return _isLoopbackRequest(request);
    }
    final authHeader =
        request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final xApiKey = request.headers.value('x-api-key') ?? '';
    final queryToken =
        allowQueryToken ? (request.uri.queryParameters['token'] ?? '') : '';
    final provided = authHeader.toLowerCase().startsWith('bearer ')
        ? authHeader.substring(7).trim()
        : (xApiKey.trim().isNotEmpty ? xApiKey.trim() : queryToken.trim());
    if (provided.isEmpty) return false;
    return _constantTimeEquals(provided, configuredKey);
  }

  Future<Map<String, dynamic>?> _readJsonBody(
    HttpRequest request,
    HttpResponse response,
  ) async {
    final builder = BytesBuilder(copy: false);
    int total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > maxRequestBodyBytes) {
        await _sendJson(response, HttpStatus.requestEntityTooLarge, {
          'success': false,
          'error': 'Payload exceeds maximum allowed size (1 MB).',
        });
        return null;
      }
      builder.add(chunk);
    }
    try {
      final decoded = jsonDecode(utf8.decode(builder.takeBytes()));
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      await _sendJson(response, HttpStatus.badRequest, {
        'success': false,
        'error': 'Expected JSON object body.',
      });
      return null;
    } catch (_) {
      await _sendJson(response, HttpStatus.badRequest, {
        'success': false,
        'error': 'Malformed JSON payload.',
      });
      return null;
    }
  }

  Future<void> _sendJson(
      HttpResponse response, int statusCode, Object body) async {
    response.statusCode = statusCode;
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<void> _handleWebSocketUpgrade(
    HttpRequest request,
    String configuredKey,
  ) async {
    if (!_isAuthorized(request, configuredKey, allowQueryToken: true)) {
      request.response.statusCode = HttpStatus.unauthorized;
      request.response
          .write(jsonEncode({'success': false, 'error': 'Unauthorized'}));
      await request.response.close();
      return;
    }

    try {
      final socket = await WebSocketTransformer.upgrade(request);
      _wsClients.add(socket);
      socket.add(jsonEncode({
        'type': 'connected',
        'timestamp': DateTime.now().toIso8601String(),
        'data': {'client_count': _wsClients.length},
      }));
      socket.listen(
        (dynamic message) {
          if (message is String && message.trim() == 'ping') {
            socket.add(jsonEncode({'type': 'pong'}));
          }
        },
        onDone: () => _wsClients.remove(socket),
        onError: (_) => _wsClients.remove(socket),
        cancelOnError: true,
      );
    } catch (e, st) {
      AppLogger.warning('LocalApiService', 'WebSocket upgrade error', e, st);
    }
  }

  void _handleRequest(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.path;
    final method = request.method;
    final normalizedPath =
        path.replaceAll('/api/v1', '').replaceAll('/api', '');

    try {
      final db = await DatabaseService.initialize();
      final settings = await db.getBusinessSettings();
      final configuredKey = settings.syncApiKey.trim();

      // WebSocket real-time hub: ws://<primary-host>:<port>/ws
      if ((normalizedPath == '/ws' || path == '/ws') &&
          WebSocketTransformer.isUpgradeRequest(request)) {
        await _handleWebSocketUpgrade(request, configuredKey);
        return;
      }

      // Apply CORS headers for Flutter Mobile & Web companion clients
      response.headers.set('Access-Control-Allow-Origin', '*');
      response.headers.set(
          'Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
      response.headers.set('Access-Control-Allow-Headers',
          'Origin, Content-Type, Authorization, Accept, X-Api-Key');
      response.headers.contentType = ContentType.json;

      if (method == 'OPTIONS') {
        response.statusCode = HttpStatus.ok;
        await response.close();
        return;
      }

      // Route: GET /health (intentionally unauthenticated health probe)
      if (method == 'GET' && normalizedPath == '/health') {
        await _sendJson(response, HttpStatus.ok, {
          'status': 'ok',
          'app': 'Smart POS',
          'version': BackupUpdateService.currentAppVersion,
          'uptime_seconds': _startedAt != null
              ? DateTime.now().difference(_startedAt!).inSeconds
              : 0,
          'ws_clients': _wsClients.length,
          'server_time': DateTime.now().toIso8601String(),
        });
        return;
      }

      // Route: GET /api/customer-display (Live JSON cart state for pole/secondary display)
      // Must be matched BEFORE /customer-display because normalizedPath strips /api.
      if (method == 'GET' &&
          (path == '/api/customer-display' ||
              normalizedPath == '/customer-display-data')) {
        if (!_isLoopbackRequest(request) &&
            !_isAuthorized(
              request,
              configuredKey,
              requireNonEmptyKey: true,
              allowQueryToken: true,
            )) {
          await _sendJson(response, HttpStatus.unauthorized,
              {'success': false, 'error': 'Unauthorized'});
          return;
        }
        await _sendJson(response, HttpStatus.ok, customerDisplayState);
        return;
      }

      // Route: GET /customer-display (HTML for customer pole / secondary screen)
      if (method == 'GET' &&
          (path == '/customer-display' ||
              normalizedPath == '/customer-display')) {
        if (!_isLoopbackRequest(request) &&
            !_isAuthorized(
              request,
              configuredKey,
              requireNonEmptyKey: true,
              allowQueryToken: true,
            )) {
          await _sendJson(response, HttpStatus.unauthorized,
              {'success': false, 'error': 'Unauthorized'});
          return;
        }
        response.headers.contentType = ContentType.html;
        response.statusCode = HttpStatus.ok;
        response.write(_renderCustomerDisplayHtml());
        await response.close();
        return;
      }

      // Route: GET /waiter-ordering (Mobile responsive waiter order-taking web interface)
      if (method == 'GET' &&
          (path == '/waiter-ordering' ||
              normalizedPath == '/waiter-ordering')) {
        if (!_isAuthorized(
          request,
          configuredKey,
          requireNonEmptyKey: true,
          allowQueryToken: true,
        )) {
          await _sendJson(response, HttpStatus.unauthorized,
              {'success': false, 'error': 'Unauthorized'});
          return;
        }
        response.headers.contentType = ContentType.html;
        response.statusCode = HttpStatus.ok;
        response.write(_renderWaiterOrderingHtml());
        await response.close();
        return;
      }

      // Waiter endpoints ALWAYS require explicit Bearer / X-Api-Key / ?token= authentication
      final isWaiterEndpoint = path == '/api/waiter/menu' ||
          normalizedPath == '/waiter/menu' ||
          path == '/api/waiter/order' ||
          normalizedPath == '/waiter/order';
      if (!_isAuthorized(
        request,
        configuredKey,
        requireNonEmptyKey: isWaiterEndpoint,
      )) {
        AppLogger.warning(
            'LocalApiService', 'Unauthorized API call to $normalizedPath');
        await _sendJson(response, HttpStatus.unauthorized,
            {'success': false, 'error': 'Unauthorized'});
        return;
      }

      // Route: GET/POST /license/entitlements (Primary Server license authority & LAN duplicate check)
      if ((method == 'GET' || method == 'POST') &&
          normalizedPath == '/license/entitlements') {
        Map<String, dynamic> reqBody = const {};
        if (method == 'POST') {
          final parsed = await _readJsonBody(request, response);
          if (parsed == null) return;
          reqBody = parsed;
        }
        final clientHwId =
            (reqBody['hardware_id'] ?? '').toString().trim().toUpperCase();
        final clientKeyHash =
            (reqBody['license_key_hash'] ?? '').toString().trim().toLowerCase();
        final callerParent = (reqBody['parent_license_number'] ?? '')
            .toString()
            .trim()
            .toUpperCase();

        final primaryLic = QulopService.qulopNotifier.value ??
            await QulopService.checkCurrentQulop(settings);
        final primaryHwId =
            (await QulopService.getHardwareId()).trim().toUpperCase();
        final primaryKeyHash =
            QulopService.computeKeyHash(settings.purchaseKey);

        // 1. Detect duplicate key usage across multiple machines on the LAN
        if (clientKeyHash.isNotEmpty && clientHwId.isNotEmpty) {
          if (primaryKeyHash.isNotEmpty &&
              clientKeyHash == primaryKeyHash &&
              clientHwId != primaryHwId) {
            await QulopService.recordRemoteLockout(
              licenseKey: settings.purchaseKey,
              licenseNumber: primaryLic.licenseNumber,
              reason:
                  'Duplicate license detected on LAN ($clientHwId). Software locked on all computers using this license.',
              lockType: 'duplicate',
            );
            await _sendJson(response, HttpStatus.conflict, {
              'success': false,
              'duplicate_detected': true,
              'lock_software': true,
              'error':
                  'Duplicate license detected on LAN! Same key is running on multiple computers.',
            });
            return;
          }
          final peers =
              _lanLicensePeers.putIfAbsent(clientKeyHash, () => <String>{});
          peers.add(clientHwId);
          if (peers.length > 1) {
            await _sendJson(response, HttpStatus.conflict, {
              'success': false,
              'duplicate_detected': true,
              'lock_software': true,
              'error':
                  'Duplicate Secondary license detected on LAN across ${peers.length} terminals.',
            });
            return;
          }
        }

        // 2. Enforce Primary parent license pairing if specified
        final primaryLicenseNo = primaryLic.licenseNumber.trim().toUpperCase();
        if (callerParent.isNotEmpty &&
            primaryLicenseNo.isNotEmpty &&
            callerParent != primaryLicenseNo) {
          await _sendJson(response, HttpStatus.forbidden, {
            'success': false,
            'primary_mismatch': true,
            'error':
                'This Secondary terminal belongs to Primary License $callerParent (connected server is $primaryLicenseNo).',
          });
          return;
        }

        final allowLan =
            settings.isModuleEnabled(BusinessSettings.moduleLanMultiPc);
        final activeCommercial = BusinessSettings.commercialFeatureKeys
            .where((k) =>
                settings.isModuleEnabled(k) && primaryLic.isFeatureLicensed(k))
            .toList();
        final isRevoked =
            primaryLic.tierLabel.toLowerCase().contains('revoked') ||
                primaryLic.tierLabel.toLowerCase().contains('duplicate');

        await _sendJson(response, HttpStatus.ok, {
          'success': true,
          'primary_valid': primaryLic.isValid,
          'primary_revoked': isRevoked,
          'allow_lan_terminals': allowLan,
          'license_number': primaryLicenseNo,
          'package_tier': primaryLic.packageTier,
          'access_mode': primaryLic.accessMode,
          'is_full_featured': primaryLic.isFullFeatured,
          'active_licensed_features': activeCommercial,
          'multi_currency_enabled': settings.isMultiCurrencyActive,
          'enable_tax': settings.enableTax &&
              settings.isModuleEnabled(BusinessSettings.moduleFiscalTax),
          'primary_language': settings.activePrimaryLanguage,
          'allows_multi_language': primaryLic.allowsMultiLanguage &&
              settings.isModuleEnabled(BusinessSettings.moduleMultiLanguage),
          'primary_hardware_id': primaryHwId,
          'server_time': DateTime.now().toIso8601String(),
        });
        return;
      }

      // Route: GET /api/waiter/menu (Authenticated menu for waiter mobile ordering on LAN)
      if (method == 'GET' &&
          (path == '/api/waiter/menu' || normalizedPath == '/waiter/menu')) {
        final products = await db.getProducts();
        final list = products
            .map((p) => {
                  'id': p.id,
                  'name': p.name,
                  'sku': p.sku,
                  'selling_price': p.sellingPrice,
                  'category_name': p.categoryName,
                })
            .toList();
        await _sendJson(response, HttpStatus.ok, {
          'products': list,
          'currency': settings.currencySymbol,
        });
        return;
      }

      // Route: POST /api/waiter/order (Submits & persists KOT order from mobile waiter)
      if (method == 'POST' &&
          (path == '/api/waiter/order' || normalizedPath == '/waiter/order')) {
        final body = await _readJsonBody(request, response);
        if (body == null) return;
        final tableNo = (body['tableNo']?.toString() ?? 'Table 1').trim();
        final items = (body['items'] as List?) ?? [];
        if (items.isEmpty) {
          await _sendJson(response, HttpStatus.badRequest,
              {'success': false, 'error': 'Order items cannot be empty'});
          return;
        }

        final now = DateTime.now();
        final kotNo = 'KOT-${now.millisecondsSinceEpoch % 1000000}';
        final itemsSummary = items
            .whereType<Map>()
            .map((it) => '${it['qty'] ?? 1}x ${it['name'] ?? 'Item'}')
            .join(', ');
        final kotId = await BaseRepository.runWithSystemServiceAuth(
          () => db.addRestaurantKotOrder({
            'kot_no': kotNo,
            'table_name': tableNo.isEmpty ? 'Table 1' : tableNo,
            'order_type': tableNo == 'Takeaway' ? 'Takeaway' : 'Dine-In',
            'items': itemsSummary.isEmpty ? '1x Item' : itemsSummary,
            'status': 'Cooking',
            'time':
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
            'server_name': (body['serverName'] ?? 'Mobile Waiter').toString(),
            'items_json': jsonEncode(items),
            'created_at': now.toIso8601String(),
            'special_notes': (body['notes'] ?? '').toString(),
          }),
        );

        broadcastEvent('kot_order_received', {
          'id': kotId,
          'kot_no': kotNo,
          'table': tableNo,
          'diningMode': tableNo == 'Takeaway' ? 'Takeaway' : 'Dine-In',
          'items': items,
          'timestamp': now.toIso8601String(),
        });

        await _sendJson(response, HttpStatus.created, {
          'success': true,
          'kot_id': kotId,
          'kot_no': kotNo,
          'message':
              'KOT order received for $tableNo and dispatched to kitchen!',
        });
        return;
      }

      // Route: GET /products
      if (method == 'GET' && normalizedPath == '/products') {
        final query = request.uri.queryParameters['q'];
        final products = await db.getProducts(search: query);
        final list = products
            .map((p) => {
                  'id': p.id,
                  'name': p.name,
                  'sku': p.sku,
                  'barcode': p.barcode,
                  'selling_price': p.sellingPrice,
                  'stock_quantity': p.stockQuantity,
                  'category_name': p.categoryName,
                })
            .toList();

        await _sendJson(response, HttpStatus.ok,
            {'success': true, 'count': list.length, 'data': list});
        return;
      }

      // Route: GET /products/by-code?code=... (live barcode/SKU stock lookup for LAN counters)
      if (method == 'GET' && normalizedPath == '/products/by-code') {
        final code = (request.uri.queryParameters['code'] ?? '').trim();
        if (code.isEmpty) {
          await _sendJson(response, HttpStatus.badRequest,
              {'success': false, 'error': 'Missing code query parameter'});
          return;
        }
        final match = await db.getProductWithMatchedVariationByCode(code);
        if (match == null) {
          await _sendJson(response, HttpStatus.notFound,
              {'success': false, 'error': 'Product not found'});
          return;
        }
        await _sendJson(response, HttpStatus.ok, {
          'success': true,
          'product': match.$1.toMap(),
          'variation': match.$2?.toMap(match.$1.id),
        });
        return;
      }

      // Route: POST /stock/delta (LAN terminal adjusts or decrements stock atomically)
      if (method == 'POST' &&
          (normalizedPath == '/stock/delta' ||
              normalizedPath == '/products/stock/delta')) {
        final data = await _readJsonBody(request, response);
        if (data == null) return;
        final productId = (data['product_id'] as num?)?.toInt();
        if (productId == null) {
          await _sendJson(response, HttpStatus.badRequest,
              {'success': false, 'error': 'Missing product_id'});
          return;
        }
        final delta = (data['delta'] as num?)?.toDouble() ?? 0.0;
        final variationId = (data['variation_id'] as num?)?.toInt();
        final locationId = (data['location_id'] as num?)?.toInt();
        final originClientId = data['origin_client_id'] as String?;
        final sku = (data['sku'] as String? ?? '').trim();
        final barcode = (data['barcode'] as String? ?? '').trim();

        int resolvedProductId = productId;
        String resolvedSku = sku;
        String resolvedBarcode = barcode;
        if (sku.isNotEmpty || barcode.isNotEmpty) {
          final matchRows = await db.db.query(
            'products',
            columns: ['id', 'sku', 'barcode'],
            where:
                '(sku != "" AND LOWER(sku) = ?) OR (barcode != "" AND LOWER(barcode) = ?)',
            whereArgs: [
              (sku.isNotEmpty ? sku : barcode).toLowerCase(),
              (barcode.isNotEmpty ? barcode : sku).toLowerCase(),
            ],
            limit: 1,
          );
          if (matchRows.isNotEmpty) {
            resolvedProductId = (matchRows.first['id'] as num).toInt();
            resolvedSku = (matchRows.first['sku'] ?? '').toString();
            resolvedBarcode = (matchRows.first['barcode'] ?? '').toString();
          }
        } else {
          final pRow = await db.getProductById(productId);
          if (pRow != null) {
            resolvedSku = pRow.sku;
            resolvedBarcode = pRow.barcode;
          }
        }

        final newStock = await BaseRepository.runWithSystemServiceAuth(
          () => db.applyRemoteStockDelta(
            productId: resolvedProductId,
            variationId: variationId,
            delta: delta,
            locationId: locationId,
          ),
        );
        db.triggerAsyncMySqlSync();

        broadcastEvent('stock_delta', {
          'product_id': resolvedProductId,
          if (resolvedSku.isNotEmpty) 'sku': resolvedSku,
          if (resolvedBarcode.isNotEmpty) 'barcode': resolvedBarcode,
          'variation_id': variationId,
          'delta': delta,
          'location_id': locationId,
          'new_stock': newStock,
          if (originClientId != null) 'origin_client_id': originClientId,
        });

        await _sendJson(response, HttpStatus.ok, {
          'success': true,
          'product_id': resolvedProductId,
          'variation_id': variationId,
          'delta': delta,
          'location_id': locationId,
          'new_stock': newStock,
        });
        return;
      }

      // Route: GET /drafts (live Salesman Counter Tokens / Held Bills)
      if (method == 'GET' && normalizedPath == '/drafts') {
        final drafts = await db.getParkedSales();
        final list = drafts.map((d) => d.toMap()).toList();
        await _sendJson(response, HttpStatus.ok,
            {'success': true, 'count': list.length, 'data': list});
        return;
      }

      // Route: GET /drafts/<id> & DELETE /drafts/<id>
      if (normalizedPath.startsWith('/drafts/')) {
        final idStr = normalizedPath.substring('/drafts/'.length).trim();
        final id = int.tryParse(idStr);
        if (id == null) {
          await _sendJson(response, HttpStatus.badRequest,
              {'success': false, 'error': 'Invalid draft id'});
          return;
        }

        if (method == 'GET') {
          final drafts = await db.getParkedSales();
          final found = drafts
              .cast<ParkedSale?>()
              .firstWhere((d) => d?.id == id, orElse: () => null);
          if (found == null) {
            await _sendJson(response, HttpStatus.notFound,
                {'success': false, 'error': 'Draft not found'});
            return;
          }
          await _sendJson(response, HttpStatus.ok,
              {'success': true, 'data': found.toMap()});
          return;
        }

        if (method == 'DELETE') {
          final deleted = await BaseRepository.runWithSystemServiceAuth(
            () => db.deleteParkedSale(id),
          );
          if (deleted > 0) {
            broadcastEvent('drafts_updated', {'action': 'deleted', 'id': id});
          }
          await _sendJson(response, HttpStatus.ok,
              {'success': deleted > 0, 'deleted': deleted});
          return;
        }
      }

      // Route: POST /drafts (Salesman Counter sends bill token to Main Payment Counter)
      if (method == 'POST' && normalizedPath == '/drafts') {
        final data = await _readJsonBody(request, response);
        if (data == null) return;
        final rawNote = (data['note'] as String? ?? '').trim();
        final counterLabel = (data['counter_name'] as String? ?? '').trim();
        final generatedToken =
            'TKN-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
        final resolvedNote = rawNote.isNotEmpty
            ? rawNote
            : (counterLabel.isNotEmpty
                ? '$generatedToken • $counterLabel'
                : generatedToken);

        final parked = ParkedSale(
          customerId: data['customer_id'] as int?,
          customerName: data['customer_name'] as String? ?? 'Walk-in Customer',
          note: resolvedNote,
          total: (data['total'] as num?)?.toDouble() ?? 0.0,
          discountType: data['discount_type'] as String? ?? 'fixed',
          discountValue: (data['discount_value'] as num?)?.toDouble() ?? 0.0,
          orderTax: (data['order_tax'] as num?)?.toDouble() ?? 0.0,
          shippingCharge: (data['shipping_charge'] as num?)?.toDouble() ?? 0.0,
          isWholesale:
              data['is_wholesale'] == true || data['is_wholesale'] == 1,
          isTaxInclusive:
              data['is_tax_inclusive'] == true || data['is_tax_inclusive'] == 1,
          commissionAgentId: data['commission_agent_id'] as int?,
          commissionAgentName: data['commission_agent_name'] as String? ?? '',
          createdAt: (data['created_at'] as String?)?.isNotEmpty == true
              ? data['created_at'] as String
              : DateTime.now().toIso8601String(),
          itemsJson: data['items_json'] is String
              ? data['items_json'] as String
              : jsonEncode(data['items'] ?? const []),
        );

        final insertedId = await BaseRepository.runWithSystemServiceAuth(
          () => db.parkSale(parked),
        );
        broadcastEvent('drafts_updated', {
          'action': 'created',
          'id': insertedId,
          'note': resolvedNote,
          'customer_name': parked.customerName,
          'total': parked.total,
        });

        await _sendJson(response, HttpStatus.created, {
          'success': true,
          'id': insertedId,
          'token_note': resolvedNote,
          'total': parked.total,
        });
        return;
      }

      // Route: GET /contacts
      if (method == 'GET' && normalizedPath == '/contacts') {
        final type = request.uri.queryParameters['type'];
        final contacts = await db.getContacts(type: type);
        final list = contacts
            .map((c) => {
                  'id': c.id,
                  'name': c.name,
                  'type': c.type,
                  'phone': c.phone,
                  'balance': c.balance,
                  'credit_limit': c.creditLimit,
                })
            .toList();

        await _sendJson(response, HttpStatus.ok,
            {'success': true, 'count': list.length, 'data': list});
        return;
      }

      // Route: GET /reports/summary
      if (method == 'GET' && normalizedPath == '/reports/summary') {
        final reg = await db.getActiveRegister();
        final sales = await db.getSales();
        final totalSales =
            sales.fold<double>(0.0, (acc, s) => acc + s.totalAmount);
        final totalPaid =
            sales.fold<double>(0.0, (acc, s) => acc + s.paidAmount);

        await _sendJson(response, HttpStatus.ok, {
          'success': true,
          'active_shift': reg != null
              ? {
                  'id': reg.id,
                  'cashier': reg.cashierName,
                  'opened_at': reg.openedAt,
                  'cash_in_drawer': reg.totalCashInRegister,
                }
              : null,
          'lifetime_sales_count': sales.length,
          'lifetime_sales_volume': totalSales,
          'lifetime_collected': totalPaid,
        });
        return;
      }

      // Route: POST /orders (Secondary LAN Counter or Mobile Waiter checkout on Primary Server)
      if (method == 'POST' && normalizedPath == '/orders') {
        final data = await _readJsonBody(request, response);
        if (data == null) return;

        final originClientId = data['origin_client_id'] as String?;
        final customerName = data['customer_name'] as String? ?? 'Mobile Order';
        final customerId = data['customer_id'] as int?;
        final locationId = (data['location_id'] as num?)?.toInt() ?? 1;
        final rawDiscount = (data['discount'] as num?)?.toDouble() ?? 0.0;
        final rawTaxAmount = (data['tax_amount'] as num?)?.toDouble() ?? 0.0;
        final rawTaxRate = (data['tax_rate'] as num?)?.toDouble() ?? 0.0;
        final rawShipping = (data['shipping'] as num?)?.toDouble() ?? 0.0;
        final paymentMethod = data['payment_method'] as String? ?? 'cash';
        final saleStatus = data['sale_status'] as String? ?? 'final';
        final chequeNumber = (data['cheque_number'] as String? ?? '').trim();
        final bankName = (data['bank_name'] as String? ?? '').trim();
        final chequeDueDate = (data['cheque_due_date'] as String? ?? '').trim();
        final chequeDocumentPath =
            (data['cheque_document_path'] as String? ?? '').trim();
        final pointsRedeemed = ((data['loyalty_points_redeemed'] ??
                    data['points_redeemed']) as num?)
                ?.toInt()
                .clamp(0, 10000000) ??
            0;
        final pointsEarned =
            ((data['loyalty_points_earned'] ?? data['points_earned']) as num?)
                    ?.toInt()
                    .clamp(0, 10000000) ??
                0;
        final commissionAgentId =
            (data['commission_agent_id'] as num?)?.toInt();
        final commissionAgentName =
            (data['commission_agent_name'] as String? ?? '').trim();
        final commissionPercent =
            ((data['commission_percent'] as num?)?.toDouble() ?? 0.0)
                .clamp(0.0, 100.0)
                .toDouble();
        final commissionAmount =
            ((data['commission_amount'] as num?)?.toDouble() ?? 0.0)
                .clamp(0.0, double.infinity)
                .toDouble();
        final representativeName =
            (data['representative_name'] as String? ?? '').trim();
        final itemsData = (data['items'] as List<dynamic>?) ?? [];
        final splitTendersRaw = data['split_tenders'] as List<dynamic>?;
        final splitTenders = splitTendersRaw
            ?.whereType<Map<String, dynamic>>()
            .toList(growable: false);

        if (itemsData.isEmpty) {
          await _sendJson(response, HttpStatus.badRequest, {
            'success': false,
            'error': 'Order must include at least one item.',
          });
          return;
        }

        // Recompute item prices and order totals authoritatively server-side
        // so clients cannot tamper with prices or totals.
        final cartItems = <CartItem>[];
        double computedSubtotal = 0.0;
        for (final item in itemsData) {
          if (item is! Map<String, dynamic>) continue;
          final prodId = (item['product_id'] as num?)?.toInt();
          final itemSku = (item['sku'] as String? ?? '').trim();
          final itemBarcode = (item['barcode'] as String? ?? '').trim();
          Product? storedProd =
              prodId != null ? await db.getProductById(prodId) : null;
          if (storedProd == null &&
              (itemSku.isNotEmpty || itemBarcode.isNotEmpty)) {
            final matchRows = await db.db.query(
              'products',
              columns: ['id'],
              where:
                  '(sku != "" AND LOWER(sku) = ?) OR (barcode != "" AND LOWER(barcode) = ?)',
              whereArgs: [
                (itemSku.isNotEmpty ? itemSku : itemBarcode).toLowerCase(),
                (itemBarcode.isNotEmpty ? itemBarcode : itemSku).toLowerCase(),
              ],
              limit: 1,
            );
            if (matchRows.isNotEmpty) {
              storedProd = await db
                  .getProductById((matchRows.first['id'] as num).toInt());
            }
          }
          final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
          if (qty <= 0) {
            await _sendJson(response, HttpStatus.badRequest, {
              'success': false,
              'error': 'Item quantity must be greater than zero.',
            });
            return;
          }
          final rawMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
          final unitMultiplier = rawMult > 0 ? rawMult : 1.0;
          final variationId = (item['variation_id'] as num?)?.toInt();
          double? variationSellPrice;
          if (variationId != null) {
            final vRows = await db.db.query(
              'variations',
              columns: ['selling_price'],
              where: 'id = ?',
              whereArgs: [variationId],
              limit: 1,
            );
            if (vRows.isNotEmpty) {
              final vp = (vRows.first['selling_price'] as num?)?.toDouble();
              if (vp != null && vp > 0) variationSellPrice = vp;
            }
          }
          final baseAuthoritativePrice = variationSellPrice ??
              storedProd?.sellingPrice ??
              ((item['unit_price'] as num?)?.toDouble() ?? 0.0)
                  .clamp(0.0, double.infinity);
          final authoritativeUnitPrice =
              (storedProd != null || variationSellPrice != null)
                  ? (baseAuthoritativePrice * unitMultiplier)
                  : baseAuthoritativePrice;
          final bonusQty = ((item['bonus_quantity'] as num?)?.toDouble() ?? 0.0)
              .clamp(0.0, double.infinity)
              .toDouble();
          final dType = item['discount_type'] as String? ?? 'fixed';
          final dVal = ((item['discount_value'] as num?)?.toDouble() ?? 0.0)
              .clamp(0.0, double.infinity)
              .toDouble();
          final maxLineDiscount = authoritativeUnitPrice * qty;
          final rawFixedDiscount =
              ((item['discount'] as num?)?.toDouble() ?? 0.0)
                  .clamp(0.0, double.infinity)
                  .toDouble();
          final computedLineDiscount = dType == 'percentage'
              ? (authoritativeUnitPrice *
                  qty *
                  (dVal.clamp(0.0, 100.0) / 100.0))
              : (dVal > 0 ? dVal : rawFixedDiscount);
          final clampedLineDiscount = computedLineDiscount > maxLineDiscount
              ? maxLineDiscount
              : computedLineDiscount;
          final taxInclusive = item['tax_inclusive'] == true ||
              item['tax_inclusive'] == 1 ||
              (storedProd?.taxInclusive ?? false);
          final itemTaxAmt = ((item['tax_amount'] as num?)?.toDouble() ?? 0.0)
              .clamp(0.0, double.infinity)
              .toDouble();
          final itemNetTaxAmt =
              ((item['net_tax_amount'] as num?)?.toDouble() ?? itemTaxAmt)
                  .clamp(0.0, double.infinity)
                  .toDouble();

          final cartItem = CartItem(
            product: storedProd ??
                Product(
                  id: prodId,
                  name: item['product_name'] as String? ?? 'Item',
                  sku: item['sku'] as String? ?? 'SKU',
                  barcode: item['barcode'] as String? ?? 'BC',
                  purchasePrice:
                      (item['purchase_price'] as num?)?.toDouble() ?? 0.0,
                  sellingPrice: authoritativeUnitPrice,
                  stockQuantity: 100.0,
                ),
            variationId: (item['variation_id'] as num?)?.toInt(),
            variationName: item['variation_name'] as String?,
            selectedUnitName: item['unit_name'] as String?,
            unitMultiplier: unitMultiplier,
            quantity: qty,
            bonusQuantity: bonusQty,
            unitPrice: authoritativeUnitPrice,
            discount: dType == 'percentage' ? 0.0 : clampedLineDiscount,
            discountType: dType,
            discountValue: dType == 'percentage' ? dVal : clampedLineDiscount,
            taxInclusive: taxInclusive,
            taxAmount: itemTaxAmt,
            netTaxAmount: itemNetTaxAmt,
            taxName: item['tax_name'] as String?,
            batchNumber:
                (item['batch_number'] as String?)?.trim().isNotEmpty == true
                    ? (item['batch_number'] as String).trim()
                    : null,
            expiryDate:
                (item['expiry_date'] as String?)?.trim().isNotEmpty == true
                    ? (item['expiry_date'] as String).trim()
                    : null,
            unitCostAtSale: (item['unit_cost_at_sale'] as num?)?.toDouble(),
          );
          cartItems.add(cartItem);
          computedSubtotal +=
              (authoritativeUnitPrice * qty) - clampedLineDiscount;
        }

        computedSubtotal = double.parse(computedSubtotal.toStringAsFixed(2));
        final clampedOrderDiscount =
            rawDiscount.clamp(0.0, computedSubtotal).toDouble();
        final safeTaxRate = rawTaxRate < 0 ? 0.0 : rawTaxRate;
        final safeTax = rawTaxAmount > 0
            ? rawTaxAmount
            : (safeTaxRate > 0 && !cartItems.every((i) => i.taxInclusive)
                ? double.parse(
                    ((computedSubtotal - clampedOrderDiscount) *
                            (safeTaxRate / 100.0))
                        .clamp(0.0, double.infinity)
                        .toStringAsFixed(2),
                  )
                : 0.0);
        final exclusiveTax =
            cartItems.every((i) => i.taxInclusive) ? 0.0 : safeTax;
        final safeShipping = rawShipping < 0 ? 0.0 : rawShipping;
        final computedTotal = double.parse(
          (computedSubtotal -
                  clampedOrderDiscount +
                  exclusiveTax +
                  safeShipping)
              .clamp(0.0, double.infinity)
              .toStringAsFixed(2),
        );
        final rawPaid = (data['paid_amount'] as num?)?.toDouble();
        final paid =
            (rawPaid ?? computedTotal).clamp(0.0, double.infinity).toDouble();

        final sale = Sale(
          invoiceNo: '',
          customerId: customerId,
          customerName: customerName,
          locationId: locationId,
          subtotal: computedSubtotal,
          discount: clampedOrderDiscount,
          taxAmount: safeTax,
          taxRate: safeTaxRate,
          shipping: safeShipping,
          totalAmount: computedTotal,
          paidAmount: paid,
          paymentMethod: paymentMethod,
          paymentStatus:
              paid >= computedTotal ? 'paid' : (paid > 0 ? 'partial' : 'due'),
          saleStatus: saleStatus,
          createdAt: DateTime.now().toIso8601String(),
          note: data['note'] as String? ?? 'Pushed from LAN / Mobile Terminal',
          commissionAgentId: commissionAgentId,
          commissionAgentName: commissionAgentName,
          commissionPercent: commissionPercent,
          commissionAmount: commissionAmount,
          representativeName: representativeName,
        );

        final completed = await BaseRepository.runWithSystemServiceAuth(
          () => db.createSale(
            sale: sale,
            items: cartItems,
            splitTenders: splitTenders,
            chequeNumber: chequeNumber,
            bankName: bankName,
            chequeDueDate: chequeDueDate,
            chequeDocumentPath: chequeDocumentPath,
            pointsRedeemed: pointsRedeemed,
            pointsEarned: pointsEarned,
            enforceStock: !settings.allowOverselling,
          ),
        );

        if (saleStatus == 'final') {
          for (final item in cartItems) {
            if (item.product.id != null) {
              final itemQty = (item.quantity + item.bonusQuantity) *
                  (item.unitMultiplier > 0 ? item.unitMultiplier : 1.0);
              broadcastEvent('stock_delta', {
                'product_id': item.product.id,
                if (item.product.sku.isNotEmpty) 'sku': item.product.sku,
                if (item.product.barcode.isNotEmpty)
                  'barcode': item.product.barcode,
                'variation_id': item.variationId,
                'delta': -itemQty,
                'location_id': locationId,
                if (originClientId != null) 'origin_client_id': originClientId,
              });
            }
          }
          broadcastEvent('stock_changed', {
            'invoice_no': completed.invoiceNo,
            'location_id': locationId,
            'product_ids':
                cartItems.map((i) => i.product.id).whereType<int>().toList(),
            if (originClientId != null) 'origin_client_id': originClientId,
          });
        }

        await _sendJson(response, HttpStatus.created, {
          'success': true,
          'message': 'Order processed successfully on primary server',
          'invoice_no': completed.invoiceNo,
          'sale_id': completed.id,
        });
        return;
      }

      // Default Not Found
      await _sendJson(response, HttpStatus.notFound,
          {'success': false, 'error': 'Endpoint not found'});
    } catch (e, st) {
      AppLogger.error(
          'LocalApiService', 'API request error on $method $path', e, st);
      await _sendJson(response, HttpStatus.internalServerError,
          {'success': false, 'error': 'Internal server error'});
    }
  }

  String _renderCustomerDisplayHtml() {
    return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Customer Display - Smart POS</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }
    body { background-color: #0b0f19; color: #f8fafc; height: 100vh; display: flex; flex-direction: column; overflow: hidden; }
    header { background: #1e293b; padding: 18px 28px; display: flex; justify-content: space-between; align-items: center; border-bottom: 2px solid #334155; }
    .store-info h1 { font-size: 24px; font-weight: 900; color: #ffffff; letter-spacing: -0.5px; }
    .store-info p { font-size: 13px; color: #94a3b8; font-weight: 500; margin-top: 2px; }
    .badge { background: #4f46e5; color: white; padding: 6px 14px; border-radius: 999px; font-size: 12px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.5px; }
    .main-content { display: flex; flex: 1; height: calc(100vh - 80px); }
    .items-pane { flex: 3; background: #0f172a; border-right: 1px solid #1e293b; display: flex; flex-direction: column; overflow: hidden; }
    .table-header { display: flex; background: #1e293b; padding: 12px 24px; font-size: 12px; font-weight: 700; color: #94a3b8; text-transform: uppercase; letter-spacing: 0.5px; border-bottom: 1px solid #334155; }
    .col-name { flex: 5; }
    .col-qty { flex: 2; text-align: center; }
    .col-price { flex: 2; text-align: right; }
    .col-total { flex: 2; text-align: right; }
    .items-list { flex: 1; overflow-y: auto; padding: 12px 24px; }
    .item-row { display: flex; padding: 14px 0; border-bottom: 1px solid #1e293b; font-size: 15px; align-items: center; }
    .item-row .col-name { font-weight: 600; color: #f1f5f9; }
    .item-row .col-qty { color: #38bdf8; font-weight: 700; }
    .item-row .col-price { color: #94a3b8; }
    .item-row .col-total { font-weight: 800; color: #10b981; font-size: 16px; }
    .empty-state { height: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; color: #64748b; }
    .empty-state svg { width: 64px; height: 64px; margin-bottom: 16px; opacity: 0.5; stroke: currentColor; fill: none; }
    .summary-pane { flex: 2; background: #182234; padding: 28px; display: flex; flex-direction: column; justify-content: space-between; }
    .summary-card { background: #0f172a; border: 1px solid #334155; border-radius: 16px; padding: 22px; margin-bottom: 16px; }
    .summary-line { display: flex; justify-content: space-between; font-size: 15px; color: #94a3b8; margin-bottom: 12px; }
    .summary-line.highlight { color: #34d399; font-weight: 600; }
    .total-box { background: linear-gradient(135deg, #4f46e5 0%, #3b82f6 100%); border-radius: 16px; padding: 24px; text-align: center; box-shadow: 0 10px 25px -5px rgba(79, 70, 229, 0.4); margin-bottom: 16px; }
    .total-label { font-size: 14px; text-transform: uppercase; font-weight: 800; letter-spacing: 1px; color: rgba(255, 255, 255, 0.85); }
    .total-amount { font-size: 40px; font-weight: 900; color: #ffffff; margin-top: 6px; letter-spacing: -0.5px; }
    .payment-box { background: #0f172a; border: 1px solid #059669; border-radius: 12px; padding: 16px; }
    .payment-box .summary-line { margin-bottom: 8px; font-size: 16px; font-weight: bold; color: #f8fafc; }
    .change-highlight { color: #10b981 !important; font-size: 20px !important; }
    .status-banner { text-align: center; font-size: 14px; font-weight: 700; padding: 12px; border-radius: 8px; background: #334155; color: #94a3b8; }
    .status-banner.completed { background: #064e3b; color: #34d399; }
  </style>
</head>
<body>
  <header>
    <div class="store-info">
      <h1 id="storeName">Smart POS</h1>
      <p id="customerGreeting">Welcome • Walk-in Customer</p>
    </div>
    <div class="badge" id="statusBadge">Live POS Display</div>
  </header>
  <div class="main-content">
    <div class="items-pane">
      <div class="table-header">
        <div class="col-name">Product Name</div>
        <div class="col-qty">Quantity</div>
        <div class="col-price">Unit Price</div>
        <div class="col-total">Total</div>
      </div>
      <div class="items-list" id="itemsList">
        <div class="empty-state">
          <svg viewBox="0 0 24 24" stroke-width="1.5"><path d="M2.25 3h1.386c.51 0 .955.343 1.087.835l.383 1.437M7.5 14.25a3 3 0 00-3 3h15.75m-12.75-3h11.218c1.121-2.3 2.1-4.684 2.924-7.138a60.114 60.114 0 00-16.536-1.84M7.5 14.25L5.106 5.272M6 20.25a.75.75 0 11-1.5 0 .75.75 0 011.5 0zm12.75 0a.75.75 0 11-1.5 0 .75.75 0 011.5 0z"/></svg>
          <p>Ready for next transaction</p>
        </div>
      </div>
    </div>
    <div class="summary-pane">
      <div>
        <div class="total-box">
          <div class="total-label">Total Amount Due</div>
          <div class="total-amount" id="grandTotal">Rs. 0.00</div>
        </div>
        <div class="summary-card">
          <div class="summary-line">
            <span>Subtotal</span>
            <span id="subtotal">Rs. 0.00</span>
          </div>
          <div class="summary-line highlight" id="discountRow" style="display:none;">
            <span>Discount Applied</span>
            <span id="discount">-Rs. 0.00</span>
          </div>
          <div class="summary-line" id="taxRow" style="display:none;">
            <span>Order Tax</span>
            <span id="tax">Rs. 0.00</span>
          </div>
        </div>
        <div class="payment-box" id="paymentBox" style="display:none;">
          <div class="summary-line">
            <span>Amount Paid</span>
            <span id="amountPaid">Rs. 0.00</span>
          </div>
          <div class="summary-line">
            <span>Change Due</span>
            <span id="changeDue" class="change-highlight">Rs. 0.00</span>
          </div>
        </div>
      </div>
      <div class="status-banner" id="statusBanner">
        Scanning Items...
      </div>
    </div>
  </div>
  <script>
    function esc(v) {
      return String(v == null ? '' : v)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#39;');
    }
    const apiToken = new URLSearchParams(window.location.search).get('token') || '';
    const authHeaders = apiToken ? { 'Authorization': 'Bearer ' + apiToken } : {};

    async function updateDisplay() {
      try {
        const res = await fetch('/api/customer-display', { headers: authHeaders });
        if (res.ok) {
          const d = await res.json();
          document.getElementById('storeName').textContent = d.businessName || 'Smart POS';
          document.getElementById('customerGreeting').textContent = (d.customerName ? 'Customer: ' + d.customerName : 'Welcome Customer');
          const cur = d.currency || 'Rs.';
          const safeCur = esc(cur);
          document.getElementById('grandTotal').textContent = cur + ' ' + Number(d.grandTotal || 0).toFixed(2);
          document.getElementById('subtotal').textContent = cur + ' ' + Number(d.subtotal || 0).toFixed(2);
          
          if (d.discount > 0) {
            document.getElementById('discountRow').style.display = 'flex';
            document.getElementById('discount').textContent = '-' + cur + ' ' + Number(d.discount).toFixed(2);
          } else {
            document.getElementById('discountRow').style.display = 'none';
          }

          if (d.tax > 0) {
            document.getElementById('taxRow').style.display = 'flex';
            document.getElementById('tax').textContent = cur + ' ' + Number(d.tax).toFixed(2);
          } else {
            document.getElementById('taxRow').style.display = 'none';
          }

          if (d.amountPaid > 0) {
            document.getElementById('paymentBox').style.display = 'block';
            document.getElementById('amountPaid').textContent = cur + ' ' + Number(d.amountPaid).toFixed(2);
            document.getElementById('changeDue').textContent = cur + ' ' + Number(d.changeDue).toFixed(2);
          } else {
            document.getElementById('paymentBox').style.display = 'none';
          }

          const banner = document.getElementById('statusBanner');
          if (d.status === 'completed') {
            banner.className = 'status-banner completed';
            banner.textContent = 'Transaction Complete • Thank You!';
            document.getElementById('statusBadge').textContent = 'Completed';
          } else if (d.items && d.items.length > 0) {
            banner.className = 'status-banner';
            banner.textContent = 'Scanning Items (' + d.items.length + ' in cart)';
            document.getElementById('statusBadge').textContent = 'In Progress';
          } else {
            banner.className = 'status-banner';
            banner.textContent = 'Welcome! Ready for your purchase.';
            document.getElementById('statusBadge').textContent = 'Ready';
          }

          const listEl = document.getElementById('itemsList');
          if (!d.items || d.items.length === 0) {
            listEl.innerHTML = '<div class="empty-state"><svg viewBox="0 0 24 24" stroke-width="1.5"><path d="M2.25 3h1.386c.51 0 .955.343 1.087.835l.383 1.437M7.5 14.25a3 3 0 00-3 3h15.75m-12.75-3h11.218c1.121-2.3 2.1-4.684 2.924-7.138a60.114 60.114 0 00-16.536-1.84M7.5 14.25L5.106 5.272M6 20.25a.75.75 0 11-1.5 0 .75.75 0 011.5 0zm12.75 0a.75.75 0 11-1.5 0 .75.75 0 011.5 0z"/></svg><p>Ready for next transaction</p></div>';
          } else {
            let html = '';
            for (const it of d.items) {
              const q = Number(it.quantity || 1);
              const qStr = (q % 1 === 0 ? q : q.toFixed(2)) + (it.unit ? ' ' + esc(it.unit) : '');
              html += '<div class="item-row">' +
                '<div class="col-name">' + esc(it.name || 'Item') + '</div>' +
                '<div class="col-qty">' + qStr + '</div>' +
                '<div class="col-price">' + safeCur + ' ' + Number(it.price || 0).toFixed(2) + '</div>' +
                '<div class="col-total">' + safeCur + ' ' + Number(it.subtotal || 0).toFixed(2) + '</div>' +
                '</div>';
            }
            listEl.innerHTML = html;
          }
        }
      } catch (err) {}
      setTimeout(updateDisplay, 600);
    }
    updateDisplay();
  </script>
</body>
</html>''';
  }

  String _renderWaiterOrderingHtml() {
    return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <title>SmartPOS - Waiter Mobile Order Terminal</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }
    body { background-color: #0b0f19; color: #f8fafc; min-height: 100vh; display: flex; flex-direction: column; padding-bottom: 90px; }
    header { background: #1e293b; padding: 14px 18px; display: flex; justify-content: space-between; align-items: center; border-bottom: 1px solid #334155; position: sticky; top: 0; z-index: 100; }
    .header-title { font-size: 16px; font-weight: 800; color: #ffffff; }
    .header-sub { font-size: 11px; color: #94a3b8; }
    .table-select { background: #0f172a; color: #38bdf8; border: 1.5px solid #0284c7; padding: 6px 12px; border-radius: 8px; font-weight: 700; font-size: 13px; outline: none; }
    .category-scroll { display: flex; overflow-x: auto; gap: 8px; padding: 12px 16px; background: #0f172a; border-bottom: 1px solid #1e293b; white-space: nowrap; -webkit-overflow-scrolling: touch; }
    .category-chip { background: #1e293b; color: #94a3b8; padding: 6px 14px; border-radius: 999px; font-size: 12px; font-weight: 600; cursor: pointer; border: 1px solid #334155; }
    .category-chip.active { background: #0284c7; color: white; border-color: #38bdf8; }
    .menu-container { padding: 14px 16px; display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 12px; }
    .item-card { background: #1e293b; border: 1px solid #334155; border-radius: 12px; padding: 12px; display: flex; flex-direction: column; justify-content: space-between; cursor: pointer; transition: transform 0.1s; }
    .item-card:active { transform: scale(0.97); }
    .item-name { font-size: 13px; font-weight: 700; color: #ffffff; margin-bottom: 4px; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
    .item-price { font-size: 14px; font-weight: 900; color: #10b981; }
    .item-cat { font-size: 10px; color: #64748b; margin-bottom: 6px; }
    .btn-add { background: #0284c7; color: white; border: none; border-radius: 6px; padding: 6px; font-size: 12px; font-weight: bold; margin-top: 8px; cursor: pointer; width: 100%; }
    .cart-bar { position: fixed; bottom: 0; left: 0; right: 0; background: #1e293b; border-top: 2px solid #0284c7; padding: 12px 18px; display: flex; justify-content: space-between; align-items: center; z-index: 200; box-shadow: 0 -4px 12px rgba(0,0,0,0.4); }
    .cart-summary { display: flex; flex-direction: column; }
    .cart-total { font-size: 18px; font-weight: 900; color: #10b981; }
    .cart-count { font-size: 11px; color: #94a3b8; }
    .btn-send { background: #10b981; color: white; border: none; border-radius: 8px; padding: 10px 18px; font-size: 14px; font-weight: 800; cursor: pointer; }
    .btn-send:disabled { background: #475569; opacity: 0.6; }
    .toast { position: fixed; top: 20px; left: 50%; transform: translateX(-50%); background: #10b981; color: white; padding: 10px 20px; border-radius: 999px; font-size: 13px; font-weight: bold; z-index: 999; display: none; box-shadow: 0 4px 12px rgba(0,0,0,0.5); }
  </style>
</head>
<body>
  <div id="toast" class="toast">KOT Sent to Kitchen!</div>
  <header>
    <div>
      <div class="header-title">SmartPOS Waiter</div>
      <div class="header-sub">Mobile Table Ordering</div>
    </div>
    <select id="tableSelect" class="table-select">
      <option value="Table 1">Table 1</option>
      <option value="Table 2">Table 2</option>
      <option value="Table 3">Table 3</option>
      <option value="Table 4">Table 4</option>
      <option value="Table 5">Table 5</option>
      <option value="Table 6">Table 6</option>
      <option value="Table 7">Table 7</option>
      <option value="Table 8">Table 8</option>
      <option value="Table 9">Table 9</option>
      <option value="Table 10">Table 10</option>
      <option value="Takeaway">Takeaway</option>
    </select>
  </header>

  <div id="categoryContainer" class="category-scroll">
    <div class="category-chip active" onclick="filterCat('All')">All Items</div>
  </div>

  <div id="menuContainer" class="menu-container">
    <div style="grid-column: 1/-1; text-align: center; color: #64748b; padding: 40px;">Loading menu items...</div>
  </div>

  <div class="cart-bar">
    <div class="cart-summary">
      <div id="cartTotal" class="cart-total">Rs. 0.00</div>
      <div id="cartCount" class="cart-count">0 items selected</div>
    </div>
    <button id="btnSend" class="btn-send" onclick="sendKotOrder()" disabled>Send KOT</button>
  </div>

  <script>
    function esc(v) {
      return String(v == null ? '' : v)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#39;');
    }
    const apiToken = new URLSearchParams(window.location.search).get('token') || '';
    const authHeaders = apiToken ? { 'Authorization': 'Bearer ' + apiToken } : {};

    let allProducts = [];
    let cart = {};
    let activeCategory = 'All';
    let currencySymbol = 'Rs.';

    async function loadMenu() {
      try {
        const res = await fetch('/api/waiter/menu', { headers: authHeaders });
        if (!res.ok) throw new Error('HTTP ' + res.status);
        const data = await res.json();
        allProducts = data.products || [];
        currencySymbol = data.currency || 'Rs.';
        renderCategories();
        renderMenu();
        updateCartBar();
      } catch (e) {
        document.getElementById('menuContainer').innerHTML = '<div style="grid-column:1/-1;text-align:center;color:#ef4444;">Failed to load menu. Check LAN connection &amp; API token.</div>';
      }
    }

    function renderCategories() {
      const cats = ['All', ...new Set(allProducts.map(p => p.category_name || 'General'))];
      const container = document.getElementById('categoryContainer');
      container.innerHTML = '';
      cats.forEach(c => {
        const chip = document.createElement('div');
        chip.className = 'category-chip ' + (c === activeCategory ? 'active' : '');
        chip.textContent = c === 'All' ? 'All Items' : c;
        chip.addEventListener('click', () => filterCat(c));
        container.appendChild(chip);
      });
    }

    function filterCat(cat) {
      activeCategory = cat;
      renderCategories();
      renderMenu();
    }

    function renderMenu() {
      const container = document.getElementById('menuContainer');
      const filtered = activeCategory === 'All' ? allProducts : allProducts.filter(p => (p.category_name || 'General') === activeCategory);
      if (filtered.length === 0) {
        container.innerHTML = '<div style="grid-column: 1/-1; text-align: center; color: #64748b; padding: 40px;">No items in this category.</div>';
        return;
      }
      container.innerHTML = filtered.map(p => {
        const idNum = Number(p.id || 0);
        const qty = cart[idNum]?.qty || 0;
        return '<div class="item-card" onclick="addToCart(' + idNum + ')">' +
          '<div>' +
            '<div class="item-name">' + esc(p.name) + '</div>' +
            '<div class="item-cat">' + esc(p.category_name || 'General') + '</div>' +
          '</div>' +
          '<div>' +
            '<div class="item-price">' + esc(currencySymbol) + ' ' + Number(p.selling_price || 0).toFixed(2) + '</div>' +
            '<button class="btn-add">' + (qty > 0 ? ('Added (' + qty + ')') : '+ Add') + '</button>' +
          '</div>' +
        '</div>';
      }).join('');
    }

    function addToCart(id) {
      const p = allProducts.find(x => Number(x.id) === Number(id));
      if (!p) return;
      if (!cart[id]) {
        cart[id] = { id: p.id, name: p.name, price: Number(p.selling_price || 0), qty: 1 };
      } else {
        cart[id].qty += 1;
      }
      updateCartBar();
      renderMenu();
    }

    function updateCartBar() {
      let count = 0;
      let total = 0;
      for (const id in cart) {
        count += cart[id].qty;
        total += cart[id].qty * cart[id].price;
      }
      document.getElementById('cartTotal').textContent = currencySymbol + ' ' + total.toFixed(2);
      document.getElementById('cartCount').textContent = count + ' items selected';
      document.getElementById('btnSend').disabled = count === 0;
    }

    async function sendKotOrder() {
      const table = document.getElementById('tableSelect').value;
      const itemsList = Object.values(cart);
      if (itemsList.length === 0) return;

      const btn = document.getElementById('btnSend');
      btn.disabled = true;
      btn.textContent = 'Sending...';

      try {
        const res = await fetch('/api/waiter/order', {
          method: 'POST',
          headers: Object.assign({ 'Content-Type': 'application/json' }, authHeaders),
          body: JSON.stringify({
            tableNo: table,
            items: itemsList
          })
        });
        if (res.ok) {
          showToast('KOT Sent for ' + table + '!');
          cart = {};
          renderMenu();
        } else {
          alert('Failed to send order');
        }
      } catch (err) {
        alert('Network error sending order to POS server');
      } finally {
        btn.textContent = 'Send KOT';
        updateCartBar();
      }
    }

    function showToast(msg) {
      const t = document.getElementById('toast');
      t.textContent = msg;
      t.style.display = 'block';
      setTimeout(() => { t.style.display = 'none'; }, 2500);
    }

    loadMenu();
  </script>
</body>
</html>''';
  }
}
