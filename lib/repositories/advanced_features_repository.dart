import 'package:intl/intl.dart';
import '../models/models.dart';
import 'base_repository.dart';

/// Repository for Phase 6 business workflows:
/// Cheque Management, Commission Agents & Reports, and Discount Schedules.
class AdvancedFeaturesRepository extends BaseRepository {
  const AdvancedFeaturesRepository([super.dbService]);

  // ==================== STEP 6.3: CHEQUE MANAGEMENT ====================

  Future<List<PaymentTransaction>> getCheques({
    String? status,
    String? transactionType,
    String? search,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final where = <String>["LOWER(payment_method) = 'cheque'"];
    final args = <dynamic>[];

    if (startDate != null && endDate != null) {
      final df = DateFormat('yyyy-MM-dd');
      where.add(
          'SUBSTR(created_at, 1, 10) >= ? AND SUBSTR(created_at, 1, 10) <= ?');
      args.addAll([df.format(startDate), df.format(endDate)]);
    }

    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    if (status != null && status.isNotEmpty && status != 'all') {
      if (status == 'overdue') {
        where.add(
          "COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending' "
          "AND cheque_due_date IS NOT NULL AND TRIM(cheque_due_date) != '' "
          "AND SUBSTR(cheque_due_date, 1, 10) < ?",
        );
        args.add(todayStr);
      } else {
        where.add("COALESCE(NULLIF(cheque_status, ''), 'pending') = ?");
        args.add(status);
      }
    }

    if (transactionType != null &&
        transactionType.isNotEmpty &&
        transactionType != 'all') {
      where.add('transaction_type = ?');
      args.add(transactionType);
    }

    final q = (search ?? '').trim().toLowerCase();
    if (q.isNotEmpty) {
      where.add(
        "(LOWER(contact_name) LIKE ? OR LOWER(COALESCE(cheque_number, '')) LIKE ? "
        "OR LOWER(COALESCE(bank_name, '')) LIKE ? OR LOWER(COALESCE(ref_no, '')) LIKE ?)",
      );
      final pattern = '%$q%';
      args.addAll([pattern, pattern, pattern, pattern]);
    }

    final rows = await db.query(
      'payment_transactions',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy:
          "CASE WHEN COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending' THEN 0 ELSE 1 END, "
          'cheque_due_date ASC, id DESC',
    );
    return rows.map((e) => PaymentTransaction.fromMap(e)).toList();
  }

  Future<Map<String, num>> getChequeSummary({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    String dateClause = '';
    final queryArgs = <dynamic>[todayStr, todayStr];

    if (startDate != null && endDate != null) {
      final df = DateFormat('yyyy-MM-dd');
      dateClause =
          ' AND SUBSTR(created_at, 1, 10) >= ? AND SUBSTR(created_at, 1, 10) <= ?';
      queryArgs.addAll([df.format(startDate), df.format(endDate)]);
    }

    final rows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_count,
        COALESCE(SUM(CASE WHEN COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending' THEN 1 ELSE 0 END), 0) AS pending_count,
        COALESCE(SUM(CASE WHEN COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending' THEN amount ELSE 0 END), 0.0) AS pending_amount,
        COALESCE(SUM(CASE WHEN COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending' AND cheque_due_date != '' AND SUBSTR(cheque_due_date, 1, 10) < ? THEN 1 ELSE 0 END), 0) AS overdue_count,
        COALESCE(SUM(CASE WHEN COALESCE(NULLIF(cheque_status, ''), 'pending') = 'pending' AND cheque_due_date != '' AND SUBSTR(cheque_due_date, 1, 10) < ? THEN amount ELSE 0 END), 0.0) AS overdue_amount,
        COALESCE(SUM(CASE WHEN cheque_status = 'cleared' THEN 1 ELSE 0 END), 0) AS cleared_count,
        COALESCE(SUM(CASE WHEN cheque_status = 'cleared' THEN amount ELSE 0 END), 0.0) AS cleared_amount,
        COALESCE(SUM(CASE WHEN cheque_status = 'bounced' THEN 1 ELSE 0 END), 0) AS bounced_count,
        COALESCE(SUM(CASE WHEN cheque_status = 'bounced' THEN amount ELSE 0 END), 0.0) AS bounced_amount
      FROM payment_transactions
      WHERE LOWER(payment_method) = 'cheque'$dateClause
    ''', queryArgs);

    final r = rows.first;
    return {
      'totalCount': (r['total_count'] as num?)?.toInt() ?? 0,
      'pendingCount': (r['pending_count'] as num?)?.toInt() ?? 0,
      'pendingAmount': (r['pending_amount'] as num?)?.toDouble() ?? 0.0,
      'overdueCount': (r['overdue_count'] as num?)?.toInt() ?? 0,
      'overdueAmount': (r['overdue_amount'] as num?)?.toDouble() ?? 0.0,
      'clearedCount': (r['cleared_count'] as num?)?.toInt() ?? 0,
      'clearedAmount': (r['cleared_amount'] as num?)?.toDouble() ?? 0.0,
      'bouncedCount': (r['bounced_count'] as num?)?.toInt() ?? 0,
      'bouncedAmount': (r['bounced_amount'] as num?)?.toDouble() ?? 0.0,
    };
  }

  Future<void> updateChequeStatus({
    required int transactionId,
    required String newStatus,
    String? clearedDate,
    String? note,
  }) async {
    requirePermission(
      'accounting.manage',
      anyOf: const ['sale.edit', 'purchase.edit', 'contact.khata_payment'],
    );
    final normalized = newStatus.trim().toLowerCase();
    const allowed = {'pending', 'cleared', 'bounced', 'cancelled'};
    if (!allowed.contains(normalized)) {
      throw ArgumentError('Unsupported cheque status: $newStatus');
    }

    final existing = await db.query(
      'payment_transactions',
      where: 'id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (existing.isEmpty) {
      throw Exception('Cheque transaction #$transactionId not found');
    }

    final nowIso = clearedDate ?? DateTime.now().toIso8601String();
    final updates = <String, dynamic>{
      'cheque_status': normalized,
      'cheque_cleared_at': normalized == 'cleared' ? nowIso : '',
    };
    if (note != null && note.trim().isNotEmpty) {
      updates['note'] = note.trim();
    }

    final txnRow = existing.first;
    final rawOldStatus = (txnRow['cheque_status'] as String? ?? '').trim();
    final oldStatus =
        rawOldStatus.isEmpty ? 'pending' : rawOldStatus.toLowerCase();
    final amount = (txnRow['amount'] as num?)?.toDouble() ?? 0.0;
    final contactId = txnRow['contact_id'] as int?;
    final parentId = txnRow['parent_id'] as int?;
    final txnType = (txnRow['transaction_type'] as String? ?? '').toLowerCase();
    final rawAccId = (txnRow['account_id'] ?? txnRow['payment_account_id']);
    final explicitAccountId = rawAccId is num ? rawAccId.toInt() : null;

    final isReceivable = txnType == 'sale' ||
        txnType == 'customer_payment' ||
        txnType == 'supplier_refund' ||
        txnType == 'purchase_return' ||
        txnType == 'expense_refund' ||
        txnType == 'contact_payment';
    final isPayable = txnType == 'purchase' ||
        txnType == 'supplier_payment' ||
        txnType == 'customer_refund' ||
        txnType == 'expense' ||
        txnType == 'sale_return';

    await db.transaction((txn) async {
      await enforceFiscalLock(txn, nowIso);
      int? resolvedAccountId =
          (explicitAccountId != null && explicitAccountId > 0)
              ? explicitAccountId
              : null;
      if (resolvedAccountId == null) {
        final rawAccName = (txnRow['account_name'] as String? ?? '').trim();
        if (rawAccName.isNotEmpty &&
            rawAccName.toLowerCase() != 'cash register') {
          final namedRows = await txn.query(
            'payment_accounts',
            columns: ['id'],
            where: 'LOWER(name) = ?',
            whereArgs: [rawAccName.toLowerCase()],
            limit: 1,
          );
          if (namedRows.isNotEmpty) {
            resolvedAccountId = namedRows.first['id'] as int?;
          }
        }
      }
      if (resolvedAccountId == null) {
        final bankRows = await txn.query(
          'payment_accounts',
          columns: ['id'],
          where: "LOWER(account_type) != 'cash'",
          orderBy: 'id ASC',
          limit: 1,
        );
        if (bankRows.isNotEmpty) {
          resolvedAccountId = bankRows.first['id'] as int?;
        } else {
          final anyRows = await txn.query(
            'payment_accounts',
            columns: ['id'],
            orderBy: 'id ASC',
            limit: 1,
          );
          if (anyRows.isNotEmpty) {
            resolvedAccountId = anyRows.first['id'] as int?;
          }
        }
      }
      if (resolvedAccountId != null && explicitAccountId == null) {
        updates['account_id'] = resolvedAccountId;
      }

      await txn.update(
        'payment_transactions',
        updates,
        where: 'id = ?',
        whereArgs: [transactionId],
      );

      if ((txnType == 'customer_payment' ||
              txnType == 'supplier_payment' ||
              txnType == 'customer_refund' ||
              txnType == 'supplier_refund' ||
              txnType == 'contact_payment') &&
          parentId != null &&
          parentId > 0) {
        await txn.update(
          'contact_payments',
          {'cheque_status': normalized},
          where: 'id = ?',
          whereArgs: [parentId],
        );
      }

      // Financial Ledger & Bank Balance State Machine
      if (oldStatus != normalized && amount > 0) {
        final wasVoided = oldStatus == 'bounced' || oldStatus == 'cancelled';
        final isNowVoided =
            normalized == 'bounced' || normalized == 'cancelled';

        // 1. Reverse prior 'cleared' bank & account_transactions impact if leaving 'cleared'
        if (oldStatus == 'cleared' && normalized != 'cleared') {
          final reversedLedger = await reverseAccountTransactionsInTxn(
            txn,
            transactionPaymentId: transactionId,
          );
          if (!reversedLedger && resolvedAccountId != null) {
            final reverseBankDelta = isPayable ? amount : -amount;
            await txn.rawUpdate(
              'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
              [reverseBankDelta, resolvedAccountId],
            );
          }
        }

        // 2. Apply new 'cleared' bank & account_transactions impact (+amount for receivable/refund inflow, -amount for payable/refund outflow)
        if (normalized == 'cleared' &&
            oldStatus != 'cleared' &&
            resolvedAccountId != null) {
          final clearBankDelta = isPayable ? -amount : amount;
          if (clearBankDelta < 0) {
            await assertSufficientAccountBalance(
              txn,
              accountId: resolvedAccountId,
              accountName:
                  (txnRow['account_name'] as String?) ?? 'Bank Account',
              requiredAmount: amount,
            );
          }
          await txn.rawUpdate(
            'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
            [clearBankDelta, resolvedAccountId],
          );
          await recordAccountTransactionInTxn(
            txn,
            accountId: resolvedAccountId,
            type: isPayable ? 'debit' : 'credit',
            subType: txnType.isNotEmpty ? txnType : 'cheque',
            amount: amount,
            refNo: (txnRow['ref_no'] as String?) ??
                (txnRow['cheque_number'] as String?) ??
                'CHQ-$transactionId',
            operationDate: nowIso,
            note: (txnRow['note'] as String?) ?? 'Cheque cleared',
            transactionId: parentId,
            transactionPaymentId: transactionId,
            createdBy: (txnRow['created_by'] as String?) ?? 'System',
          );
        }

        // 3. Contact balance & invoice/purchase paid_amount transitions between active (pending/cleared) and voided (bounced/cancelled)
        Future<bool> purchaseAffectsBalance() async {
          if (txnType != 'purchase') return true;
          if (parentId == null || parentId <= 0) return true;
          final pRows = await txn.query(
            'purchases',
            columns: ['status', 'is_purchase_order'],
            where: 'id = ?',
            whereArgs: [parentId],
            limit: 1,
          );
          if (pRows.isEmpty) return false;
          final st =
              (pRows.first['status'] as String? ?? '').trim().toLowerCase();
          final isPo = (pRows.first['is_purchase_order'] as num?)?.toInt() == 1;
          return !isPo && (st == 'received' || st == 'partial');
        }

        if (!wasVoided && isNowVoided) {
          if (contactId != null &&
              contactId > 0 &&
              txnType != 'expense' &&
              txnType != 'expense_refund' &&
              txnType != 'sale_return' &&
              (isReceivable || isPayable) &&
              await purchaseAffectsBalance()) {
            final isContactRefund =
                txnType == 'customer_refund' || txnType == 'supplier_refund';
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance + ? WHERE id = ?',
              [isContactRefund ? -amount : amount, contactId],
            );
          }
          if (txnType == 'sale' && parentId != null && parentId > 0) {
            final sRows = await txn.query('sales',
                where: 'id = ?', whereArgs: [parentId], limit: 1);
            if (sRows.isNotEmpty) {
              final s = Sale.fromMap(sRows.first);
              final nextPaid = double.parse((s.paidAmount - amount)
                  .clamp(0.0, s.totalAmount)
                  .toStringAsFixed(2));
              final nextDue = double.parse((s.totalAmount - nextPaid)
                  .clamp(0.0, double.infinity)
                  .toStringAsFixed(2));
              final nextStatus =
                  (nextPaid * 100).round() >= (s.totalAmount * 100).round()
                      ? 'paid'
                      : (nextPaid > 0 ? 'partial' : 'due');
              await txn.update(
                'sales',
                {
                  'paid_amount': nextPaid,
                  'due_amount': nextDue,
                  'payment_status': nextStatus,
                },
                where: 'id = ?',
                whereArgs: [parentId],
              );
            }
          } else if (txnType == 'purchase' &&
              parentId != null &&
              parentId > 0) {
            final pRows = await txn.query('purchases',
                where: 'id = ?', whereArgs: [parentId], limit: 1);
            if (pRows.isNotEmpty) {
              final total =
                  (pRows.first['total_amount'] as num?)?.toDouble() ?? 0.0;
              final curPaid =
                  (pRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
              final nextPaid = double.parse(
                  (curPaid - amount).clamp(0.0, total).toStringAsFixed(2));
              final nextStatus =
                  (nextPaid * 100).round() >= (total * 100).round()
                      ? 'paid'
                      : (nextPaid > 0 ? 'partial' : 'due');
              await txn.update(
                'purchases',
                {'paid_amount': nextPaid, 'payment_status': nextStatus},
                where: 'id = ?',
                whereArgs: [parentId],
              );
            }
          } else if ((txnType == 'expense' || txnType == 'expense_refund') &&
              parentId != null &&
              parentId > 0) {
            final eRows = await txn.query('expenses',
                where: 'id = ?', whereArgs: [parentId], limit: 1);
            if (eRows.isNotEmpty) {
              final total = (eRows.first['amount'] as num?)?.toDouble() ?? 0.0;
              final curPaid =
                  (eRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
              final nextPaid = double.parse(
                  (curPaid - amount).clamp(0.0, total).toStringAsFixed(2));
              final nextStatus =
                  (nextPaid * 100).round() >= (total * 100).round()
                      ? 'paid'
                      : (nextPaid > 0 ? 'partial' : 'due');
              await txn.update(
                'expenses',
                {'paid_amount': nextPaid, 'payment_status': nextStatus},
                where: 'id = ?',
                whereArgs: [parentId],
              );
            }
          }
        } else if (wasVoided && !isNowVoided) {
          if (contactId != null &&
              contactId > 0 &&
              txnType != 'expense' &&
              txnType != 'expense_refund' &&
              txnType != 'sale_return' &&
              (isReceivable || isPayable) &&
              await purchaseAffectsBalance()) {
            final isContactRefund =
                txnType == 'customer_refund' || txnType == 'supplier_refund';
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance + ? WHERE id = ?',
              [isContactRefund ? amount : -amount, contactId],
            );
          }
          if (txnType == 'sale' && parentId != null && parentId > 0) {
            final sRows = await txn.query('sales',
                where: 'id = ?', whereArgs: [parentId], limit: 1);
            if (sRows.isNotEmpty) {
              final s = Sale.fromMap(sRows.first);
              final nextPaid = double.parse((s.paidAmount + amount)
                  .clamp(0.0, s.totalAmount)
                  .toStringAsFixed(2));
              final nextDue = double.parse((s.totalAmount - nextPaid)
                  .clamp(0.0, double.infinity)
                  .toStringAsFixed(2));
              final nextStatus =
                  (nextPaid * 100).round() >= (s.totalAmount * 100).round()
                      ? 'paid'
                      : (nextPaid > 0 ? 'partial' : 'due');
              await txn.update(
                'sales',
                {
                  'paid_amount': nextPaid,
                  'due_amount': nextDue,
                  'payment_status': nextStatus,
                },
                where: 'id = ?',
                whereArgs: [parentId],
              );
            }
          } else if (txnType == 'purchase' &&
              parentId != null &&
              parentId > 0) {
            final pRows = await txn.query('purchases',
                where: 'id = ?', whereArgs: [parentId], limit: 1);
            if (pRows.isNotEmpty) {
              final total =
                  (pRows.first['total_amount'] as num?)?.toDouble() ?? 0.0;
              final curPaid =
                  (pRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
              final nextPaid = double.parse(
                  (curPaid + amount).clamp(0.0, total).toStringAsFixed(2));
              final nextStatus =
                  (nextPaid * 100).round() >= (total * 100).round()
                      ? 'paid'
                      : (nextPaid > 0 ? 'partial' : 'due');
              await txn.update(
                'purchases',
                {'paid_amount': nextPaid, 'payment_status': nextStatus},
                where: 'id = ?',
                whereArgs: [parentId],
              );
            }
          } else if ((txnType == 'expense' || txnType == 'expense_refund') &&
              parentId != null &&
              parentId > 0) {
            final eRows = await txn.query('expenses',
                where: 'id = ?', whereArgs: [parentId], limit: 1);
            if (eRows.isNotEmpty) {
              final total = (eRows.first['amount'] as num?)?.toDouble() ?? 0.0;
              final curPaid =
                  (eRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
              final nextPaid = double.parse(
                  (curPaid + amount).clamp(0.0, total).toStringAsFixed(2));
              final nextStatus =
                  (nextPaid * 100).round() >= (total * 100).round()
                      ? 'paid'
                      : (nextPaid > 0 ? 'partial' : 'due');
              await txn.update(
                'expenses',
                {'paid_amount': nextPaid, 'payment_status': nextStatus},
                where: 'id = ?',
                whereArgs: [parentId],
              );
            }
          }
        }
      }
    });

    await recordActivity(
      action: 'updated',
      entityType: 'cheque',
      entityId: transactionId,
      oldValues: {'cheque_status': existing.first['cheque_status']},
      newValues: {
        'cheque_status': normalized,
        'cleared_at': updates['cheque_cleared_at']
      },
    );
  }

  Future<void> updateChequeDocumentPath({
    required int transactionId,
    required String documentPath,
  }) async {
    requirePermission(
      'accounting.manage',
      anyOf: const ['sale.edit', 'purchase.edit', 'contact.khata_payment'],
    );
    final rows = await db.query(
      'payment_transactions',
      where: 'id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw Exception('Cheque transaction #$transactionId not found');
    }
    final cleanPath = documentPath.trim();
    final txnRow = rows.first;
    final txnType = (txnRow['transaction_type'] as String? ?? '').toLowerCase();
    final parentId = txnRow['parent_id'] as int?;
    await db.transaction((txn) async {
      await txn.update(
        'payment_transactions',
        {'document_path': cleanPath},
        where: 'id = ?',
        whereArgs: [transactionId],
      );
      if ((txnType == 'customer_payment' ||
              txnType == 'supplier_payment' ||
              txnType == 'customer_refund' ||
              txnType == 'supplier_refund' ||
              txnType == 'contact_payment') &&
          parentId != null &&
          parentId > 0) {
        await txn.update(
          'contact_payments',
          {'document_path': cleanPath},
          where: 'id = ?',
          whereArgs: [parentId],
        );
      }
    });
  }

  // ==================== STEP 6.4: COMMISSION AGENTS ====================

  Future<List<CommissionAgent>> getCommissionAgents(
      {bool activeOnly = false}) async {
    final rows = await db.query(
      'commission_agents',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map((e) => CommissionAgent.fromMap(e)).toList();
  }

  Future<int> addCommissionAgent(CommissionAgent agent) async {
    requirePermission('settings.manage',
        anyOf: const ['user.manage', 'sale.edit']);
    final id = await db.insert('commission_agents', agent.toMap());
    await recordActivity(
      action: 'created',
      entityType: 'commission_agent',
      entityId: id,
      newValues: {
        'name': agent.name,
        'commission_percent': agent.commissionPercent,
      },
    );
    return id;
  }

  Future<int> updateCommissionAgent(CommissionAgent agent) async {
    requirePermission('settings.manage',
        anyOf: const ['user.manage', 'sale.edit']);
    if (agent.id == null) return 0;
    return await db.update(
      'commission_agents',
      agent.toMap(),
      where: 'id = ?',
      whereArgs: [agent.id],
    );
  }

  Future<int> deleteCommissionAgent(int id) async {
    requirePermission('settings.manage', anyOf: const ['user.manage']);
    return await db
        .delete('commission_agents', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> getCommissionReport({
    DateTime? startDate,
    DateTime? endDate,
    int? agentId,
  }) async {
    final joinCond = <String>[
      "s.sale_status = 'final'",
      's.deleted_at IS NULL'
    ];
    final args = <dynamic>[];

    final df = DateFormat('yyyy-MM-dd');
    if (startDate != null) {
      joinCond.add('SUBSTR(s.created_at, 1, 10) >= ?');
      args.add(df.format(startDate));
    }
    if (endDate != null) {
      joinCond.add('SUBSTR(s.created_at, 1, 10) <= ?');
      args.add(df.format(endDate));
    }

    String where = '';
    if (agentId != null) {
      where = 'WHERE ca.id = ?';
      args.add(agentId);
    }

    final rows = await db.rawQuery('''
      SELECT
        ca.id AS agent_id,
        ca.name AS agent_name,
        ca.phone AS phone,
        ca.commission_percent AS commission_percent,
        ca.is_active AS is_active,
        COUNT(s.id) AS sale_count,
        COALESCE(SUM(s.total_amount), 0.0) AS total_sales,
        COALESCE(SUM(s.commission_amount), 0.0) AS total_commission
      FROM commission_agents ca
      LEFT JOIN sales s
        ON s.commission_agent_id = ca.id AND ${joinCond.join(' AND ')}
      $where
      GROUP BY ca.id, ca.name, ca.phone, ca.commission_percent, ca.is_active
      ORDER BY total_commission DESC, ca.name COLLATE NOCASE ASC
    ''', args);

    return rows
        .map((r) => {
              'agentId': (r['agent_id'] as num?)?.toInt() ?? 0,
              'agentName': r['agent_name'] as String? ?? '',
              'phone': r['phone'] as String? ?? '',
              'commissionPercent':
                  (r['commission_percent'] as num?)?.toDouble() ?? 0.0,
              'isActive': (r['is_active'] as num?)?.toInt() == 1,
              'saleCount': (r['sale_count'] as num?)?.toInt() ?? 0,
              'totalSales': (r['total_sales'] as num?)?.toDouble() ?? 0.0,
              'totalCommission':
                  (r['total_commission'] as num?)?.toDouble() ?? 0.0,
            })
        .toList();
  }

  Future<List<Sale>> getSalesByCommissionAgent(
    int agentId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final where = <String>[
      "sale_status = 'final'",
      'deleted_at IS NULL',
      'commission_agent_id = ?'
    ];
    final args = <dynamic>[agentId];
    final df = DateFormat('yyyy-MM-dd');
    if (startDate != null) {
      where.add('SUBSTR(created_at, 1, 10) >= ?');
      args.add(df.format(startDate));
    }
    if (endDate != null) {
      where.add('SUBSTR(created_at, 1, 10) <= ?');
      args.add(df.format(endDate));
    }
    final rows = await db.query(
      'sales',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'id DESC',
    );
    return rows.map((e) => Sale.fromMap(e)).toList();
  }

  // ==================== STEP 6.5: DISCOUNT SCHEDULES ====================

  Future<List<DiscountRule>> getDiscountRules({bool activeOnly = false}) async {
    final rows = await db.query(
      'discounts',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'priority DESC, id DESC',
    );
    return rows.map((e) => DiscountRule.fromMap(e)).toList();
  }

  Future<int> addDiscountRule(DiscountRule rule) async {
    requirePermission('product.edit',
        anyOf: const ['settings.manage', 'sale.give_discount']);
    final id = await db.insert('discounts', rule.toMap());
    await recordActivity(
      action: 'created',
      entityType: 'discount_rule',
      entityId: id,
      newValues: {
        'name': rule.name,
        'rule_type': rule.ruleType,
        'discount_amount': rule.discountAmount,
      },
    );
    return id;
  }

  Future<int> updateDiscountRule(DiscountRule rule) async {
    requirePermission('product.edit',
        anyOf: const ['settings.manage', 'sale.give_discount']);
    if (rule.id == null) return 0;
    return await db.update(
      'discounts',
      rule.toMap(),
      where: 'id = ?',
      whereArgs: [rule.id],
    );
  }

  Future<int> deleteDiscountRule(int id) async {
    requirePermission('product.delete',
        anyOf: const ['product.edit', 'settings.manage']);
    return await db.delete('discounts', where: 'id = ?', whereArgs: [id]);
  }

  Future<DiscountEvaluationResult> evaluateCartDiscounts(
    List<CartItem> items, {
    DateTime? now,
  }) async {
    if (items.isEmpty) return const DiscountEvaluationResult();
    final activeRules = await getDiscountRules(activeOnly: true);
    return DiscountRule.evaluateCart(
      rules: activeRules,
      items: items,
      now: now,
    );
  }
}
