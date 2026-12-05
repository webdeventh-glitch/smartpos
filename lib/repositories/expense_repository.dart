import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../core/money.dart';
import '../models/models.dart';
import '../services/auth_service.dart';
import 'base_repository.dart';

/// Manages operating expenses, expense payments, recurring generation, and cash register postings.
class ExpenseRepository extends BaseRepository {
  const ExpenseRepository([super.dbService]);

  Future<List<Expense>> getExpenses() async {
    final rows = await db.query(
      'expenses',
      where: 'deleted_at IS NULL',
      orderBy: 'id DESC',
    );
    return rows.map((e) => Expense.fromMap(e)).toList();
  }

  Future<int> addExpense(
    Expense expense, {
    String? paidOn,
    String paymentNote = '',
    String accountName = 'Cash Register',
  }) async {
    requirePermission('expense.add');
    final id = await db.transaction((txn) async {
      await enforceFiscalLock(txn, expense.date);
      int? activeRegisterId;
      final regRows = await txn.query(
        'cash_registers',
        columns: ['id'],
        where: "status = 'open'",
        orderBy: 'id DESC',
        limit: 1,
      );
      if (regRows.isNotEmpty) {
        activeRegisterId = regRows.first['id'] as int?;
      }
      final expMap = expense.toMap();
      if (activeRegisterId != null) {
        expMap['cash_register_id'] = activeRegisterId;
      }
      final insertedId = await txn.insert('expenses', expMap);
      final effectivePaidOn = (paidOn != null && paidOn.trim().isNotEmpty)
          ? paidOn.trim()
          : expense.date;
      if (Money.gt(expense.paidAmount, 0.0)) {
        final acc = await _applyCashAndAccountDelta(
          txn,
          paymentMethod: expense.paymentMethod,
          amount: expense.paidAmount,
          isRefund: expense.isRefund,
          cashRegisterId: activeRegisterId,
          accountNameHint: accountName,
        );
        await _insertExpensePaymentRow(
          txn,
          expenseId: insertedId,
          expense: expense,
          amount: expense.paidAmount,
          paymentMethod: expense.paymentMethod,
          paidOn: effectivePaidOn,
          note: paymentNote,
          accountId: acc.$1,
          accountName: acc.$2,
          cashRegisterId: activeRegisterId,
        );
      }
      await txn.insert('sync_queue', {
        'entity_type': 'expense',
        'entity_id': insertedId.toString(),
        'action': 'create',
        'payload_json': jsonEncode(expense.toMap()..['id'] = insertedId),
        'status': 'pending',
        'retry_count': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      return insertedId;
    });
    await recordActivity(
      action: 'created',
      entityType: 'expense',
      entityId: id,
      newValues: {
        'ref_no': expense.refNo,
        'title': expense.title,
        'category': expense.category,
        'amount': expense.amount,
        'paid_amount': expense.paidAmount,
        'payment_status': expense.paymentStatus,
        'payment_method': expense.paymentMethod,
      },
    );
    return id;
  }

  Future<void> updateExpense(Expense expense, {String? paidOn}) async {
    requirePermission('expense.edit', anyOf: const ['expense.add']);
    if (expense.id == null) return;
    await db.transaction((txn) async {
      await enforceFiscalLock(txn, expense.date);
      final existingRows = await txn.query(
        'expenses',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [expense.id],
      );
      if (existingRows.isEmpty) return;
      int? origRegisterId;
      int? prevAccountId;
      String? prevAccountName;
      bool preserveInstallments = false;
      origRegisterId = existingRows.first['cash_register_id'] as int?;
      final prev = Expense.fromMap(existingRows.first);
      await enforceFiscalLock(txn, prev.date);
      await enforceRegisterNotClosed(
        txn,
        origRegisterId,
        entityLabel: 'expense "${prev.refNo}"',
      );
      final prevTxns = await txn.query(
        'payment_transactions',
        where:
            "transaction_type IN ('expense', 'expense_refund') AND (expense_id = ? OR parent_id = ?)",
        whereArgs: [expense.id, expense.id],
      );
      if (prevTxns.isNotEmpty) {
        prevAccountId = (prevTxns.first['account_id'] as num?)?.toInt();
        prevAccountName = prevTxns.first['account_name'] as String?;
      }
      // Preserve multi-installment payment history when paidAmount & refund flag did not change
      preserveInstallments = prevTxns.length > 1 &&
          (expense.paidAmount - prev.paidAmount).abs() < 0.005 &&
          expense.isRefund == prev.isRefund;
      if (!preserveInstallments) {
        if (prevTxns.isNotEmpty) {
          for (final pt in prevTxns) {
            final ptId = (pt['id'] as num?)?.toInt();
            final ptAmt = (pt['amount'] as num?)?.toDouble() ?? 0.0;
            final ptMethod = (pt['payment_method'] as String? ?? 'cash');
            final ptChqStatus =
                (pt['cheque_status'] as String? ?? '').trim().toLowerCase();
            if (ptChqStatus == 'pending' ||
                ptChqStatus == 'bounced' ||
                ptChqStatus == 'cancelled') {
              continue;
            }
            final reversedLedger = ptId != null &&
                ptId > 0 &&
                await reverseAccountTransactionsInTxn(
                  txn,
                  transactionPaymentId: ptId,
                );
            final ptRegId = (pt['cash_register_id'] as int?) ?? origRegisterId;
            final ptAccId = pt['account_id'] as int?;
            final ptAccName = pt['account_name'] as String?;
            if (Money.gt(ptAmt, 0.0)) {
              await _applyCashAndAccountDelta(
                txn,
                paymentMethod: ptMethod,
                amount: ptAmt,
                isRefund: !prev.isRefund,
                cashRegisterId: ptRegId,
                preferredAccountId: ptAccId,
                accountNameHint: ptAccName,
                skipBalanceMutationForCheque: false,
                skipAccountMutation: reversedLedger,
              );
            }
          }
        } else if (Money.gt(prev.paidAmount, 0.0) &&
            prev.paymentMethod.trim().toLowerCase() != 'cheque') {
          await _applyCashAndAccountDelta(
            txn,
            paymentMethod: prev.paymentMethod,
            amount: prev.paidAmount,
            isRefund: !prev.isRefund,
            cashRegisterId: origRegisterId,
          );
        }
      }
      final updateMap = expense.toMap();
      if (origRegisterId != null) {
        updateMap['cash_register_id'] = origRegisterId;
      }
      await txn.update(
        'expenses',
        updateMap,
        where: 'id = ?',
        whereArgs: [expense.id],
      );
      if (!preserveInstallments) {
        await txn.delete(
          'payment_transactions',
          where:
              "transaction_type IN ('expense', 'expense_refund') AND (expense_id = ? OR parent_id = ?)",
          whereArgs: [expense.id, expense.id],
        );
        final effectivePaidOn = (paidOn != null && paidOn.trim().isNotEmpty)
            ? paidOn.trim()
            : expense.date;
        if (Money.gt(expense.paidAmount, 0.0)) {
          final sameMethod = expense.paymentMethod.trim().toLowerCase() ==
              prev.paymentMethod.trim().toLowerCase();
          final acc = await _applyCashAndAccountDelta(
            txn,
            paymentMethod: expense.paymentMethod,
            amount: expense.paidAmount,
            isRefund: expense.isRefund,
            cashRegisterId: origRegisterId,
            preferredAccountId: sameMethod ? prevAccountId : null,
            accountNameHint: sameMethod ? prevAccountName : null,
          );
          await _insertExpensePaymentRow(
            txn,
            expenseId: expense.id!,
            expense: expense,
            amount: expense.paidAmount,
            paymentMethod: expense.paymentMethod,
            paidOn: effectivePaidOn,
            note: expense.note,
            accountId: acc.$1,
            accountName: acc.$2,
            cashRegisterId: origRegisterId,
          );
        }
      }
    });
    await recordActivity(
      action: 'updated',
      entityType: 'expense',
      entityId: expense.id,
      newValues: {
        'ref_no': expense.refNo,
        'title': expense.title,
        'category': expense.category,
        'amount': expense.amount,
        'paid_amount': expense.paidAmount,
        'payment_status': expense.paymentStatus,
      },
    );
  }

  Future<void> deleteExpense(int id, {String? reason}) async {
    requirePermission('expense.delete',
        anyOf: const ['expense.edit', 'expense.add']);
    Expense? deleted;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'expenses',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      final origRegisterId = rows.first['cash_register_id'] as int?;
      deleted = Expense.fromMap(rows.first);
      await enforceFiscalLock(txn, deleted!.date);
      await enforceRegisterNotClosed(
        txn,
        origRegisterId,
        entityLabel: 'expense "${deleted!.refNo}"',
      );
      final txns = await txn.query(
        'payment_transactions',
        where:
            "transaction_type IN ('expense', 'expense_refund') AND (expense_id = ? OR parent_id = ?)",
        whereArgs: [id, id],
      );
      if (txns.isNotEmpty) {
        for (final pt in txns) {
          final ptId = (pt['id'] as num?)?.toInt();
          final ptAmt = (pt['amount'] as num?)?.toDouble() ?? 0.0;
          final ptMethod = (pt['payment_method'] as String? ?? 'cash');
          final ptChqStatus =
              (pt['cheque_status'] as String? ?? '').trim().toLowerCase();
          if (ptChqStatus == 'pending' ||
              ptChqStatus == 'bounced' ||
              ptChqStatus == 'cancelled') {
            continue;
          }
          final reversedLedger = ptId != null &&
              ptId > 0 &&
              await reverseAccountTransactionsInTxn(
                txn,
                transactionPaymentId: ptId,
              );
          final ptRegId = (pt['cash_register_id'] as int?) ?? origRegisterId;
          final ptAccId = pt['account_id'] as int?;
          final ptAccName = pt['account_name'] as String?;
          if (Money.gt(ptAmt, 0.0)) {
            await _applyCashAndAccountDelta(
              txn,
              paymentMethod: ptMethod,
              amount: ptAmt,
              isRefund: !deleted!.isRefund,
              cashRegisterId: ptRegId,
              preferredAccountId: ptAccId,
              accountNameHint: ptAccName,
              skipBalanceMutationForCheque: false,
              skipAccountMutation: reversedLedger,
            );
          }
        }
      } else if (Money.gt(deleted!.paidAmount, 0.0) &&
          deleted!.paymentMethod.trim().toLowerCase() != 'cheque') {
        await _applyCashAndAccountDelta(
          txn,
          paymentMethod: deleted!.paymentMethod,
          amount: deleted!.paidAmount,
          isRefund: !deleted!.isRefund,
          cashRegisterId: origRegisterId,
        );
      }
      await txn.delete(
        'payment_transactions',
        where:
            "transaction_type IN ('expense', 'expense_refund') AND (expense_id = ? OR parent_id = ?)",
        whereArgs: [id, id],
      );
      await softDeleteRow(txn, 'expenses', id, reason: reason);
    });
    await recordActivity(
      action: 'deleted',
      entityType: 'expense',
      entityId: id,
      oldValues: deleted == null
          ? null
          : {
              'ref_no': deleted!.refNo,
              'category': deleted!.category,
              'amount': deleted!.amount,
            },
    );
  }

