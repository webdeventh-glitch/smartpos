import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../services/app_logger.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';

/// Shared base class for all SQLite domain repositories.
///
/// Accepts an optional [DatabaseService] instance (useful for isolated unit
/// testing) and falls back dynamically to [DatabaseService.instance].
abstract class BaseRepository {
  /// When `true`, repository mutations also reject calls where `AuthService.currentUser == null`.
  static bool enforceStrictUnauthenticatedRbac = false;

  final DatabaseService? _injectedDbService;

  const BaseRepository([DatabaseService? dbService])
      : _injectedDbService = dbService;

  DatabaseService get dbService =>
      _injectedDbService ?? DatabaseService.instance;

  Database get db => dbService.db;

  /// Enforces repository-level RBAC against the active authenticated user session.
  void requirePermission(String permission, {List<String> anyOf = const []}) {
    if (DatabaseService.suppressSync) return;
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
      if (safeLocId == 1) {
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
}
