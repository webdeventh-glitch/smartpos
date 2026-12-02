import 'package:intl/intl.dart';
import '../core/money.dart';
import '../models/models.dart';
import 'base_repository.dart';
import 'report_repository.dart';

/// Manages active cashier till sessions (open, track shift totals, close).
class RegisterRepository extends BaseRepository {
  const RegisterRepository([super.dbService]);

  Future<CashRegister?> getActiveRegister() async {
    final rows = await db.query(
      'cash_registers',
      where: 'status = ?',
      whereArgs: ['open'],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isNotEmpty) return CashRegister.fromMap(rows.first);
    return null;
  }

  Future<void> openRegister(
    String cashierName,
    double openingAmount, {
    String note = '',
  }) async {
    requirePermission('pos.register_manage', anyOf: const ['pos.access']);
    final now = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    await db.transaction((txn) async {
      // Close any lingering prior open register session
      await txn.update(
        'cash_registers',
        {
          'status': 'closed',
          'closed_at': now,
          'note': 'Auto-closed prior to opening new shift',
        },
        where: 'status = ?',
        whereArgs: ['open'],
      );

      await txn.insert('cash_registers', {
        'cashier_name': cashierName,
        'opening_amount': Money.round2(openingAmount),
        'closing_amount': 0.0,
        'total_sales_cash': 0.0,
        'total_sales_card': 0.0,
        'total_sales_other': 0.0,
        'total_cash_in': 0.0,
        'total_cash_out': 0.0,
        'status': 'open',
        'opened_at': now,
        'closed_at': null,
        'note': note.trim(),
      });
    });
  }

  Future<void> closeRegister(
    int id,
    double closingAmount,
    String note, {
    Map<int, int>? denominations,
    double coinsAmount = 0.0,
  }) async {
    requirePermission('pos.register_manage', anyOf: const ['pos.access']);
    final now = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    await db.transaction((txn) async {
      await txn.update(
        'cash_registers',
        {
          'closing_amount': Money.round2(closingAmount),
          'status': 'closed',
          'closed_at': now,
          'note': note,
        },
        where: id > 0 ? 'id = ?' : 'status = ?',
        whereArgs: id > 0 ? [id] : ['open'],
      );

      if (denominations != null) {
        final targetId = id > 0
            ? id
            : ((await txn.query('cash_registers',
                        columns: ['id'], orderBy: 'id DESC', limit: 1))
                    .firstOrNull?['id'] as int? ??
                0);
        if (targetId > 0) {
          final totalDenomAmount = denominations.entries.fold<double>(
                0.0,
                (s, e) => s + (e.key * e.value),
              ) +
              coinsAmount;
          if (totalDenomAmount > 0 || coinsAmount > 0) {
            await txn.insert('cash_denominations', {
              'cash_register_id': targetId,
              'd5000': denominations[5000] ?? 0,
              'd1000': denominations[1000] ?? 0,
              'd500': denominations[500] ?? 0,
              'd100': denominations[100] ?? 0,
              'd50': denominations[50] ?? 0,
              'd20': denominations[20] ?? 0,
              'd10': denominations[10] ?? 0,
              'd5': denominations[5] ?? 0,
              'd2': denominations[2] ?? 0,
              'd1': denominations[1] ?? 0,
              'total_amount': Money.round2(totalDenomAmount),
              'created_at': now,
            });
          }
        }
      }
    });
  }