  Future<void> recordExpensePayment({
    required int expenseId,
    required double amount,
    required String paymentMethod,
    required String paidOn,
    String note = '',
    String accountName = 'Cash Register',
  }) async {
    requirePermission('expense.add');
    if (Money.lte(amount, 0.0)) return;
    await db.transaction((txn) async {
      await enforceFiscalLock(txn, paidOn);
      final rows = await txn.query(
        'expenses',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [expenseId],
      );
      if (rows.isEmpty) return;
      final exp = Expense.fromMap(rows.first);
      int? activeRegisterId = rows.first['cash_register_id'] as int?;
      if (activeRegisterId != null) {
        final regCheck = await txn.query(
          'cash_registers',
          columns: ['status'],
          where: 'id = ?',
          whereArgs: [activeRegisterId],
          limit: 1,
        );
        if (regCheck.isEmpty || regCheck.first['status'] != 'open') {
          activeRegisterId = null;
        }
      }
      if (activeRegisterId == null) {
        final openReg = await txn.query(
          'cash_registers',
          columns: ['id'],
          where: "status = 'open'",
          orderBy: 'id DESC',
          limit: 1,
        );
        if (openReg.isNotEmpty) {
          activeRegisterId = openReg.first['id'] as int?;
        }
      }

      final totalPaisa = Money.toPaisa(exp.amount);
      final currentPaidPaisa = Money.toPaisa(exp.paidAmount);
      final remainingPaisa =
          (totalPaisa - currentPaidPaisa).clamp(0, totalPaisa);
      if (remainingPaisa <= 0) return;
      final appliedPaisa = Money.toPaisa(amount).clamp(0, remainingPaisa);
      if (appliedPaisa <= 0) return;
      final effectiveAmt = Money.fromPaisa(appliedPaisa);
      final newPaidPaisa = currentPaidPaisa + appliedPaisa;
      final newPaid = Money.fromPaisa(newPaidPaisa);
      final newStatus = newPaidPaisa >= totalPaisa
          ? 'paid'
          : (newPaidPaisa > 0 ? 'partial' : 'due');

      await txn.update(
        'expenses',
        {
          'paid_amount': newPaid,
          'payment_status': newStatus,
          'payment_method': paymentMethod.toLowerCase(),
        },
        where: 'id = ?',
        whereArgs: [expenseId],
      );
      final acc = await _applyCashAndAccountDelta(
        txn,
        paymentMethod: paymentMethod,
        amount: effectiveAmt,
        isRefund: exp.isRefund,
        cashRegisterId: activeRegisterId,
        accountNameHint: accountName,
      );
      await _insertExpensePaymentRow(
        txn,
        expenseId: expenseId,
        expense: exp,
        amount: effectiveAmt,
        paymentMethod: paymentMethod,
        paidOn: paidOn,
        note: note,
        accountId: acc.$1,
        accountName: acc.$2,
        cashRegisterId: activeRegisterId,
      );
    });
    await recordActivity(
      action: 'payment_added',
      entityType: 'expense',
      entityId: expenseId,
      newValues: {
        'amount': amount,
        'payment_method': paymentMethod,
        'paid_on': paidOn,
      },
    );
  }

