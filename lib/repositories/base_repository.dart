import 'dart:async';
import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../core/money.dart';
import '../services/app_logger.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../utils/currency_formatter.dart';

/// Shared base class for all SQLite domain repositories.
///
/// Accepts an optional [DatabaseService] instance (useful for isolated unit
/// testing) and falls back dynamically to [DatabaseService.instance].
abstract class BaseRepository {
  /// When `true`, repository mutations also reject calls where `AuthService.currentUser == null`.
  static bool enforceStrictUnauthenticatedRbac = false;

  static final Object _lanServiceAuthZoneKey = Object();

  /// Executes an authenticated LAN/system API callback (where HTTP Bearer/HMAC auth
  /// was already verified at the API boundary) with system RBAC authorization.
  static Future<T> runWithSystemServiceAuth<T>(Future<T> Function() action) {
    return runZoned(action, zoneValues: {_lanServiceAuthZoneKey: true});
  }

  final DatabaseService? _injectedDbService;

  const BaseRepository([DatabaseService? dbService])
      : _injectedDbService = dbService;

  DatabaseService get dbService =>
      _injectedDbService ?? DatabaseService.instance;

  Database get db => dbService.db;

  /// Enforces repository-level RBAC against the active authenticated user session.
  void requirePermission(String permission, {List<String> anyOf = const []}) {
    if (DatabaseService.suppressSync) return;
    if (Zone.current[_lanServiceAuthZoneKey] == true) return;
    final actor = AuthService.currentUser;
    if (actor == null) {
      if (enforceStrictUnauthenticatedRbac) {
        throw StateError(
          'Permission denied: Authentication required for "$permission".',
        );
      }
      return;
    }
    if (!actor.isActive) {
      throw StateError(
        'Permission denied: User account "${actor.username}" is inactive.',
      );
    }
    if (actor.hasPermission(permission)) return;
    for (final alt in anyOf) {
      if (actor.hasPermission(alt)) return;
    }
    final needed = [permission, ...anyOf].join(' or ');
    throw StateError(
      'Permission denied: "$needed" is required for this operation.',
    );
  }

  /// Records a non-fatal CRUD entry in `activity_log` when sync suppression is off.
  Future<void> recordActivity({
    required String action,
    required String entityType,
    int? entityId,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
    DatabaseExecutor? txn,
  }) async {
    dbService.invalidateReportCache();
    if (DatabaseService.suppressSync) return;
    try {
      await dbService.authRepo.logActivity(
        action: action,
        entityType: entityType,
        entityId: entityId,
        oldValues: oldValues,
        newValues: newValues,
        txn: txn,
      );
    } catch (e, st) {
      AppLogger.warning(
        'ActivityLog',
        'Skipped activity log for $entityType/$action',
        e,
        st,
      );
    }
  }

  /// Resolves the default/HQ `business_locations.id` (preferring 1 when present,
  /// otherwise the first existing location row, falling back to 1).
  Future<int> resolveDefaultLocationId(DatabaseExecutor txn) async {
    try {
      final loc1 = await txn.query(
        'business_locations',
        columns: ['id'],
        where: 'id = 1',
        limit: 1,
      );
      if (loc1.isNotEmpty) return 1;
      final first = await txn.query(
        'business_locations',
        columns: ['id'],
        orderBy: 'id ASC',
        limit: 1,
      );
      if (first.isNotEmpty) {
        final id = (first.first['id'] as num?)?.toInt();
        if (id != null && id > 0) return id;
      }
    } catch (_) {
      // Fallback to 1 if business_locations does not exist yet.
    }
    return 1;
  }