  Future<int> recordCashMovement({
    int? registerId,
    required String type,
    required double amount,
    String reason = '',
    String createdBy = 'Cashier',
  }) async {
    requirePermission('pos.register_manage', anyOf: const ['pos.access']);
    final normalizedType = type.trim().toLowerCase();
    if (normalizedType != 'cash_in' && normalizedType != 'cash_out') {
      throw ArgumentError(
        'Cash register movement type must be "cash_in" or "cash_out" (got "$type").',
      );
    }
    if (Money.lte(amount, 0.0)) {
      throw ArgumentError('Cash movement amount must be positive.');
    }
    final cleanAmt = Money.round2(amount);
    final now = DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
    int resolvedRegisterId = registerId ?? 0;
    final movementId = await db.transaction((txn) async {
      int targetId = registerId ?? 0;
      if (targetId <= 0) {
        final active = await txn.query(
          'cash_registers',
          columns: [
            'id',
            'opening_amount',
            'total_sales_cash',
            'total_cash_in',
            'total_cash_out',
          ],
          where: "status = 'open'",
          orderBy: 'id DESC',
          limit: 1,
        );
        if (active.isEmpty) {
          throw StateError('No active open cash register shift.');
        }
        targetId = active.first['id'] as int;
        if (normalizedType == 'cash_out') {
          final opening =
              (active.first['opening_amount'] as num?)?.toDouble() ?? 0.0;
          final salesCash =
              (active.first['total_sales_cash'] as num?)?.toDouble() ?? 0.0;
          final cashIn =
              (active.first['total_cash_in'] as num?)?.toDouble() ?? 0.0;
          final cashOut =
              (active.first['total_cash_out'] as num?)?.toDouble() ?? 0.0;
          final expected = Money.round2(opening + salesCash + cashIn - cashOut);
          if (Money.gt(cleanAmt, expected)) {
            throw StateError(
              'Insufficient cash in drawer for cash out (available: ${expected.toStringAsFixed(2)}, requested: ${cleanAmt.toStringAsFixed(2)}).',
            );
          }
        }
      } else {
        final targetRows = await txn.query(
          'cash_registers',
          columns: [
            'id',
            'status',
            'opening_amount',
            'total_sales_cash',
            'total_cash_in',
            'total_cash_out',
          ],
          where: 'id = ?',
          whereArgs: [targetId],
          limit: 1,
        );
        if (targetRows.isEmpty || targetRows.first['status'] != 'open') {
          throw StateError('Target cash register #$targetId is not open.');
        }
        if (normalizedType == 'cash_out') {
          final opening =
              (targetRows.first['opening_amount'] as num?)?.toDouble() ?? 0.0;
          final salesCash =
              (targetRows.first['total_sales_cash'] as num?)?.toDouble() ?? 0.0;
          final cashIn =
              (targetRows.first['total_cash_in'] as num?)?.toDouble() ?? 0.0;
          final cashOut =
              (targetRows.first['total_cash_out'] as num?)?.toDouble() ?? 0.0;
          final expected = Money.round2(opening + salesCash + cashIn - cashOut);
          if (Money.gt(cleanAmt, expected)) {
            throw StateError(
              'Insufficient cash in drawer for cash out (available: ${expected.toStringAsFixed(2)}, requested: ${cleanAmt.toStringAsFixed(2)}).',
            );
          }
        }
      }
      resolvedRegisterId = targetId;

      final id = await txn.insert('cash_register_movements', {
        'cash_register_id': targetId,
        'type': normalizedType,
        'amount': cleanAmt,
        'reason': reason.trim(),
        'created_by': createdBy.trim().isEmpty ? 'Cashier' : createdBy.trim(),
        'created_at': now,
      });

      final col =
          normalizedType == 'cash_in' ? 'total_cash_in' : 'total_cash_out';
      await txn.rawUpdate(
        'UPDATE cash_registers SET $col = COALESCE($col, 0.0) + ? WHERE id = ?',
        [cleanAmt, targetId],
      );
      return id;
    });

    await recordActivity(
      action: normalizedType,
      entityType: 'cash_register',
      entityId: resolvedRegisterId > 0 ? resolvedRegisterId : registerId,
      newValues: {
        'movement_id': movementId,
        'type': normalizedType,
        'amount': cleanAmt,
        'reason': reason.trim(),
      },
    );
    ReportRepository.clearCache();
    return movementId;
  }

  Future<List<Map<String, dynamic>>> getCashMovements(int registerId) async {
    final rows = await db.query(
      'cash_register_movements',
      where: 'cash_register_id = ?',
      whereArgs: [registerId],
      orderBy: 'id DESC',
    );
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<List<Map<String, dynamic>>> getRegisterReport({String? status}) =>
      dbService.reportRepo.getRegisterReport(status: status);
}