  /// Generates due recurring expense occurrences idempotently up to [asOfDate].
  Future<int> processDueRecurringExpenses({DateTime? asOfDate}) async {
    final now = asOfDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rows = await db.query(
      'expenses',
      where:
          'deleted_at IS NULL AND COALESCE(is_recurring, 0) = 1 AND COALESCE(recurring_interval, 0) > 0',
      orderBy: 'id ASC',
    );
    if (rows.isEmpty) return 0;

    int created = 0;
    for (final row in rows) {
      final template = Expense.fromMap(row);
      if (template.id == null) continue;
      // Skip auto-generated children so only templates spawn occurrences
      if (RegExp(r'-REC-\d+$').hasMatch(template.refNo)) continue;
      final baseDate = DateTime.tryParse(template.date.replaceFirst(' ', 'T'));
      if (baseDate == null) continue;
      final maxReps = template.recurringRepetitions ?? 10000;
      final interval = template.recurringInterval;
      final unit = template.recurringUnit.toLowerCase();

      for (int step = 1; step <= maxReps; step++) {
        DateTime nextDate;
        if (unit.startsWith('month')) {
          nextDate = DateTime(
              baseDate.year, baseDate.month + (interval * step), baseDate.day);
        } else if (unit.startsWith('year')) {
          nextDate = DateTime(
              baseDate.year + (interval * step), baseDate.month, baseDate.day);
        } else {
          nextDate = baseDate.add(Duration(days: interval * step));
        }
        final nextDay = DateTime(nextDate.year, nextDate.month, nextDate.day);
        if (nextDay.isAfter(today)) break;

        final childRef = '${template.refNo}-REC-$step';
        final existing = await db.query(
          'expenses',
          columns: ['id'],
          where: 'ref_no = ?',
          whereArgs: [childRef],
          limit: 1,
        );
        if (existing.isNotEmpty) continue;

        final childDateStr = DateFormat('yyyy-MM-dd HH:mm:ss').format(nextDate);
        final child = Expense(
          locationId: template.locationId,
          title: template.title,
          paymentTo: template.paymentTo,
          category: template.category,
          subCategory: template.subCategory,
          amount: template.amount,
          paidAmount: 0.0,
          paymentStatus: 'due',
          refNo: childRef,
          note: template.note.isNotEmpty
              ? '${template.note} (Recurring #$step)'
              : 'Auto-generated recurring expense (#$step)',
          date: childDateStr,
          paymentMethod: template.paymentMethod,
          expenseForUser: template.expenseForUser,
          contactId: template.contactId,
          contactName: template.contactName,
          taxRate: template.taxRate,
          taxName: template.taxName,
          isRefund: template.isRefund,
          isRecurring: false,
        );
        await db.insert('expenses', child.toMap());
        created++;
      }
    }
    if (created > 0) {
      dbService.invalidateReportCache();
    }
    return created;
  }