  /// Inserts an outbound sync_queue entry inside an active transaction unless
  /// sync suppression is active (e.g., while pulling from MySQL / Cloud Sync).
  Future<void> queueSyncItemInTxn(
    DatabaseExecutor txn, {
    required String entityType,
    required String entityId,
    required String action,
    required Map<String, dynamic> payload,
  }) async {
    if (DatabaseService.suppressSync) return;
    await txn.insert('sync_queue', {
      'entity_type': entityType,
      'entity_id': entityId,
      'action': action,
      'payload_json': jsonEncode(payload),
      'status': 'pending',
      'retry_count': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Queues authoritative post-mutation product snapshots (`stock_quantity`,
  /// `purchase_price`, `selling_price`, batch/expiry, etc.) inside [txn] so
  /// MySQL / Cloud mirrors never stay stale and never overwrite local stock on restart.
  Future<void> queueProductSnapshotsInTxn(
    DatabaseExecutor txn,
    Iterable<int?> productIds,
  ) async {
    if (DatabaseService.suppressSync) return;
    final uniqueIds = productIds.whereType<int>().where((id) => id > 0).toSet();
    if (uniqueIds.isEmpty) return;
    final nowStr = DateTime.now().toIso8601String();
    for (final pid in uniqueIds) {
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [pid],
        limit: 1,
      );
      if (rows.isEmpty) continue;
      await txn.insert('sync_queue', {
        'entity_type': 'product',
        'entity_id': pid.toString(),
        'action': 'update',
        'payload_json': jsonEncode(rows.first),
        'status': 'pending',
        'retry_count': 0,
        'created_at': nowStr,
      });
    }
  }

  /// Triggers sync queue badge refresh, async MySQL push, and optional realtime stock broadcast.
  void notifySyncAndRealtime({
    bool stockChanged = false,
    String source = '',
    Map<String, dynamic>? extra,
  }) {
    if (!DatabaseService.suppressSync) {
      DatabaseService.onSyncQueueUpdated?.call();
      dbService.triggerAsyncMySqlSync();
    }
    if (stockChanged) {
      DatabaseService.onRealtimeEvent?.call('stock_changed', {
        if (source.isNotEmpty) 'source': source,
        ...?extra,
      });
    }
  }

  /// Atomically adjusts per-branch stock in `product_locations`.
  ///
  /// IMPORTANT: Call this BEFORE mutating `products.stock_quantity` so that if
  /// Location 1 has not been seeded in `product_locations` yet, its baseline
  /// is initialized from the pre-mutation `products.stock_quantity` (avoiding 2x deduction).
  Future<void> adjustLocationStock(
    DatabaseExecutor txn, {
    required int productId,
    required int locationId,
    required double delta,
    bool bootstrapFromGlobal = true,
  }) async {
    final safeLocId = locationId > 0 ? locationId : 1;
    final nowStr = DateTime.now().toIso8601String();
    final existing = await txn.query(
      'product_locations',
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, safeLocId],
      limit: 1,
    );
    if (existing.isEmpty) {
      double baseQty = 0.0;
      if (safeLocId == 1 && bootstrapFromGlobal) {
        final anyLocRows = await txn.query(
          'product_locations',
          columns: ['qty_available'],
          where: 'product_id = ?',
          whereArgs: [productId],
        );
        final otherLocSum = anyLocRows.fold<double>(
          0.0,
          (s, r) => s + ((r['qty_available'] as num?)?.toDouble() ?? 0.0),
        );
        final pRows = await txn.query(
          'products',
          columns: ['stock_quantity'],
          where: 'id = ?',
          whereArgs: [productId],
          limit: 1,
        );
        if (pRows.isNotEmpty) {
          final globalQty =
              (pRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
          baseQty = (globalQty - otherLocSum);
        }
      }
      await txn.insert('product_locations', {
        'product_id': productId,
        'location_id': safeLocId,
        'qty_available': baseQty + delta,
        'updated_at': nowStr,
      });
    } else {
      await txn.rawUpdate(
        'UPDATE product_locations SET qty_available = qty_available + ?, updated_at = ? WHERE product_id = ? AND location_id = ?',
        [delta, nowStr, productId, safeLocId],
      );
    }
  }

  /// Atomically adjusts stock for a product or specific product variation,
  /// keeping parent `products.stock_quantity` synchronized to the sum of
  /// all variation quantities when [variationId] is present.
  Future<void> adjustProductAndVariationStock(
    DatabaseExecutor txn, {
    required int productId,
    int? variationId,
    required double delta,
    bool clampAtZero = false,
  }) async {
    if (variationId != null) {
      final updatedVarRows = await txn.rawUpdate(
        clampAtZero
            ? 'UPDATE variations SET stock_quantity = MAX(0, stock_quantity + ?) WHERE id = ?'
            : 'UPDATE variations SET stock_quantity = stock_quantity + ? WHERE id = ?',
        [delta, variationId],
      );
      if (updatedVarRows > 0) {
        final sumRows = await txn.rawQuery(
          'SELECT COALESCE(SUM(stock_quantity), 0.0) AS total_stock FROM variations WHERE product_id = ?',
          [productId],
        );
        final total = (sumRows.first['total_stock'] as num?)?.toDouble() ?? 0.0;
        await txn.rawUpdate(
          'UPDATE products SET stock_quantity = ? WHERE id = ?',
          [total, productId],
        );
        return;
      }
    }

    await txn.rawUpdate(
      clampAtZero
          ? 'UPDATE products SET stock_quantity = MAX(0, stock_quantity + ?) WHERE id = ?'
          : 'UPDATE products SET stock_quantity = stock_quantity + ? WHERE id = ?',
      [delta, productId],
    );
  }

  /// Blocks mutations dated on or before `business_settings.fiscal_lock_date`.
  Future<void> enforceFiscalLock(
    DatabaseExecutor txn,
    String? transactionDate,
  ) async {
    if (DatabaseService.suppressSync) return;
    final raw = (transactionDate ?? '').trim();
    if (raw.length < 10) return;
    final docDay = raw.substring(0, 10);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(docDay)) return;
    try {
      final rows = await txn.query(
        'business_settings',
        columns: ['fiscal_lock_date'],
        where: 'id = 1',
        limit: 1,
      );
      if (rows.isEmpty) return;
      final lockDate = (rows.first['fiscal_lock_date'] as String? ?? '').trim();
      if (lockDate.length < 10) return;
      final lockDay = lockDate.substring(0, 10);
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(lockDay)) return;
      if (docDay.compareTo(lockDay) <= 0) {
        throw StateError(
          'Fiscal period locked through $lockDay. Transactions dated $docDay cannot be created or modified.',
        );
      }
    } catch (e) {
      if (e is StateError) rethrow;
    }
  }

  /// Resolves the backing `payment_accounts` row `(id, name)` for [paymentMethod].
  Future<(int?, String)> resolvePaymentAccount(
    DatabaseExecutor txn,
    String paymentMethod, {
    int? preferredAccountId,
    String? accountNameHint,
  }) async {
    final m = paymentMethod.trim().toLowerCase();
    final fallbackName =
        m == 'cash' ? 'Main Store Cash Drawer' : 'Primary Bank Account';
    if (m == 'credit' || m == 'credit_note' || m == 'balance_adjustment') {
      return (
        null,
        accountNameHint?.trim().isNotEmpty == true
            ? accountNameHint!.trim()
            : fallbackName
      );
    }

    if (preferredAccountId != null && preferredAccountId > 0) {
      final byId = await txn.query(
        'payment_accounts',
        columns: ['id', 'name'],
        where: 'id = ?',
        whereArgs: [preferredAccountId],
        limit: 1,
      );
      if (byId.isNotEmpty) {
        return (
          byId.first['id'] as int?,
          (byId.first['name'] as String?) ?? fallbackName,
        );
      }
    }

    final cleanHint = (accountNameHint ?? '').trim();
    if (cleanHint.isNotEmpty) {
      final typeFilter = m == 'cash'
          ? "AND LOWER(account_type) = 'cash'"
          : "AND LOWER(account_type) != 'cash'";
      final byNameTyped = await txn.query(
        'payment_accounts',
        columns: ['id', 'name'],
        where: 'LOWER(TRIM(name)) = LOWER(TRIM(?)) $typeFilter',
        whereArgs: [cleanHint],
        limit: 1,
      );
      if (byNameTyped.isNotEmpty) {
        return (
          byNameTyped.first['id'] as int?,
          (byNameTyped.first['name'] as String?) ?? cleanHint,
        );
      }
      final byName = await txn.query(
        'payment_accounts',
        columns: ['id', 'name'],
        where: 'LOWER(TRIM(name)) = LOWER(TRIM(?))',
        whereArgs: [cleanHint],
        limit: 1,
      );
      if (byName.isNotEmpty) {
        return (
          byName.first['id'] as int?,
          (byName.first['name'] as String?) ?? cleanHint,
        );
      }
    }

    if (m == 'cash') {
      final cashRows = await txn.query(
        'payment_accounts',
        columns: ['id', 'name'],
        where: "LOWER(account_type) = 'cash'",
        orderBy: 'id ASC',
        limit: 1,
      );
      if (cashRows.isNotEmpty) {
        return (
          cashRows.first['id'] as int?,
          (cashRows.first['name'] as String?) ?? 'Main Store Cash Drawer',
        );
      }
      return (null, cleanHint.isNotEmpty ? cleanHint : 'Cash Register');
    }

    // Card / bank_transfer / easypaisa / jazzcash / cheque -> prefer matching token, else first non-cash account
    final allNonCash = await txn.query(
      'payment_accounts',
      columns: ['id', 'name'],
      where: "LOWER(account_type) != 'cash'",
      orderBy: 'id ASC',
    );
    if (allNonCash.isNotEmpty) {
      final tokens =
          m.split('_').where((w) => w.length >= 3).toList(growable: false);
      final matched = allNonCash.where((r) {
        final nameLower = ((r['name'] as String?) ?? '').toLowerCase();
        return nameLower.contains(m) ||
            tokens.any((t) => nameLower.contains(t));
      });
      final chosen = matched.isNotEmpty ? matched.first : allNonCash.first;
      return (
        chosen['id'] as int?,
        (chosen['name'] as String?) ?? 'Primary Bank Account',
      );
    }
    return (null, cleanHint.isNotEmpty ? cleanHint : 'Main Bank Account');
  }

  /// When `true` (default in production), prevents any cash drawer or bank
  /// account from dropping below zero during outgoing payments or transfers.
  static bool enforceAccountBalanceGuard = true;

  /// Verifies that payment account [accountId] has at least [requiredAmount].
  Future<void> assertSufficientAccountBalance(
    DatabaseExecutor txn, {
    required int accountId,
    required String accountName,
    required double requiredAmount,
  }) async {
    if (!enforceAccountBalanceGuard || Money.toPaisa(requiredAmount) <= 0) {
      return;
    }
    final rows = await txn.query(
      'payment_accounts',
      columns: ['current_balance', 'opening_balance', 'account_type'],
      where: 'id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    double currentBal =
        (rows.first['current_balance'] as num?)?.toDouble() ?? 0.0;
    final accType =
        (rows.first['account_type'] as String? ?? '').trim().toLowerCase();

    // Self-heal if this is the Cash Drawer account and an active open Cash Register
    // holds physical cash higher than a stale/legacy current_balance.
    if (accType == 'cash' &&
        Money.toPaisa(currentBal) < Money.toPaisa(requiredAmount)) {
      final regRows = await txn.query(
        'cash_registers',
        columns: [
          'opening_amount',
          'total_sales_cash',
          'total_cash_in',
          'total_cash_out',
        ],
        where: "status = 'open'",
        orderBy: 'id DESC',
        limit: 1,
      );
      if (regRows.isNotEmpty) {
        final r = regRows.first;
        final drawerCash = Money.round2(
          ((r['opening_amount'] as num?)?.toDouble() ?? 0.0) +
              ((r['total_sales_cash'] as num?)?.toDouble() ?? 0.0) +
              ((r['total_cash_in'] as num?)?.toDouble() ?? 0.0) -
              ((r['total_cash_out'] as num?)?.toDouble() ?? 0.0),
        );
        if (Money.toPaisa(drawerCash) > Money.toPaisa(currentBal) &&
            drawerCash >= 0) {
          final openBal =
              (rows.first['opening_balance'] as num?)?.toDouble() ?? 0.0;
          final delta = Money.round2(drawerCash - currentBal);
          await txn.update(
            'payment_accounts',
            {
              'opening_balance': Money.round2(openBal + delta),
              'current_balance': drawerCash,
            },
            where: 'id = ?',
            whereArgs: [accountId],
          );
          currentBal = drawerCash;
        }
      }
    }

    if (Money.toPaisa(currentBal) < Money.toPaisa(requiredAmount)) {
      throw StateError(
        'Insufficient balance in "$accountName"! Available: ${CurrencyFormatter.exact(currentBal)}, Required: ${CurrencyFormatter.exact(requiredAmount)}. Please deposit funds or choose another account.',
      );
    }
  }

  /// Resolves the payment account for [paymentMethod] and atomically applies
  /// [delta] to `payment_accounts.current_balance` (skipping pending cheques
  /// and credit/credit_note methods).
  Future<(int?, String)> adjustPaymentAccountBalance(
    DatabaseExecutor txn, {
    required String paymentMethod,
    required double delta,
    int? preferredAccountId,
    String? accountNameHint,
    bool skipBalanceMutationForCheque = true,
  }) async {
    final resolved = await resolvePaymentAccount(
      txn,
      paymentMethod,
      preferredAccountId: preferredAccountId,
      accountNameHint: accountNameHint,
    );
    final m = paymentMethod.trim().toLowerCase();
    final isCheque = m == 'cheque';
    final isCredit =
        m == 'credit' || m == 'credit_note' || m == 'balance_adjustment';
    if (resolved.$1 != null &&
        Money.toPaisa(delta) != 0 &&
        !isCredit &&
        !(skipBalanceMutationForCheque && isCheque)) {
      if (delta < 0) {
        await assertSufficientAccountBalance(
          txn,
          accountId: resolved.$1!,
          accountName: resolved.$2,
          requiredAmount: Money.round2(-delta),
        );
      }
      await txn.rawUpdate(
        'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
        [Money.round2(delta), resolved.$1],
      );
    }
    return resolved;
  }

  /// Resolves the current authenticated actor's display/username for soft-delete audit attribution.
  String get currentActorName {
    final user = AuthService.currentUser;
    if (user == null) return 'System';
    final uname = user.username.trim();
    if (uname.isNotEmpty) return uname;
    final fname = user.name.trim();
    return fname.isNotEmpty ? fname : 'System';
  }

  /// Marks a row in [table] as soft-deleted (`deleted_at`, `deleted_by`, `delete_reason`)
  /// so audit trails remain intact while active queries exclude it (`deleted_at IS NULL`).
  Future<int> softDeleteRow(
    DatabaseExecutor exec,
    String table,
    int id, {
    String? reason,
    Map<String, Object?> extraUpdates = const {},
  }) async {
    final now = DateTime.now().toIso8601String();
    final values = <String, Object?>{
      ...extraUpdates,
      'deleted_at': now,
      'deleted_by': currentActorName,
      if (reason != null && reason.trim().isNotEmpty)
        'delete_reason': reason.trim(),
    };
    return exec.update(
      table,
      values,
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
    );
  }

  /// Blocks deleting/voiding a financial transaction linked to an already-closed
  /// cash register shift so historical Z-report reconciliations cannot be corrupted.
  Future<void> enforceRegisterNotClosed(
    DatabaseExecutor txn,
    int? cashRegisterId, {
    String entityLabel = 'transaction',
  }) async {
    if (DatabaseService.suppressSync ||
        cashRegisterId == null ||
        cashRegisterId <= 0) {
      return;
    }
    final rows = await txn.query(
      'cash_registers',
      columns: ['status', 'closed_at'],
      where: 'id = ?',
      whereArgs: [cashRegisterId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final status = (rows.first['status'] as String? ?? '').trim().toLowerCase();
    if (status == 'closed') {
      throw StateError(
        'Cannot delete this $entityLabel because Cash Register shift #$cashRegisterId is already closed. '
        'Record a Return / Adjustment instead to preserve Z-report audit integrity.',
      );
    }
  }
}
