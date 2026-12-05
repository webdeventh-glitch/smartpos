import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import 'app_logger.dart';
import 'database_service.dart';
import 'qulop_service.dart';

enum SyncState { idle, checking, syncing, success, error, offline }

class SyncStatusInfo {
  final SyncState state;
  final String mode; // 'offline', 'hybrid', 'online'
  final int pendingCount;
  final String message;
  final DateTime? lastSync;
  final bool isServerReachable;

  const SyncStatusInfo({
    this.state = SyncState.idle,
    this.mode = 'offline',
    this.pendingCount = 0,
    this.message = 'System ready',
    this.lastSync,
    this.isServerReachable = false,
  });

  SyncStatusInfo copyWith({
    SyncState? state,
    String? mode,
    int? pendingCount,
    String? message,
    DateTime? lastSync,
    bool? isServerReachable,
  }) {
    return SyncStatusInfo(
      state: state ?? this.state,
      mode: mode ?? this.mode,
      pendingCount: pendingCount ?? this.pendingCount,
      message: message ?? this.message,
      lastSync: lastSync ?? this.lastSync,
      isServerReachable: isServerReachable ?? this.isServerReachable,
    );
  }
}

class CloudSyncService {
  static final ValueNotifier<SyncStatusInfo> syncNotifier =
      ValueNotifier<SyncStatusInfo>(const SyncStatusInfo());

  static Timer? _autoSyncTimer;
  static bool _isSyncing = false;