  Future<List<Map<String, dynamic>>> getExpensePayments(int expenseId) async {
    final rows = await db.query(
      'payment_transactions',
      where:
          "transaction_type IN ('expense', 'expense_refund') AND (expense_id = ? OR parent_id = ?)",
      whereArgs: [expenseId, expenseId],
      orderBy: 'id ASC',
    );
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  static const List<String> defaultExpenseCategories = [
    'Store Rent',
    'Electricity & Utilities',
    'Salaries & Wages',
    'Staff Meal & Refreshments',
    'Delivery & Courier',
    'Packaging & Bags',
    'Store Maintenance',
    'Office Supplies & Stationery',
    'Rent',
    'Miscellaneous Expense',
  ];

  Future<List<String>> getExpenseCategories() async {
    try {
      final rows = await db.query('expense_categories', orderBy: 'name ASC');
      final set = <String>{...defaultExpenseCategories};
      for (final r in rows) {
        final name = (r['name'] as String?)?.trim() ?? '';
        if (name.isNotEmpty) set.add(name);
      }
      final list = set.toList()..sort();
      return list;
    } catch (_) {
      return List<String>.from(defaultExpenseCategories);
    }
  }

  Future<void> addExpenseCategory(String name) async {
    requirePermission('expense.add', anyOf: const ['settings.manage']);
    final clean = name.trim();
    if (clean.isEmpty) return;
    await db.insert(
      'expense_categories',
      {
        'name': clean,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<(int?, String)> _applyCashAndAccountDelta(
    Transaction txn, {
    required String paymentMethod,
    required double amount,
    required bool isRefund,
    int? cashRegisterId,
    int? preferredAccountId,
    String? accountNameHint,
    bool skipBalanceMutationForCheque = true,
    bool skipAccountMutation = false,
  }) async {
    if (Money.lte(amount, 0.0)) {
      return (null, accountNameHint ?? 'Cash Register');
    }
    final method = paymentMethod.toLowerCase();
    final delta = isRefund ? amount : -amount;
    if (method == 'cash') {
      if (cashRegisterId != null && cashRegisterId > 0) {
        final updated = await txn.rawUpdate(
          'UPDATE cash_registers SET total_sales_cash = total_sales_cash + ? WHERE id = ?',
          [delta, cashRegisterId],
        );
        if (updated == 0) {
          await txn.rawUpdate(
            "UPDATE cash_registers SET total_sales_cash = total_sales_cash + ? WHERE status = 'open'",
            [delta],
          );
        }
      } else {
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_sales_cash = total_sales_cash + ? WHERE status = 'open'",
          [delta],
        );
      }
    }
    if (skipAccountMutation) {
      return (preferredAccountId, accountNameHint ?? 'Cash Register');
    }
    return adjustPaymentAccountBalance(
      txn,
      paymentMethod: paymentMethod,
      delta: delta,
      preferredAccountId: preferredAccountId,
      accountNameHint: accountNameHint,
      skipBalanceMutationForCheque: skipBalanceMutationForCheque,
    );
  }

  Future<void> _insertExpensePaymentRow(
    Transaction txn, {
    required int expenseId,
    required Expense expense,
    required double amount,
    required String paymentMethod,
    required String paidOn,
    required String note,
    int? accountId,
    required String accountName,
    int? cashRegisterId,
  }) async {
    final payee = expense.paymentTo.isNotEmpty
        ? expense.paymentTo
        : (expense.contactName.isNotEmpty
            ? expense.contactName
            : expense.category);
    final methodLower = paymentMethod.toLowerCase();
    final txnType = expense.isRefund ? 'expense_refund' : 'expense';
    final createdBy = AuthService.currentUser?.name ?? 'Cashier';
    final ptId = await txn.insert('payment_transactions', {
      'transaction_type': txnType,
      'parent_id': expenseId,
      'expense_id': expenseId,
      'cash_register_id': cashRegisterId,
      'contact_id': expense.contactId,
      'contact_name': payee,
      'payment_method': methodLower,
      'amount': amount,
      'account_id': accountId,
      'account_name': accountName,
      'transaction_date': paidOn,
      'ref_no': expense.refNo,
      'note': note,
      if (methodLower == 'cheque') 'cheque_status': 'pending',
      'created_by': createdBy,
      'created_at': DateTime.now().toIso8601String(),
    });
    if (methodLower != 'cheque' && accountId != null && accountId > 0) {
      await recordAccountTransactionInTxn(
        txn,
        accountId: accountId,
        type: expense.isRefund ? 'credit' : 'debit',
        subType: txnType,
        amount: amount,
        refNo: expense.refNo,
        operationDate: paidOn,
        note: note,
        transactionId: expenseId,
        transactionPaymentId: ptId,
        createdBy: createdBy,
      );
    }
  }
}