  /// Clean base URL by removing trailing slashes
  static String _cleanUrl(String rawUrl) {
    var url = rawUrl.trim();
    if (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// Initialize service state and pending counter
  static Future<void> initialize(BusinessSettings settings) async {
    try {
      final db = await DatabaseService.initialize();
      final pending = await db.syncRepo.getPendingCloudSyncCount();
      DateTime? lastSyncTime;
      if (settings.lastSyncTimestamp.isNotEmpty) {
        lastSyncTime = DateTime.tryParse(settings.lastSyncTimestamp);
      }

      syncNotifier.value = SyncStatusInfo(
        state: settings.isOfflineOnly ? SyncState.offline : SyncState.idle,
        mode: settings.syncMode,
        pendingCount: pending,
        lastSync: lastSyncTime,
        message: settings.isOfflineOnly
            ? 'Offline SQLite active (no sync)'
            : '$pending changes queued for sync',
      );

      DatabaseService.onSyncQueueUpdated = refreshPendingCount;

      if (settings.hasOnlineSync && settings.syncAutoIntervalMinutes > 0) {
        final lic = QulopService.qulopNotifier.value ??
            await QulopService.checkCurrentQulop(settings);
        if (lic.isValid && lic.allowsHybridSync) {
          startPeriodicSync(settings);
        } else {
          syncNotifier.value = syncNotifier.value.copyWith(
            state: SyncState.offline,
            message:
                'Cloud sync paused: ${lic.accessModeLabel} license does not include Cloud Sync.',
          );
        }
      }
    } catch (e, st) {
      AppLogger.error(
          'CloudSyncService', 'Failed initializing cloud sync state', e, st);
    }
  }

  /// Refresh pending items counter for badge & UI displays
  static Future<void> refreshPendingCount() async {
    try {
      final db = await DatabaseService.initialize();
      final count = await db.syncRepo.getPendingCloudSyncCount();
      syncNotifier.value = syncNotifier.value.copyWith(
        pendingCount: count,
        message: syncNotifier.value.mode == 'offline'
            ? 'Offline SQLite active (no sync)'
            : '$count changes queued for sync',
      );
    } catch (e, st) {
      AppLogger.warning(
          'CloudSyncService', 'Failed refreshing pending sync count', e, st);
    }
  }

  /// Test connectivity to the Laravel / MySQL REST API endpoint
  static Future<Map<String, dynamic>> testConnection({
    required String serverUrl,
    required String apiKey,
  }) async {
    final clean = _cleanUrl(serverUrl);
    if (clean.isEmpty) {
      return {
        'success': false,
        'message':
            'Server URL cannot be empty (e.g. http://localhost:8000/api)',
        'latencyMs': 0,
      };
    }

    final stopwatch = Stopwatch()..start();
    try {
      final endpoint = Uri.parse('$clean/health');
      final res = await http.get(
        endpoint,
        headers: {
          'Accept': 'application/json',
          if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
        },
      ).timeout(const Duration(seconds: 6));

      stopwatch.stop();
      final latency = stopwatch.elapsedMilliseconds;

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return {
          'success': true,
          'message':
              'Connected to Laravel/MySQL Backend (${latency}ms) - Status: ${res.statusCode}',
          'latencyMs': latency,
        };
      } else {
        return {
          'success': false,
          'message':
              'Server responded with HTTP ${res.statusCode}: ${res.body}',
          'latencyMs': latency,
        };
      }
    } catch (e) {
      stopwatch.stop();
      return {
        'success': false,
        'message':
            'Connection failed: ${e.toString().replaceAll('Exception:', '').trim()}',
        'latencyMs': stopwatch.elapsedMilliseconds,
      };
    }
  }

  /// Execute bidirectional sync (Push local pending items to Laravel/MySQL, then Pull new items)
  static Future<Map<String, dynamic>> syncNow(BusinessSettings settings) async {
    if (_isSyncing) {
      return {
        'success': false,
        'pushed': 0,
        'pulled': 0,
        'message': 'A cloud sync cycle is already in progress.',
      };
    }

    if (settings.isOfflineOnly) {
      return {
        'success': true,
        'pushed': 0,
        'pulled': 0,
        'message':
            'Offline Mode is active. All data remains in local SQLite without network sync.',
      };
    }

    _isSyncing = true;
    try {
      final lic = await QulopService.checkCurrentQulop(settings);
      if (!lic.isValid || !lic.allowsHybridSync) {
        final msg = !lic.isValid
            ? 'Cloud sync blocked: License is inactive (${lic.message}).'
            : 'Cloud sync blocked: Your license plan (${lic.accessModeLabel}) does not allow Hybrid / Online Cloud Sync.';
        syncNotifier.value = syncNotifier.value.copyWith(
          state: SyncState.error,
          message: msg,
        );
        return {
          'success': false,
          'pushed': 0,
          'pulled': 0,
          'message': msg,
        };
      }

      final serverUrl = _cleanUrl(settings.syncServerUrl);
      if (serverUrl.isEmpty) {
        syncNotifier.value = syncNotifier.value.copyWith(
          state: SyncState.error,
          message: 'Sync failed: Server URL not configured',
        );
        return {
          'success': false,
          'pushed': 0,
          'pulled': 0,
          'message':
              'Server URL is empty. Please set your Laravel backend URL in Sync Settings.',
        };
      }

      final db = await DatabaseService.initialize();
      final initialPending = await db.syncRepo.getPendingCloudSyncCount();

      syncNotifier.value = syncNotifier.value.copyWith(
        state: SyncState.syncing,
        pendingCount: initialPending,
        message: 'Syncing $initialPending items with Laravel / MySQL server...',
      );

      int pushedCount = 0;
      int pulledCount = 0;

      try {
        // 1. PUSH PHASE: Drain all pending local changes in batches of 100
        final seenBatchIds = <int>{};
        for (int batchIdx = 0; batchIdx < 50; batchIdx++) {
          final rawPending =
              await db.syncRepo.getPendingCloudSyncItems(limit: 100);
          final pendingItems = rawPending
              .where((item) => seenBatchIds.add(item['id'] as int))
              .toList();
          if (pendingItems.isEmpty) break;

          final pushPayload = {
            'branch_id': settings.syncBranchId,
            'timestamp': DateTime.now().toIso8601String(),
            'batch': pendingItems.map((item) {
              Object? decodedPayload;
              try {
                decodedPayload =
                    jsonDecode(item['payload_json'] as String? ?? '{}');
              } catch (_) {
                decodedPayload = <String, dynamic>{};
              }
              return {
                'queue_id': item['id'],
                'entity_type': item['entity_type'],
                'entity_id': item['entity_id'],
                'action': item['action'],
                'payload': decodedPayload,
                'created_at': item['created_at'],
              };
            }).toList(),
          };

          final pushUri = Uri.parse('$serverUrl/sync/push');
          final pushRes = await http
              .post(
                pushUri,
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                  if (settings.syncApiKey.isNotEmpty)
                    'Authorization': 'Bearer ${settings.syncApiKey}',
                },
                body: jsonEncode(pushPayload),
              )
              .timeout(const Duration(seconds: 15));

          final allIds = pendingItems.map((e) => e['id'] as int).toList();
          if (pushRes.statusCode >= 200 && pushRes.statusCode < 300) {
            Map<String, dynamic>? pushBody;
            try {
              final decoded = jsonDecode(pushRes.body);
              if (decoded is Map<String, dynamic>) pushBody = decoded;
            } catch (_) {}

            if (pushBody != null &&
                pushBody['acked_queue_ids'] is List<dynamic>) {
              final ackedIds = (pushBody['acked_queue_ids'] as List<dynamic>)
                  .map((e) => (e as num?)?.toInt())
                  .whereType<int>()
                  .toList();
              await db.markSyncItemsDone(ackedIds);
              pushedCount += ackedIds.length;

              final failedIdsRecorded = <int>[];
              if (pushBody['failed_items'] is List<dynamic>) {
                for (final fail
                    in (pushBody['failed_items'] as List<dynamic>)) {
                  if (fail is Map) {
                    final fId = (fail['queue_id'] as num?)?.toInt();
                    final err =
                        (fail['error'] ?? 'Remote sync item error').toString();
                    if (fId != null) {
                      failedIdsRecorded.add(fId);
                      await db.syncRepo.recordSyncAttemptFailure([fId], err);
                    }
                  }
                }
              }
              if (ackedIds.isEmpty && failedIdsRecorded.isEmpty) {
                await db.syncRepo.recordSyncAttemptFailure(
                  allIds,
                  'Remote server returned empty acknowledgment.',
                );
                break;
              }
            } else {
              await db.markSyncItemsDone(allIds);
              pushedCount += allIds.length;
            }
          } else {
            await db.syncRepo.recordSyncAttemptFailure(
              allIds,
              'HTTP ${pushRes.statusCode}: ${pushRes.body}',
            );
            throw Exception(
                'Push failed HTTP ${pushRes.statusCode}: ${pushRes.body}');
          }
          if (rawPending.length < 100) break;
        }

        // 2. PULL PHASE: Retrieve remote changes since lastSyncTimestamp (paginated)
        int productCursor = 0;
        int customerCursor = 0;
        String? serverTimestamp;

        for (int page = 0; page < 10; page++) {
          final pullUri = Uri.parse(
            '$serverUrl/sync/pull?since=${Uri.encodeComponent(settings.lastSyncTimestamp)}'
            '&branch_id=${settings.syncBranchId}'
            '&limit=200'
            '&product_cursor=$productCursor'
            '&customer_cursor=$customerCursor',
          );
          final pullRes = await http.get(
            pullUri,
            headers: {
              'Accept': 'application/json',
              if (settings.syncApiKey.isNotEmpty)
                'Authorization': 'Bearer ${settings.syncApiKey}',
            },
          ).timeout(const Duration(seconds: 15));

          if (pullRes.statusCode < 200 || pullRes.statusCode >= 300) {
            throw Exception(
                'Pull failed HTTP ${pullRes.statusCode}: ${pullRes.body}');
          }

          final pullData = jsonDecode(pullRes.body);
          if (pullData is! Map<String, dynamic>) break;
          if (pullData['timestamp'] is String &&
              (pullData['timestamp'] as String).trim().isNotEmpty) {
            serverTimestamp = (pullData['timestamp'] as String).trim();
          }

          final data = pullData['data'];
          if (data is Map<String, dynamic>) {
            // Suppress outbound sync queue strictly in this Zone while applying
            // pulled remote entities so pulled records never echo back and
            // concurrent UI ops are never affected.
            await DatabaseService.runWithSyncSuppressed(() async {
              if (data['products'] is List) {
                for (final raw in (data['products'] as List)) {
                  if (raw is Map<String, dynamic>) {
                    final sku = (raw['sku'] ?? '').toString().trim();
                    final barcode = (raw['barcode'] ?? '').toString().trim();
                    final code = sku.isNotEmpty ? sku : barcode;
                    if (code.isNotEmpty) {
                      final existing = await db.getProductByCode(code);
                      final p = existing != null
                          ? existing.copyWith(
                              name: (raw['name'] ?? existing.name).toString(),
                              sku: sku.isNotEmpty ? sku : existing.sku,
                              barcode: barcode.isNotEmpty
                                  ? barcode
                                  : existing.barcode,
                              categoryName: (raw['category_name'] ??
                                      existing.categoryName)
                                  .toString(),
                              brandName:
                                  (raw['brand_name'] ?? existing.brandName)
                                      .toString(),
                              unit: (raw['unit'] ?? existing.unit).toString(),
                              purchasePrice:
                                  (raw['purchase_price'] as num?)?.toDouble() ??
                                      double.tryParse(
                                          raw['purchase_price']?.toString() ??
                                              '') ??
                                      existing.purchasePrice,
                              sellingPrice: (raw['selling_price'] as num?)
                                      ?.toDouble() ??
                                  double.tryParse(
                                      raw['selling_price']?.toString() ?? '') ??
                                  existing.sellingPrice,
                              stockQuantity:
                                  (raw['stock_quantity'] as num?)?.toDouble() ??
                                      double.tryParse(
                                          raw['stock_quantity']?.toString() ??
                                              '') ??
                                      existing.stockQuantity,
                              alertQuantity:
                                  (raw['alert_quantity'] as num?)?.toDouble() ??
                                      double.tryParse(
                                          raw['alert_quantity']?.toString() ??
                                              '') ??
                                      existing.alertQuantity,
                              batchNumber: raw['batch_number']?.toString() ??
                                  existing.batchNumber,
                              expiryDate: raw['expiry_date']?.toString() ??
                                  existing.expiryDate,
                            )
                          : Product(
                              name:
                                  (raw['name'] ?? 'Unnamed Product').toString(),
                              sku: sku.isNotEmpty ? sku : code,
                              barcode: barcode.isNotEmpty ? barcode : code,
                              categoryName: (raw['category_name'] ?? 'General')
                                  .toString(),
                              brandName:
                                  (raw['brand_name'] ?? 'Standard').toString(),
                              unit: (raw['unit'] ?? 'Pc').toString(),
                              purchasePrice:
                                  (raw['purchase_price'] as num?)?.toDouble() ??
                                      double.tryParse(
                                          raw['purchase_price']?.toString() ??
                                              '') ??
                                      0.0,
                              sellingPrice: (raw['selling_price'] as num?)
                                      ?.toDouble() ??
                                  double.tryParse(
                                      raw['selling_price']?.toString() ?? '') ??
                                  0.0,
                              stockQuantity:
                                  (raw['stock_quantity'] as num?)?.toDouble() ??
                                      double.tryParse(
                                          raw['stock_quantity']?.toString() ??
                                              '') ??
                                      0.0,
                              alertQuantity:
                                  (raw['alert_quantity'] as num?)?.toDouble() ??
                                      double.tryParse(
                                          raw['alert_quantity']?.toString() ??
                                              '') ??
                                      5.0,
                              batchNumber: raw['batch_number']?.toString(),
                              expiryDate: raw['expiry_date']?.toString(),
                            );
                      if (existing == null) {
                        await db.addProduct(p);
                      } else {
                        await db.updateProduct(p);
                      }
                      pulledCount++;
                    }
                  }
                }
              }
              if (data['customers'] is List) {
                final existingContacts = await db.getContacts();
                for (final raw in (data['customers'] as List)) {
                  if (raw is Map<String, dynamic>) {
                    final name = (raw['name'] ?? '').toString().trim();
                    if (name.isNotEmpty) {
                      final phone = (raw['phone'] ?? '').toString().trim();
                      final existing = existingContacts.where((c) {
                        if (c.name.toLowerCase() == name.toLowerCase()) {
                          return true;
                        }
                        if (phone.isNotEmpty && c.phone == phone) return true;
                        return false;
                      }).firstOrNull;

                      final contact = existing != null
                          ? Contact.fromMap({
                              ...existing.toMap(),
                              'customer_group_name': existing.customerGroupName,
                              'type': (raw['type'] ?? existing.type).toString(),
                              'name': name,
                              'business_name':
                                  raw['business_name']?.toString() ??
                                      existing.businessName,
                              'phone':
                                  phone.isNotEmpty ? phone : existing.phone,
                              'email':
                                  (raw['email'] ?? existing.email).toString(),
                              'address': (raw['address'] ?? existing.address)
                                  .toString(),
                              'balance': (raw['balance'] as num?)?.toDouble() ??
                                  double.tryParse(
                                      raw['balance']?.toString() ?? '') ??
                                  existing.balance,
                              'credit_limit': (raw['credit_limit'] as num?)
                                      ?.toDouble() ??
                                  double.tryParse(
                                      raw['credit_limit']?.toString() ?? '') ??
                                  existing.creditLimit,
                            })
                          : Contact(
                              type: (raw['type'] ?? 'customer').toString(),
                              name: name,
                              businessName: raw['business_name']?.toString(),
                              phone: phone,
                              email: (raw['email'] ?? '').toString(),
                              address: (raw['address'] ?? '').toString(),
                              balance: (raw['balance'] as num?)?.toDouble() ??
                                  double.tryParse(
                                      raw['balance']?.toString() ?? '') ??
                                  0.0,
                              creditLimit: (raw['credit_limit'] as num?)
                                      ?.toDouble() ??
                                  double.tryParse(
                                      raw['credit_limit']?.toString() ?? '') ??
                                  1000.0,
                            );
                      if (existing == null) {
                        await db.addContact(contact);
                      } else {
                        await db.updateContact(contact);
                      }
                      pulledCount++;
                    }
                  }
                }
              }
            });
          }

          final pagination = pullData['pagination'];
          if (pagination is Map<String, dynamic> &&
              pagination['has_more'] == true) {
            final nextProd =
                (pagination['next_product_cursor'] as num?)?.toInt() ??
                    productCursor;
            final nextCust =
                (pagination['next_customer_cursor'] as num?)?.toInt() ??
                    customerCursor;
            if (nextProd == productCursor && nextCust == customerCursor) {
              break;
            }
            productCursor = nextProd;
            customerCursor = nextCust;
          } else {
            break;
          }
        }

        // Reload fresh BusinessSettings from SQLite before stamping lastSyncTimestamp
        // so background sync NEVER overwrites concurrent UI edits to business_settings!
        final nowIso = serverTimestamp ?? DateTime.now().toIso8601String();
        final latestSettings = await db.getBusinessSettings();
        await DatabaseService.runWithSyncSuppressed(() async {
          await db.updateBusinessSettings(
            latestSettings.copyWith(lastSyncTimestamp: nowIso),
          );
        });

        final remainingPending = await db.syncRepo.getPendingCloudSyncCount();

        syncNotifier.value = syncNotifier.value.copyWith(
          state: SyncState.success,
          pendingCount: remainingPending,
          lastSync: DateTime.now(),
          isServerReachable: true,
          message:
              'Sync complete: Pushed $pushedCount items, pulled $pulledCount items',
        );

        return {
          'success': true,
          'pushed': pushedCount,
          'pulled': pulledCount,
          'message':
              'Successfully synced with Laravel / MySQL! ($pushedCount pushed, $pulledCount pulled)',
        };
      } catch (e) {
        final errorMsg = e.toString().replaceAll('Exception:', '').trim();
        final remaining = await db.syncRepo.getPendingCloudSyncCount();

        syncNotifier.value = syncNotifier.value.copyWith(
          state: SyncState.error,
          pendingCount: remaining,
          isServerReachable: false,
          message: 'Sync error: $errorMsg',
        );

        return {
          'success': false,
          'pushed': pushedCount,
          'pulled': pulledCount,
          'message': 'Sync error: $errorMsg',
        };
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// Setup auto-sync recurring timer (always reads latest DB settings on each tick)
  static void startPeriodicSync(BusinessSettings settings) {
    _autoSyncTimer?.cancel();
    if (settings.isOfflineOnly || settings.syncAutoIntervalMinutes <= 0) return;

    _autoSyncTimer = Timer.periodic(
      Duration(minutes: settings.syncAutoIntervalMinutes),
      (_) async {
        try {
          final db = DatabaseService.instanceOrNull;
          if (db == null || !db.db.isOpen) return;
          final freshSettings = await db.getBusinessSettings();
          if (freshSettings.isOfflineOnly) {
            stopPeriodicSync();
            return;
          }
          await syncNow(freshSettings);
        } catch (e, st) {
          AppLogger.warning(
              'CloudSyncService', 'Periodic sync tick failed', e, st);
        }
      },
    );
  }

  static void stopPeriodicSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }
}
