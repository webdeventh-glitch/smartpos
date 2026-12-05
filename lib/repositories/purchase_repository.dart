import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../core/money.dart';
import '../models/models.dart';
import '../services/database_service.dart';
import 'base_repository.dart';

abstract class IPurchaseRepository {
  Future<int> createPurchase(
      {required Purchase purchase, required List<Map<String, dynamic>> items});
  Future<bool> updatePurchase(
      {required Purchase purchase, required List<Map<String, dynamic>> items});
  Future<List<Purchase>> getPurchases();
  Future<PagedResult<Purchase>> getPurchasesPaged({
    String? status,
    String? paymentStatus,
    String? search,
    bool? purchaseOrdersOnly,
    int page = 1,
    int pageSize = 25,
    int? cursorId,
    bool includeTotalCount = true,
  });
  Future<void> settlePurchasePayment({
    required int purchaseId,
    required double amountPaid,
    required String paymentMethod,
    int? paymentAccountId,
    String accountName = '',
    String refNo = '',
    String note = '',
    String createdBy = 'Cashier',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String documentPath = '',
  });
}

/// Manages supplier purchases, GRN status transitions, payable settlements, and purchase returns.
class PurchaseRepository extends BaseRepository implements IPurchaseRepository {
  const PurchaseRepository([super.dbService]);

  /// Records a purchase payment inside [txn], strictly separated from POS Cash Register:
  /// - `'advance'`: deducts from supplier's pre-paid advance balance (`contacts.balance < 0`)
  /// - `'cheque'`: records pending cheque without debiting bank until cleared
  /// - Cash / Bank / Card / Wallet: debits selected/default Payment Account & logs `account_transactions` (`type = 'debit'`, `sub_type = 'purchase'`)
  Future<int> _recordPurchasePaymentInTxn(
    DatabaseExecutor txn, {
    required int purchaseId,
    required int locationId,
    required int? supplierId,
    required String supplierName,
    required double amount,
    required String paymentMethod,
    int? preferredAccountId,
    String accountNameHint = '',
    required String refNo,
    required String transactionDate,
    required String note,
    String createdBy = 'System',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String documentPath = '',
  }) async {
    final cleanAmt = Money.round2(amount);
    if (Money.lte(cleanAmt, 0.0)) return 0;

    final methodLower = paymentMethod.trim().toLowerCase();
    final isCheque = methodLower == 'cheque';
    final isAdvance = methodLower == 'advance';
    final nowStr = DateTime.now().toIso8601String();
    final opDate =
        transactionDate.trim().isNotEmpty ? transactionDate.trim() : nowStr;

    int? resolvedAccId;
    String resolvedAccName;

    if (isAdvance) {
      if (supplierId == null || supplierId <= 0) {
        throw StateError('Supplier is required to pay from Advance balance.');
      }
      final supRows = await txn.query(
        'contacts',
        columns: ['balance', 'name'],
        where: 'id = ?',
        whereArgs: [supplierId],
        limit: 1,
      );
      final curBal = supRows.isNotEmpty
          ? ((supRows.first['balance'] as num?)?.toDouble() ?? 0.0)
          : 0.0;
      final advanceAvailable = curBal < 0 ? Money.round2(-curBal) : 0.0;
      if (Money.toPaisa(cleanAmt) > Money.toPaisa(advanceAvailable)) {
        throw StateError(
          'Insufficient supplier advance balance! Available: ${advanceAvailable.toStringAsFixed(2)}, Required: ${cleanAmt.toStringAsFixed(2)}.',
        );
      }
      // Consume supplier advance (moves negative balance toward 0) without debiting Cash/Bank
      await txn.rawUpdate(
        'UPDATE contacts SET balance = balance + ? WHERE id = ?',
        [cleanAmt, supplierId],
      );
      resolvedAccId = null;
      resolvedAccName = 'Supplier Advance Balance';
    } else if (isCheque) {
      resolvedAccId = (preferredAccountId != null && preferredAccountId > 0)
          ? preferredAccountId
          : await resolveLocationDefaultAccountId(
              txn,
              locationId: locationId,
              paymentMethod: methodLower,
            );
      final explicitHint = accountNameHint.trim();
      final hasHint = explicitHint.isNotEmpty &&
          explicitHint.toLowerCase() != 'none' &&
          explicitHint.toLowerCase() != 'cash register';
      if (resolvedAccId != null || hasHint) {
        final resolved = await resolvePaymentAccount(
          txn,
          methodLower,
          preferredAccountId: resolvedAccId,
          accountNameHint: hasHint ? explicitHint : null,
        );
        resolvedAccId = resolved.$1;
        resolvedAccName = resolved.$2;
      } else {
        resolvedAccId = null;
        resolvedAccName = '';
      }
    } else {
      final candidateAccountId =
          (preferredAccountId != null && preferredAccountId > 0)
              ? preferredAccountId
              : await resolveLocationDefaultAccountId(
                  txn,
                  locationId: locationId,
                  paymentMethod: methodLower,
                );
      final explicitHint = accountNameHint.trim();
      final hasHint = explicitHint.isNotEmpty &&
          explicitHint.toLowerCase() != 'none' &&
          explicitHint.toLowerCase() != 'cash register';
      if (candidateAccountId != null || hasHint) {
        // Ultimate POS behavior: purchases deduct from the linked Payment Account
        // without blocking on low/zero drawer balance (and never auto-touch
        // Main Store Cash Drawer when Payment Account is None).
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: methodLower,
          delta: -cleanAmt,
          preferredAccountId: candidateAccountId,
          accountNameHint: hasHint ? explicitHint : null,
          enforceSufficientBalance: false,
        );
        resolvedAccId = acc.$1;
        resolvedAccName = acc.$2;
      } else {
        resolvedAccId = null;
        resolvedAccName = '';
      }
    }

    final paymentTxnId = await txn.insert('payment_transactions', {
      'transaction_type': 'purchase',
      'parent_id': purchaseId,
      'contact_id': supplierId,
      'contact_name': supplierName,
      'payment_method': methodLower,
      'amount': cleanAmt,
      'account_id': resolvedAccId,
      'account_name': resolvedAccName,
      'transaction_date': opDate,
      'ref_no': refNo,
      'note': note,
      'created_by': createdBy.trim().isNotEmpty ? createdBy.trim() : 'System',
      'created_at': nowStr,
      'cheque_number': isCheque ? chequeNumber : '',
      'bank_name': isCheque ? bankName : '',
      'cheque_due_date': isCheque ? chequeDueDate : '',
      'cheque_status': isCheque ? 'pending' : '',
      'document_path': documentPath,
    });

    if (!isAdvance && !isCheque && resolvedAccId != null && resolvedAccId > 0) {
      await recordAccountTransactionInTxn(
        txn,
        accountId: resolvedAccId,
        type: 'debit',
        subType: 'purchase',
        amount: cleanAmt,
        refNo: refNo,
        operationDate: opDate,
        note: note,
        transactionId: purchaseId,
        transactionPaymentId: paymentTxnId,
        createdBy: createdBy,
      );
    }

    return paymentTxnId;
  }

  /// Settle purchase balance due to supplier and update supplier balance ledger
  @override
  Future<void> settlePurchasePayment({
    required int purchaseId,
    required double amountPaid,
    required String paymentMethod,
    int? paymentAccountId,
    String accountName = '',
    String refNo = '',
    String note = '',
    String createdBy = 'Cashier',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String documentPath = '',
  }) async {
    requirePermission('contact.khata_payment',
        anyOf: const ['purchase.edit', 'purchase.create']);
    if (Money.lte(amountPaid, 0.0)) {
      throw ArgumentError('Settlement amount must be greater than zero.');
    }
    await db.transaction((txn) async {
      final nowStr = DateTime.now().toIso8601String();
      await enforceFiscalLock(txn, nowStr);
      final rows = await txn.query('purchases',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [purchaseId],
          limit: 1);
      if (rows.isEmpty) throw Exception('Purchase #$purchaseId not found');
      final purchase = Purchase.fromMap(rows.first);
      if (!amountPaid.isFinite || Money.lte(amountPaid, 0.0)) {
        throw ArgumentError('Payment amount must be greater than zero.');
      }
      final totalPaisa = Money.toPaisa(purchase.totalAmount);
      final currentPaidPaisa = Money.toPaisa(purchase.paidAmount);
      final remainingPaisa =
          (totalPaisa - currentPaidPaisa).clamp(0, totalPaisa);
      final payPaisa = Money.toPaisa(amountPaid);
      if (remainingPaisa <= 0) {
        throw StateError(
            'Purchase "${purchase.referenceNo}" is already fully paid.');
      }
      if (payPaisa > remainingPaisa) {
        throw ArgumentError(
          'Payment (${Money.fromPaisa(payPaisa).toStringAsFixed(2)}) exceeds remaining due '
          '(${Money.fromPaisa(remainingPaisa).toStringAsFixed(2)}) for purchase "${purchase.referenceNo}".',
        );
      }

      final newPaidPaisa = currentPaidPaisa + payPaisa;
      final newPaidAmount = Money.fromPaisa(newPaidPaisa);
      final newStatus = newPaidPaisa >= totalPaisa ? 'paid' : 'partial';

      await txn.update(
        'purchases',
        {
          'paid_amount': newPaidAmount,
          'payment_status': newStatus,
        },
        where: 'id = ?',
        whereArgs: [purchaseId],
      );

      // Deduct paid installment from supplier's payable ledger only if goods were
      // already billed into supplier khata (`received` / `partial`). For pending/ordered
      // POs, cash/bank prepayment is tracked cleanly without corrupting supplier balance
      // or fabricating artificial `'advance'` credit.
      final statusLower = purchase.status.trim().toLowerCase();
      final isReceived = statusLower == 'received' || statusLower == 'partial';
      if (isReceived && purchase.supplierId != null) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [amountPaid, purchase.supplierId],
        );
      }

      await _recordPurchasePaymentInTxn(
        txn,
        purchaseId: purchaseId,
        locationId: purchase.locationId,
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: amountPaid,
        paymentMethod: paymentMethod,
        preferredAccountId: paymentAccountId ?? purchase.paymentAccountId,
        accountNameHint: accountName,
        refNo: refNo.isNotEmpty
            ? refNo
            : 'PAY-${DateTime.now().millisecondsSinceEpoch}',
        transactionDate: nowStr,
        note: note.isNotEmpty
            ? note
            : 'Supplier installment payment for ${purchase.referenceNo}',
        createdBy: createdBy,
        chequeNumber: chequeNumber,
        bankName: bankName,
        chequeDueDate: chequeDueDate,
        documentPath: documentPath,
      );
    });
    dbService.invalidateReportCache();
  }

  /// Returns all recorded payment installments for [purchaseId].
  Future<List<PaymentTransaction>> getPurchasePaymentTransactions(
      int purchaseId) async {
    final rows = await db.query(
      'payment_transactions',
      where: "transaction_type = 'purchase' AND parent_id = ?",
      whereArgs: [purchaseId],
      orderBy: 'transaction_date DESC, id DESC',
    );
    return rows.map((r) => PaymentTransaction.fromMap(r)).toList();
  }

  /// Edits an existing purchase payment installment atomically: reverses the old
  /// `account_transactions` debit (or supplier advance), applies the new payment
  /// amount/account, and recalculates the parent purchase's paid/due status.
  Future<bool> updatePurchasePayment({
    required int paymentTransactionId,
    required double amountPaid,
    required String paymentMethod,
    int? paymentAccountId,
    String accountName = '',
    String note = '',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
  }) async {
    requirePermission('purchase.edit',
        anyOf: const ['contact.khata_payment', 'purchase.create']);
    if (!amountPaid.isFinite || Money.lte(amountPaid, 0.0)) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }

    final updated = await db.transaction((txn) async {
      final ptRows = await txn.query(
        'payment_transactions',
        where: "id = ? AND transaction_type = 'purchase'",
        whereArgs: [paymentTransactionId],
        limit: 1,
      );
      if (ptRows.isEmpty) return false;
      final oldPt = ptRows.first;
      final purchaseId = (oldPt['parent_id'] as num?)?.toInt() ?? 0;
      if (purchaseId <= 0) return false;

      final purRows = await txn.query(
        'purchases',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [purchaseId],
        limit: 1,
      );
      if (purRows.isEmpty) return false;
      final purchase = Purchase.fromMap(purRows.first);
      await enforceFiscalLock(txn, purchase.createdAt);

      final oldAmt = Money.round2((oldPt['amount'] as num?)?.toDouble() ?? 0.0);
      final oldMethod =
          (oldPt['payment_method'] as String? ?? 'cash').toLowerCase();
      final oldChqStatus =
          (oldPt['cheque_status'] as String? ?? '').toLowerCase();

      // Check new total paid won't exceed purchase total
      final otherPaidRows = await txn.rawQuery(
        "SELECT COALESCE(SUM(amount), 0.0) as s FROM payment_transactions "
        "WHERE transaction_type = 'purchase' AND parent_id = ? AND id != ? "
        "AND LOWER(COALESCE(cheque_status, '')) NOT IN ('bounced', 'cancelled')",
        [purchaseId, paymentTransactionId],
      );
      final otherPaid = (otherPaidRows.first['s'] as num?)?.toDouble() ?? 0.0;
      if (Money.toPaisa(otherPaid + amountPaid) >
          Money.toPaisa(purchase.totalAmount)) {
        throw ArgumentError('Updated payment exceeds purchase grand total.');
      }

      // 1. Reverse old account_transactions or fallback account balance
      final reversedLedger = await reverseAccountTransactionsInTxn(
        txn,
        transactionPaymentId: paymentTransactionId,
      );
      if (!reversedLedger &&
          oldAmt > 0 &&
          oldMethod != 'advance' &&
          oldChqStatus != 'pending' &&
          oldChqStatus != 'bounced' &&
          oldChqStatus != 'cancelled') {
        await adjustPaymentAccountBalance(
          txn,
          paymentMethod: oldMethod,
          delta: oldAmt,
          preferredAccountId: (oldPt['account_id'] as num?)?.toInt(),
          accountNameHint: (oldPt['account_name'] as String?) ?? '',
          skipBalanceMutationForCheque: false,
        );
      }
      if (oldMethod == 'advance' && purchase.supplierId != null && oldAmt > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [oldAmt, purchase.supplierId],
        );
      }

      // 2. Delete old payment row & insert new payment row + debit ledger
      await txn.delete(
        'payment_transactions',
        where: 'id = ?',
        whereArgs: [paymentTransactionId],
      );

      final wasReceived = purchase.status.trim().toLowerCase() == 'received' ||
          purchase.status.trim().toLowerCase() == 'partial';
      final oldWasBounced =
          oldChqStatus == 'bounced' || oldChqStatus == 'cancelled';
      if (wasReceived && purchase.supplierId != null) {
        // Restore old paid amount to supplier payable (unless a bounced/cancelled
        // cheque already restored it), then subtract new amount.
        final restoreOld = oldWasBounced ? 0.0 : oldAmt;
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance + ? - ? WHERE id = ?',
          [restoreOld, Money.round2(amountPaid), purchase.supplierId],
        );
      }

      await _recordPurchasePaymentInTxn(
        txn,
        purchaseId: purchaseId,
        locationId: purchase.locationId,
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: amountPaid,
        paymentMethod: paymentMethod,
        preferredAccountId: paymentAccountId,
        accountNameHint: accountName,
        refNo: (oldPt['ref_no'] as String?) ?? purchase.refNo,
        transactionDate:
            (oldPt['transaction_date'] as String?) ?? purchase.purchaseDate,
        note: note.isNotEmpty
            ? note
            : ((oldPt['note'] as String?) ?? 'Purchase payment'),
        createdBy: currentActorName,
        chequeNumber: chequeNumber,
        bankName: bankName,
        chequeDueDate: chequeDueDate,
        documentPath: (oldPt['document_path'] as String?) ?? '',
      );

      // 3. Recalculate purchase paid_amount & payment_status
      final newPaid = Money.round2(otherPaid + amountPaid);
      final newStatus = Money.gte(newPaid, purchase.totalAmount)
          ? 'paid'
          : (Money.gt(newPaid, 0) ? 'partial' : 'due');
      await txn.update(
        'purchases',
        {
          'paid_amount': newPaid,
          'payment_status': newStatus,
        },
        where: 'id = ?',
        whereArgs: [purchaseId],
      );
      return true;
    });
    if (updated) dbService.invalidateReportCache();
    return updated;
  }

  /// Deletes a single purchase payment installment atomically, reversing its
  /// `account_transactions` debit (restoring Payment Account balance) or
  /// supplier advance, and recalculating purchase `paid_amount` / `payment_status`.
  Future<bool> deletePurchasePayment(int paymentTransactionId) async {
    requirePermission('purchase.edit',
        anyOf: const ['contact.khata_payment', 'purchase.delete']);
    final deleted = await db.transaction((txn) async {
      final ptRows = await txn.query(
        'payment_transactions',
        where: "id = ? AND transaction_type = 'purchase'",
        whereArgs: [paymentTransactionId],
        limit: 1,
      );
      if (ptRows.isEmpty) return false;
      final pt = ptRows.first;
      final purchaseId = (pt['parent_id'] as num?)?.toInt() ?? 0;
      if (purchaseId <= 0) return false;

      final purRows = await txn.query(
        'purchases',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [purchaseId],
        limit: 1,
      );
      if (purRows.isEmpty) return false;
      final purchase = Purchase.fromMap(purRows.first);
      await enforceFiscalLock(txn, purchase.createdAt);

      final ptAmt = Money.round2((pt['amount'] as num?)?.toDouble() ?? 0.0);
      final ptMethod =
          (pt['payment_method'] as String? ?? 'cash').toLowerCase();
      final chqStatus = (pt['cheque_status'] as String? ?? '').toLowerCase();

      final reversedLedger = await reverseAccountTransactionsInTxn(
        txn,
        transactionPaymentId: paymentTransactionId,
      );
      if (!reversedLedger &&
          ptAmt > 0 &&
          ptMethod != 'advance' &&
          chqStatus != 'pending' &&
          chqStatus != 'bounced' &&
          chqStatus != 'cancelled') {
        await adjustPaymentAccountBalance(
          txn,
          paymentMethod: ptMethod,
          delta: ptAmt,
          preferredAccountId: (pt['account_id'] as num?)?.toInt(),
          accountNameHint: (pt['account_name'] as String?) ?? '',
          skipBalanceMutationForCheque: false,
        );
      }

      if (ptMethod == 'advance' && purchase.supplierId != null && ptAmt > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [ptAmt, purchase.supplierId],
        );
      }

      await txn.delete(
        'payment_transactions',
        where: 'id = ?',
        whereArgs: [paymentTransactionId],
      );

      final wasReceived = purchase.status.trim().toLowerCase() == 'received' ||
          purchase.status.trim().toLowerCase() == 'partial';
      final wasBouncedOrCancelled =
          chqStatus == 'bounced' || chqStatus == 'cancelled';
      if (wasReceived &&
          purchase.supplierId != null &&
          ptAmt > 0 &&
          !wasBouncedOrCancelled) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance + ? WHERE id = ?',
          [ptAmt, purchase.supplierId],
        );
      }

      final remRows = await txn.rawQuery(
        "SELECT COALESCE(SUM(amount), 0.0) as s FROM payment_transactions "
        "WHERE transaction_type = 'purchase' AND parent_id = ? "
        "AND LOWER(COALESCE(cheque_status, '')) NOT IN ('bounced', 'cancelled')",
        [purchaseId],
      );
      final newPaid =
          Money.round2((remRows.first['s'] as num?)?.toDouble() ?? 0.0);
      final newStatus = Money.gte(newPaid, purchase.totalAmount)
          ? 'paid'
          : (Money.gt(newPaid, 0) ? 'partial' : 'due');
      await txn.update(
        'purchases',
        {
          'paid_amount': newPaid,
          'payment_status': newStatus,
        },
        where: 'id = ?',
        whereArgs: [purchaseId],
      );
      return true;
    });
    if (deleted) dbService.invalidateReportCache();
    return deleted;
  }

  /// Reverses all recorded `payment_transactions` and `account_transactions`
  /// installments for [purchase] back into `payment_accounts` (or supplier advance),
  /// then deletes them. Never touches `cash_registers`.
  Future<void> _reversePurchasePaymentsInTxn(
    DatabaseExecutor txn,
    Purchase purchase,
  ) async {
    final purchaseId = purchase.id;
    if (purchaseId == null) return;

    // 1. Capture which installment payment_transactions have backing account_transactions,
    // then reverse all active account_transactions linked to this purchase.
    final atPtRows = await txn.rawQuery(
      "SELECT DISTINCT transaction_payment_id FROM account_transactions "
      "WHERE deleted_at IS NULL AND transaction_id = ? AND LOWER(sub_type) = 'purchase' "
      "AND transaction_payment_id IS NOT NULL",
      [purchaseId],
    );
    final ledgerPtIds = atPtRows
        .map((r) => (r['transaction_payment_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final reversedFromLedger = await reverseAccountTransactionsInTxn(
      txn,
      subType: 'purchase',
      transactionId: purchaseId,
    );

    final txns = await txn.query(
      'payment_transactions',
      where: "transaction_type = 'purchase' AND parent_id = ?",
      whereArgs: [purchaseId],
    );
    if (txns.isNotEmpty) {
      for (final pt in txns) {
        final ptId = (pt['id'] as num?)?.toInt();
        final ptAmt = (pt['amount'] as num?)?.toDouble() ?? 0.0;
        if (Money.lte(ptAmt, 0.0)) continue;
        final ptMethod =
            (pt['payment_method'] as String? ?? 'cash').toLowerCase();
        if (ptMethod == 'advance') {
          if (purchase.supplierId != null) {
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance - ? WHERE id = ?',
              [ptAmt, purchase.supplierId],
            );
          }
          continue;
        }
        // Only skip fallback reversal if this exact installment was already
        // reversed via `account_transactions` (or legacy rows without link IDs).
        if ((ptId != null && ledgerPtIds.contains(ptId)) ||
            (ledgerPtIds.isEmpty && reversedFromLedger)) {
          continue;
        }
        final chqStatus = (pt['cheque_status'] as String? ?? '').toLowerCase();
        if (chqStatus == 'pending' ||
            chqStatus == 'bounced' ||
            chqStatus == 'cancelled') {
          continue;
        }
        final ptAccId = (pt['account_id'] as num?)?.toInt();
        final ptAccName = (pt['account_name'] as String?) ?? '';
        await adjustPaymentAccountBalance(
          txn,
          paymentMethod: ptMethod,
          delta: ptAmt,
          preferredAccountId: ptAccId,
          accountNameHint: ptAccName,
          skipBalanceMutationForCheque: false,
        );
      }
      await txn.delete(
        'payment_transactions',
        where: "transaction_type = 'purchase' AND parent_id = ?",
        whereArgs: [purchaseId],
      );
    } else if (!reversedFromLedger && purchase.paidAmount > 0) {
      final methodLower = purchase.paymentMethod.toLowerCase();
      if (methodLower == 'advance' && purchase.supplierId != null) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [purchase.paidAmount, purchase.supplierId],
        );
      } else if (methodLower != 'cheque') {
        await adjustPaymentAccountBalance(
          txn,
          paymentMethod: methodLower,
          delta: purchase.paidAmount,
          preferredAccountId: purchase.paymentAccountId,
        );
      }
    }
  }

  Future<String> generateNextPurchaseRef() async {
    final rows = await db.rawQuery('SELECT MAX(id) as max_id FROM purchases');
    final maxId = (rows.first['max_id'] as int?) ?? 100;
    return 'PO-${DateTime.now().year}-${maxId + 1}';
  }

  @override
  Future<int> createPurchase({
    required Purchase purchase,
    required List<Map<String, dynamic>> items,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
  }) async {
    requirePermission('purchase.create', anyOf: const ['inventory.adjust']);
    final purchaseId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, purchase.createdAt);
      final purchaseMap = purchase.toMap();
      if (purchase.itemsJson.isEmpty || purchase.itemsJson == '[]') {
        purchaseMap['items_json'] = jsonEncode(items);
      }
      final purchaseId = await txn.insert('purchases', purchaseMap);

      final affectedProductIds = await _applyPurchaseEffects(
        txn,
        purchaseId: purchaseId,
        purchase: purchase,
        items: items,
        chequeNumber: chequeNumber,
        bankName: bankName,
        chequeDueDate: chequeDueDate,
      );

      // Queue purchase & authoritative post-mutation product snapshots for live MySQL sync
      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase',
        entityId: purchaseId.toString(),
        action: 'create',
        payload: {
          'purchase': purchase.toMap()..['id'] = purchaseId,
          'items': items,
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      return purchaseId;
    });
    notifySyncAndRealtime(
      stockChanged: purchase.status.trim().toLowerCase() == 'received' ||
          purchase.status.trim().toLowerCase() == 'partial',
      source: 'purchase_create',
      extra: {'purchaseId': purchaseId},
    );
    await recordActivity(
      action: 'created',
      entityType: 'purchase',
      entityId: purchaseId,
      newValues: {
        'ref_no': purchase.refNo,
        'supplier_name': purchase.supplierName,
        'total_amount': purchase.totalAmount,
        'status': purchase.status,
      },
    );
    return purchaseId;
  }

  /// Reverts a received line item's Weighted Average Cost (AVCO) contribution
  /// prior to deducting its stock on purchase edit, delete, or status un-receive.
  Future<void> _revertAvcoContributionInTxn(
    DatabaseExecutor txn, {
    required int productId,
    int? variationId,
    required double paidBaseQty,
    required double stockDelta,
    required double? rawUnitCost,
    required double safeMult,
  }) async {
    if (rawUnitCost == null || rawUnitCost <= 0) return;
    final table = variationId != null ? 'variations' : 'products';
    final keyId = variationId ?? productId;
    final curRows = await txn.query(
      table,
      columns: ['stock_quantity', 'purchase_price'],
      where: 'id = ?',
      whereArgs: [keyId],
      limit: 1,
    );
    if (curRows.isEmpty) return;
    final curQty = (curRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
    final curAvg = (curRows.first['purchase_price'] as num?)?.toDouble() ?? 0.0;
    final remQty = curQty - stockDelta;
    if (remQty > 0.0001) {
      final oldLineCost = paidBaseQty * (rawUnitCost / safeMult);
      final prevVal = (curQty * curAvg) - oldLineCost;
      if (prevVal > 0) {
        final revertedAvg = double.parse((prevVal / remQty).toStringAsFixed(4));
        await txn.rawUpdate(
          'UPDATE $table SET purchase_price = ? WHERE id = ?',
          [revertedAvg, keyId],
        );
      }
    }
  }

  /// Atomically updates an existing purchase: reverses its prior stock/balance/payment
  /// effects inside the transaction, writes the updated purchase row, and applies
  /// the new item quantities, costs, supplier balance, and payment effects.
  @override
  Future<bool> updatePurchase({
    required Purchase purchase,
    required List<Map<String, dynamic>> items,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
  }) async {
    requirePermission('purchase.edit', anyOf: const ['purchase.create']);
    final purchaseId = purchase.id;
    if (purchaseId == null) return false;

    final updated = await db.transaction((txn) async {
      await enforceFiscalLock(txn, purchase.createdAt);
      final rows = await txn.query('purchases',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [purchaseId],
          limit: 1);
      if (rows.isEmpty) return false;

      final oldPurchase = Purchase.fromMap(rows.first);
      await enforceFiscalLock(txn, oldPurchase.createdAt);
      final oldStatusLower = oldPurchase.status.trim().toLowerCase();
      final wasReceived =
          oldStatusLower == 'received' || oldStatusLower == 'partial';
      final willBeReceived = purchase.status.trim().toLowerCase() == 'received';
      final affectedProductIds = <int>{};
      final useAvco = await _isAvcoEnabled(txn);

      // Guard: Do not allow editing a received/partial purchase if its stock/batches
      // have already been sold/consumed below the net stock reduction.
      if (wasReceived) {
        final oldLocId =
            oldPurchase.locationId > 0 ? oldPurchase.locationId : 1;
        final newLocId = purchase.locationId > 0 ? purchase.locationId : 1;
        await _assertPurchaseStockReversible(
          txn,
          purchase: oldPurchase,
          oldItems: oldPurchase.getItems(),
          newItems: (willBeReceived && newLocId == oldLocId) ? items : const [],
          actionLabel: 'modify',
        );
      }

      // 1. Reverse prior stock, AVCO contribution & branch location stock if previously received/partial
      if (wasReceived) {
        final oldLocId =
            oldPurchase.locationId > 0 ? oldPurchase.locationId : 1;
        for (final item in oldPurchase.getItems()) {
          final productId = await _resolvePurchaseProductId(txn, item);
          final variationId = item['variation_id'] as int?;
          final orderedQty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
          final qty = (oldStatusLower == 'partial' &&
                  item['received_quantity'] != null)
              ? ((item['received_quantity'] as num?)?.toDouble() ?? orderedQty)
              : orderedQty;
          final bonusQty = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
          final unitMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
          final safeMult = unitMult > 0 ? unitMult : 1.0;
          final paidBaseQty = qty * safeMult;
          final stockDelta = (qty + bonusQty) * safeMult;
          final rawUnitCost = (item['purchase_price'] as num?)?.toDouble() ??
              (item['unit_cost'] as num?)?.toDouble();
          if (productId != null && stockDelta > 0) {
            affectedProductIds.add(productId);
            if (useAvco) {
              await _revertAvcoContributionInTxn(
                txn,
                productId: productId,
                variationId: variationId,
                paidBaseQty: paidBaseQty,
                stockDelta: stockDelta,
                rawUnitCost: rawUnitCost,
                safeMult: safeMult,
              );
            }
            await adjustLocationStock(
              txn,
              productId: productId,
              locationId: oldLocId,
              delta: -stockDelta,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: productId,
              variationId: variationId,
              delta: -stockDelta,
            );
          }
        }
      }

      // 2. Remove old batch/serial entries for this purchase
      await txn.delete('product_serials_batches',
          where: 'purchase_id = ?', whereArgs: [purchaseId]);

      // 3. Reverse prior supplier balance if previously received/partial (preserve advance credit < 0)
      if (wasReceived &&
          oldPurchase.supplierId != null &&
          oldPurchase.dueAmount > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [oldPurchase.dueAmount, oldPurchase.supplierId],
        );
      }

      // 4. Reverse all prior payment_transactions installments & restore payment accounts / cash register
      await _reversePurchasePaymentsInTxn(txn, oldPurchase);

      // 5. Update the purchases record
      final purchaseMap = purchase.toMap()..['id'] = purchaseId;
      if (purchase.itemsJson.isEmpty || purchase.itemsJson == '[]') {
        purchaseMap['items_json'] = jsonEncode(items);
      }
      await txn.update('purchases', purchaseMap,
          where: 'id = ?', whereArgs: [purchaseId]);

      // 6. Apply new stock, batch/serial, supplier balance, and payment effects
      final newAffectedIds = await _applyPurchaseEffects(
        txn,
        purchaseId: purchaseId,
        purchase: purchase,
        items: items,
        chequeNumber: chequeNumber,
        bankName: bankName,
        chequeDueDate: chequeDueDate,
      );
      affectedProductIds.addAll(newAffectedIds);

      // 7. Queue purchase & updated product snapshots for live MySQL sync
      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase',
        entityId: purchaseId.toString(),
        action: 'update',
        payload: {
          'purchase': purchaseMap,
          'items': items,
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'updated',
        entityType: 'purchase',
        entityId: purchaseId,
        oldValues: {
          'ref_no': oldPurchase.refNo,
          'total_amount': oldPurchase.totalAmount,
          'status': oldPurchase.status,
        },
        newValues: {
          'ref_no': purchase.refNo,
          'supplier_name': purchase.supplierName,
          'total_amount': purchase.totalAmount,
          'status': purchase.status,
        },
        txn: txn,
      );

      return true;
    });

    if (updated) {
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'purchase_update',
        extra: {'purchaseId': purchaseId},
      );
    }
    return updated;
  }

  Future<int?> _resolvePurchaseProductId(
    dynamic txn,
    Map<String, dynamic> item,
  ) async {
    final rawId = item['product_id'];
    final int? pid = rawId is int
        ? rawId
        : (rawId is num
            ? rawId.toInt()
            : int.tryParse(rawId?.toString() ?? ''));
    if (pid != null) {
      final rows = await txn.query('products',
          columns: ['id'], where: 'id = ?', whereArgs: [pid], limit: 1);
      if (rows.isNotEmpty) return pid;
    }
    final sku = (item['sku'] ?? '').toString().trim();
    if (sku.isNotEmpty) {
      final rows = await txn.query(
        'products',
        columns: ['id'],
        where: 'sku = ? COLLATE NOCASE OR barcode = ? COLLATE NOCASE',
        whereArgs: [sku, sku],
        limit: 1,
      );
      if (rows.isNotEmpty) return (rows.first['id'] as num?)?.toInt();
    }
    final name = (item['product_name'] ?? '').toString().trim();
    if (name.isNotEmpty) {
      final rows = await txn.query(
        'products',
        columns: ['id'],
        where: 'name = ? COLLATE NOCASE',
        whereArgs: [name],
        limit: 1,
      );
      if (rows.isNotEmpty) return (rows.first['id'] as num?)?.toInt();
    }
    return null;
  }

  Future<bool> _isAvcoEnabled(dynamic txn) async {
    final bsMethodRows = await txn.query(
      'business_settings',
      columns: ['stock_accounting_method'],
      orderBy: 'id DESC',
      limit: 1,
    );
    final rawMethod = bsMethodRows.isNotEmpty
        ? (bsMethodRows.first['stock_accounting_method'] as String? ?? 'FIFO')
            .trim()
            .toUpperCase()
        : 'FIFO';
    return rawMethod == 'AVCO' || rawMethod.contains('AVERAGE');
  }

  /// Computes updated unit cost for an incoming purchase/GRN line.
  /// Excludes free [bonusQty] from the cost numerator so unit cost is diluted
  /// accurately across `(paidBaseQty + bonusBaseQty)` when AVCO or bonus qty applies.
  Future<double?> _computeIncomingUnitCost(
    dynamic txn, {
    required int productId,
    int? variationId,
    required double paidBaseQty,
    required double totalAddedBaseQty,
    required double? baseUnitCost,
    required bool useWeightedAverageCost,
  }) async {
    if (baseUnitCost == null || totalAddedBaseQty <= 0) return baseUnitCost;
    final incomingCostNumerator = paidBaseQty * baseUnitCost;
    if (!useWeightedAverageCost) {
      // Even under FIFO/LIFO, free bonus units dilute the effective cost of this lot
      if (totalAddedBaseQty > paidBaseQty + 0.0001) {
        return double.parse(
          (incomingCostNumerator / totalAddedBaseQty).toStringAsFixed(4),
        );
      }
      return baseUnitCost;
    }

    double oldQty = 0.0;
    double oldCost = baseUnitCost;
    if (variationId != null) {
      final vRows = await txn.query(
        'variations',
        columns: ['stock_quantity', 'purchase_price'],
        where: 'id = ?',
        whereArgs: [variationId],
        limit: 1,
      );
      if (vRows.isNotEmpty) {
        oldQty = ((vRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0)
            .clamp(0.0, double.infinity);
        oldCost =
            (vRows.first['purchase_price'] as num?)?.toDouble() ?? baseUnitCost;
      }
    } else {
      final pRows = await txn.query(
        'products',
        columns: ['stock_quantity', 'purchase_price'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (pRows.isNotEmpty) {
        oldQty = ((pRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0)
            .clamp(0.0, double.infinity);
        oldCost =
            (pRows.first['purchase_price'] as num?)?.toDouble() ?? baseUnitCost;
      }
    }
    final totalQty = oldQty + totalAddedBaseQty;
    if (totalQty <= 0) return baseUnitCost;
    return double.parse(
      (((oldQty * oldCost) + incomingCostNumerator) / totalQty)
          .toStringAsFixed(4),
    );
  }

  Future<Set<int>> _applyPurchaseEffects(
    dynamic txn, {
    required int purchaseId,
    required Purchase purchase,
    required List<Map<String, dynamic>> items,
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
  }) async {
    final statusLower = purchase.status.trim().toLowerCase();
    final isReceived = statusLower == 'received';
    final isPartial = statusLower == 'partial';
    final applyStock = isReceived || isPartial;
    final affectedProductIds = <int>{};
    final useWeightedAverageCost = await _isAvcoEnabled(txn);

    for (var item in items) {
      final productId = await _resolvePurchaseProductId(txn, item);
      final variationId = item['variation_id'] as int?;
      final qty = (item['quantity'] as num).toDouble();
      final rawRecvQty = (item['received_quantity'] as num?)?.toDouble() ?? 0.0;
      final effectiveQty =
          isReceived ? qty : (isPartial ? rawRecvQty.clamp(0.0, qty) : 0.0);
      final rawBonusQty = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
      final bonusQty = isReceived
          ? rawBonusQty
          : (isPartial && qty > 0 ? rawBonusQty * (effectiveQty / qty) : 0.0);
      final unitMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
      final safeMult = unitMult > 0 ? unitMult : 1.0;
      final paidBaseQty = effectiveQty * safeMult;
      final stockDelta = (effectiveQty + bonusQty) * safeMult;
      final unitCost = (item['purchase_price'] as num?)?.toDouble() ??
          (item['unit_cost'] as num?)?.toDouble();
      final baseUnitCost = unitCost != null
          ? double.parse((unitCost / safeMult).toStringAsFixed(4))
          : null;
      final sellingPrice = (item['selling_price'] as num?)?.toDouble();
      final batchNo =
          (item['batch_number'] ?? item['lot_number'])?.toString().trim();
      final mfgDate = item['manufacturing_date']?.toString().trim();
      final expDate =
          (item['expiry_date'] ?? item['exp_date'])?.toString().trim();

      if (productId != null) {
        if (applyStock && stockDelta > 0) {
          affectedProductIds.add(productId);
          final resolvedCost = await _computeIncomingUnitCost(
            txn,
            productId: productId,
            variationId: variationId,
            paidBaseQty: paidBaseQty,
            totalAddedBaseQty: stockDelta,
            baseUnitCost: baseUnitCost,
            useWeightedAverageCost: useWeightedAverageCost,
          );

          if (variationId != null) {
            if (resolvedCost != null &&
                sellingPrice != null &&
                sellingPrice > 0) {
              await txn.rawUpdate(
                'UPDATE variations SET purchase_price = ?, selling_price = ? WHERE id = ?',
                [resolvedCost, sellingPrice, variationId],
              );
            } else if (resolvedCost != null) {
              await txn.rawUpdate(
                'UPDATE variations SET purchase_price = ? WHERE id = ?',
                [resolvedCost, variationId],
              );
            }
          } else {
            if (resolvedCost != null &&
                sellingPrice != null &&
                sellingPrice > 0) {
              await txn.rawUpdate(
                'UPDATE products SET purchase_price = ?, selling_price = ? WHERE id = ?',
                [resolvedCost, sellingPrice, productId],
              );
            } else if (resolvedCost != null) {
              await txn.rawUpdate(
                'UPDATE products SET purchase_price = ? WHERE id = ?',
                [resolvedCost, productId],
              );
            }
          }
          await adjustLocationStock(
            txn,
            productId: productId,
            locationId: purchase.locationId > 0 ? purchase.locationId : 1,
            delta: stockDelta,
          );
          await adjustProductAndVariationStock(
            txn,
            productId: productId,
            variationId: variationId,
            delta: stockDelta,
          );

          // If expiry date or batch is provided, update product metadata
          if (expDate != null && expDate.isNotEmpty) {
            if (batchNo != null && batchNo.isNotEmpty) {
              await txn.rawUpdate(
                'UPDATE products SET expiry_date = ?, batch_number = ? WHERE id = ?',
                [expDate, batchNo, productId],
              );
            } else {
              await txn.rawUpdate(
                'UPDATE products SET expiry_date = ? WHERE id = ?',
                [expDate, productId],
              );
            }
          } else if (batchNo != null && batchNo.isNotEmpty) {
            await txn.rawUpdate(
              'UPDATE products SET batch_number = ? WHERE id = ?',
              [batchNo, productId],
            );
          }
        }

        // Automatically record into product_serials_batches table for stock tracking & expiry alerts
        final serialsList = (item['serials'] as List?)?.cast<String>() ?? [];
        final startSerial = item['start_serial'] as String? ?? '';
        final endSerial = item['end_serial'] as String? ?? '';
        final warrantyMonths = (item['warranty_months'] as num?)?.toInt() ?? 0;
        final safeLocId = purchase.locationId > 0 ? purchase.locationId : 1;
        final batchLineInStock = applyStock && stockDelta > 0;
        final batchPurchaseCost = (unitCost != null && stockDelta > 0)
            ? double.parse(
                ((effectiveQty * unitCost) / stockDelta).toStringAsFixed(4))
            : (baseUnitCost ?? unitCost ?? 0.0);

        if (serialsList.isNotEmpty) {
          final prodRow = await txn.query('products',
              where: 'id = ?', whereArgs: [productId], limit: 1);
          final prodName = prodRow.isNotEmpty
              ? (prodRow.first['name'] as String? ?? 'Product')
              : (item['product_name'] ?? 'Product');
          final prodSku = prodRow.isNotEmpty
              ? (prodRow.first['sku'] as String? ?? '')
              : (item['sku'] ?? '');

          for (final sn in serialsList) {
            final cleanSn = sn.trim();
            if (cleanSn.isEmpty) continue;
            await txn.insert('product_serials_batches', {
              'product_id': productId,
              'product_name': prodName,
              'sku': prodSku,
              'serial_number_1': cleanSn,
              'batch_number': batchNo ?? '',
              'manufacturing_date': mfgDate ?? '',
              'expiry_date': expDate ?? '',
              'warranty_months': warrantyMonths,
              'status': batchLineInStock ? 'in_stock' : purchase.status,
              'purchase_id': purchaseId,
              'location_id': safeLocId,
              'purchase_price': batchPurchaseCost,
              'selling_price': sellingPrice ?? 0.0,
              'quantity': batchLineInStock ? 1.0 : 0.0,
              'notes': (startSerial.isNotEmpty && endSerial.isNotEmpty)
                  ? 'Lot: $batchNo ($startSerial - $endSerial)'
                  : 'Recorded via Purchase ${purchase.refNo}',
              'created_at': DateTime.now().toIso8601String(),
            });
          }
        } else if (batchNo != null && batchNo.isNotEmpty) {
          final prodRow = await txn.query('products',
              where: 'id = ?', whereArgs: [productId], limit: 1);
          final prodName = prodRow.isNotEmpty
              ? (prodRow.first['name'] as String? ?? 'Product')
              : (item['product_name'] ?? 'Product');
          final prodSku = prodRow.isNotEmpty
              ? (prodRow.first['sku'] as String? ?? '')
              : (item['sku'] ?? '');

          await txn.insert('product_serials_batches', {
            'product_id': productId,
            'product_name': prodName,
            'sku': prodSku,
            'batch_number': batchNo,
            'manufacturing_date': mfgDate ?? '',
            'expiry_date': expDate ?? '',
            'warranty_months': warrantyMonths,
            'status': batchLineInStock ? 'in_stock' : purchase.status,
            'purchase_id': purchaseId,
            'location_id': safeLocId,
            'purchase_price': batchPurchaseCost,
            'selling_price': sellingPrice ?? 0.0,
            'quantity': batchLineInStock ? stockDelta : 0.0,
            'notes': (startSerial.isNotEmpty && endSerial.isNotEmpty)
                ? 'Lot Range: $startSerial - $endSerial'
                : 'Recorded via Purchase ${purchase.refNo}',
            'created_at': DateTime.now().toIso8601String(),
          });
        }
      }
    }

    // Update supplier khata balance if goods are received/partial (non-PO) and due amount remains
    if (applyStock &&
        !purchase.isPurchaseOrder &&
        purchase.supplierId != null &&
        purchase.dueAmount > 0) {
      await txn.rawUpdate(
        'UPDATE contacts SET balance = balance + ? WHERE id = ?',
        [purchase.dueAmount, purchase.supplierId],
      );
    }

    // If supplier was paid, debit the selected/default Payment Account (never Cash Register)
    // and log both `payment_transactions` and `account_transactions` (`type = 'debit'`).
    // Pending cheques are NOT debited until cleared; 'advance' deducts from supplier advance balance.
    if (purchase.paidAmount > 0) {
      await _recordPurchasePaymentInTxn(
        txn,
        purchaseId: purchaseId,
        locationId: purchase.locationId,
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: purchase.paidAmount,
        paymentMethod: purchase.paymentMethod,
        preferredAccountId: purchase.paymentAccountId,
        refNo: purchase.refNo,
        transactionDate: purchase.purchaseDate,
        note: purchase.paymentNote.isNotEmpty
            ? purchase.paymentNote
            : 'Payment for Purchase ${purchase.refNo}',
        createdBy: 'System',
        chequeNumber: chequeNumber,
        bankName: bankName,
        chequeDueDate: chequeDueDate,
        documentPath: purchase.documentPath,
      );
    }
    return affectedProductIds;
  }

  /// Update purchase status (e.g. 'ordered' -> 'received', 'pending' -> 'received', or revert)
  Future<bool> updatePurchaseStatus(int purchaseId, String newStatus) async {
    requirePermission('purchase.edit', anyOf: const ['purchase.create']);
    final normalizedNewStatus = newStatus.trim().toLowerCase();
    return await db.transaction((txn) async {
      final rows = await txn.query('purchases',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [purchaseId],
          limit: 1);
      if (rows.isEmpty) return false;
      final purchase = Purchase.fromMap(rows.first);
      await enforceFiscalLock(txn, purchase.createdAt);
      final oldStatus = purchase.status.trim().toLowerCase();
      if (oldStatus == normalizedNewStatus) return true;

      final items = purchase.getItems();
      final locId = purchase.locationId > 0 ? purchase.locationId : 1;
      final affectedProductIds = <int>{};

      // 1. Transitioning TO received or partial from non-received:
      if (oldStatus != 'received' &&
          (normalizedNewStatus == 'received' ||
              (normalizedNewStatus == 'partial' && oldStatus != 'partial'))) {
        final useAvco = await _isAvcoEnabled(txn);
        final isToReceived = normalizedNewStatus == 'received';
        bool anyReceivedApplied = false;
        for (final item in items) {
          final productId = await _resolvePurchaseProductId(txn, item);
          final variationId = item['variation_id'] as int?;
          final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
          final alreadyRecv = oldStatus == 'partial'
              ? ((item['received_quantity'] as num?)?.toDouble() ?? 0.0)
              : 0.0;
          final desiredRecv = isToReceived
              ? (qty - alreadyRecv).clamp(0.0, double.infinity).toDouble()
              : ((item['received_quantity'] as num?)?.toDouble() ?? 0.0)
                  .clamp(0.0, qty)
                  .toDouble();
          if (desiredRecv <= 0) {
            if (isToReceived) item['received_quantity'] = qty;
            continue;
          }
          anyReceivedApplied = true;
          final rawBonus = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
          final bonusQty = qty > 0
              ? rawBonus * (desiredRecv / qty)
              : (alreadyRecv > 0 ? 0.0 : rawBonus);
          final unitMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
          final safeMult = unitMult > 0 ? unitMult : 1.0;
          final paidBaseQty = desiredRecv * safeMult;
          final stockDelta = (desiredRecv + bonusQty) * safeMult;
          final rawUnitCost = (item['purchase_price'] as num?)?.toDouble() ??
              (item['unit_cost'] as num?)?.toDouble();
          final rawBaseCost = rawUnitCost != null
              ? double.parse((rawUnitCost / safeMult).toStringAsFixed(4))
              : null;
          final sellingPrice = (item['selling_price'] as num?)?.toDouble();
          final batchNo =
              (item['batch_number'] ?? item['lot_number'])?.toString().trim();
          final expDate =
              (item['expiry_date'] ?? item['exp_date'])?.toString().trim();

          if (productId != null) {
            affectedProductIds.add(productId);
            final unitCost = await _computeIncomingUnitCost(
              txn,
              productId: productId,
              variationId: variationId,
              paidBaseQty: paidBaseQty,
              totalAddedBaseQty: stockDelta,
              baseUnitCost: rawBaseCost,
              useWeightedAverageCost: useAvco,
            );
            if (variationId != null) {
              if (unitCost != null &&
                  sellingPrice != null &&
                  sellingPrice > 0) {
                await txn.rawUpdate(
                  'UPDATE variations SET purchase_price = ?, selling_price = ? WHERE id = ?',
                  [unitCost, sellingPrice, variationId],
                );
              } else if (unitCost != null) {
                await txn.rawUpdate(
                  'UPDATE variations SET purchase_price = ? WHERE id = ?',
                  [unitCost, variationId],
                );
              }
            } else {
              if (unitCost != null &&
                  sellingPrice != null &&
                  sellingPrice > 0) {
                await txn.rawUpdate(
                  'UPDATE products SET purchase_price = ?, selling_price = ? WHERE id = ?',
                  [unitCost, sellingPrice, productId],
                );
              } else if (unitCost != null) {
                await txn.rawUpdate(
                  'UPDATE products SET purchase_price = ? WHERE id = ?',
                  [unitCost, productId],
                );
              }
            }
            if (stockDelta > 0) {
              await adjustLocationStock(
                txn,
                productId: productId,
                locationId: locId,
                delta: stockDelta,
              );
              await adjustProductAndVariationStock(
                txn,
                productId: productId,
                variationId: variationId,
                delta: stockDelta,
              );
            }
            if (isToReceived) {
              item['received_quantity'] = qty;
            }

            if (expDate != null && expDate.isNotEmpty) {
              if (batchNo != null && batchNo.isNotEmpty) {
                await txn.rawUpdate(
                  'UPDATE products SET expiry_date = ?, batch_number = ? WHERE id = ?',
                  [expDate, batchNo, productId],
                );
              } else {
                await txn.rawUpdate(
                  'UPDATE products SET expiry_date = ? WHERE id = ?',
                  [expDate, productId],
                );
              }
            } else if (batchNo != null && batchNo.isNotEmpty) {
              await txn.rawUpdate(
                'UPDATE products SET batch_number = ? WHERE id = ?',
                [batchNo, productId],
              );
            }

            // Activate and accumulate stock quantity on matching batch rows (never overwrite prior partial qty)
            if (batchNo != null && batchNo.isNotEmpty && stockDelta > 0) {
              await txn.rawUpdate(
                'UPDATE product_serials_batches '
                'SET status = \'in_stock\', quantity = COALESCE(quantity, 0) + ?, location_id = ? '
                'WHERE purchase_id = ? AND product_id = ? AND batch_number = ? '
                'AND COALESCE(serial_number_1, \'\') = \'\' '
                'AND COALESCE(serial_number_2, \'\') = \'\'',
                [stockDelta, locId, purchaseId, productId, batchNo],
              );
            }
          }
        }

        // Activate serial entries (quantity = 1.0 per serial) & remaining non-serial rows
        // without resurrecting already-sold/returned batch rows (`quantity <= 0`).
        if (isToReceived || anyReceivedApplied) {
          await txn.rawUpdate(
            'UPDATE product_serials_batches '
            'SET status = CASE WHEN quantity > 0 OR COALESCE(serial_number_1, \'\') != \'\' OR COALESCE(serial_number_2, \'\') != \'\' THEN \'in_stock\' ELSE status END, '
            'quantity = CASE WHEN COALESCE(serial_number_1, \'\') != \'\' OR COALESCE(serial_number_2, \'\') != \'\' THEN 1.0 ELSE quantity END, '
            'location_id = CASE WHEN COALESCE(location_id, 0) <= 0 THEN ? ELSE location_id END '
            'WHERE purchase_id = ?',
            [locId, purchaseId],
          );
        }

        // Add due amount to supplier balance (skip if PO already billed via partial GRNs)
        if (!purchase.isPurchaseOrder &&
            oldStatus != 'partial' &&
            (isToReceived || anyReceivedApplied) &&
            purchase.supplierId != null &&
            purchase.dueAmount > 0) {
          await txn.rawUpdate(
            'UPDATE contacts SET balance = balance + ? WHERE id = ?',
            [purchase.dueAmount, purchase.supplierId],
          );
        }
      }
      // 2. Transitioning FROM received/partial to non-received:
      else if ((oldStatus == 'received' || oldStatus == 'partial') &&
          normalizedNewStatus != 'received') {
        await _assertPurchaseStockReversible(
          txn,
          purchase: purchase,
          oldItems: items,
          actionLabel: 'revert status of',
        );
        // When reverting received -> partial on a PO, recompute received_quantity from active child GRNs if any
        final Map<String, double> grnQtyByKey = {};
        if (oldStatus == 'received' && normalizedNewStatus == 'partial') {
          final childGrns = await txn.query(
            'purchases',
            columns: ['items_json'],
            where:
                "po_id = ? AND deleted_at IS NULL AND status IN ('received', 'partial')",
            whereArgs: [purchaseId],
          );
          for (final grn in childGrns) {
            final raw = grn['items_json'] as String? ?? '[]';
            try {
              final decoded =
                  (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
              for (final gi in decoded) {
                final pid = gi['product_id'];
                final vid = gi['variation_id'];
                final k = '$pid|${vid ?? ''}';
                grnQtyByKey[k] = (grnQtyByKey[k] ?? 0.0) +
                    ((gi['quantity'] as num?)?.toDouble() ?? 0.0);
              }
            } catch (_) {}
          }
        }
        final useAvcoRevert = await _isAvcoEnabled(txn);
        for (final item in items) {
          final productId = await _resolvePurchaseProductId(txn, item);
          final variationId = item['variation_id'] as int?;
          final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
          final key = '${item['product_id'] ?? productId}|${variationId ?? ''}';
          final double targetKeptQty =
              (oldStatus == 'received' && normalizedNewStatus == 'partial')
                  ? (grnQtyByKey[key] ?? 0.0).clamp(0.0, qty).toDouble()
                  : 0.0;
          final prevAppliedQty = oldStatus == 'partial'
              ? ((item['received_quantity'] as num?)?.toDouble() ?? 0.0)
                  .clamp(0.0, qty)
                  .toDouble()
              : qty;
          final revertQty =
              (prevAppliedQty - targetKeptQty).clamp(0.0, qty).toDouble();
          final rawBonus = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
          final bonusQty = qty > 0 ? rawBonus * (revertQty / qty) : 0.0;
          final unitMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
          final safeMult = unitMult > 0 ? unitMult : 1.0;
          final paidBaseQty = revertQty * safeMult;
          final stockDelta = (revertQty + bonusQty) * safeMult;
          final rawUnitCost = (item['purchase_price'] as num?)?.toDouble() ??
              (item['unit_cost'] as num?)?.toDouble();
          item['received_quantity'] = targetKeptQty;
          if (productId != null && stockDelta > 0) {
            affectedProductIds.add(productId);
            if (useAvcoRevert) {
              await _revertAvcoContributionInTxn(
                txn,
                productId: productId,
                variationId: variationId,
                paidBaseQty: paidBaseQty,
                stockDelta: stockDelta,
                rawUnitCost: rawUnitCost,
                safeMult: safeMult,
              );
            }
            await adjustLocationStock(
              txn,
              productId: productId,
              locationId: locId,
              delta: -stockDelta,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: productId,
              variationId: variationId,
              delta: -stockDelta,
            );
          }
        }

        // Deactivate serial/batch entries and zero out their available quantity when reverting completely
        if (normalizedNewStatus != 'partial' || grnQtyByKey.isEmpty) {
          await txn.rawUpdate(
            'UPDATE product_serials_batches SET status = ?, quantity = 0.0 WHERE purchase_id = ?',
            [normalizedNewStatus, purchaseId],
          );
        }

        // Revert supplier balance without erasing advance credit
        if (!purchase.isPurchaseOrder &&
            (normalizedNewStatus != 'partial' || grnQtyByKey.isEmpty) &&
            purchase.supplierId != null &&
            purchase.dueAmount > 0) {
          await txn.rawUpdate(
            'UPDATE contacts SET balance = balance - ? WHERE id = ?',
            [purchase.dueAmount, purchase.supplierId],
          );
        }
      }

      // Update purchases table
      await txn.update(
        'purchases',
        {
          'status': normalizedNewStatus,
          'items_json': jsonEncode(items),
        },
        where: 'id = ?',
        whereArgs: [purchaseId],
      );

      // Queue purchase status & authoritative product snapshots for live MySQL sync
      final updatedPurchaseMap = Map<String, dynamic>.from(rows.first)
        ..['status'] = normalizedNewStatus
        ..['items_json'] = jsonEncode(items);
      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase',
        entityId: purchaseId.toString(),
        action: 'update_status',
        payload: {
          'id': purchaseId,
          'ref_no': purchase.refNo,
          'status': normalizedNewStatus,
          'purchase': updatedPurchaseMap,
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      return true;
    }).then((ok) async {
      if (ok) {
        await recordActivity(
          action: 'updated',
          entityType: 'purchase',
          entityId: purchaseId,
          newValues: {'status': normalizedNewStatus},
        );
        notifySyncAndRealtime(
          stockChanged: true,
          source: 'purchase_status',
          extra: {'purchaseId': purchaseId},
        );
      }
      return ok;
    });
  }

  /// Default ERP integrity guard: blocks deleting, reverting, or reducing a
  /// received purchase when any of its received stock/batches has already been
  /// sold, returned, or transferred (preventing negative stock & corrupted COGS).
  Future<void> _assertPurchaseStockReversible(
    DatabaseExecutor txn, {
    required Purchase purchase,
    required List<Map<String, dynamic>> oldItems,
    List<Map<String, dynamic>> newItems = const [],
    required String actionLabel,
  }) async {
    if (DatabaseService.suppressSync) return;
    final purchaseId = purchase.id;
    if (purchaseId == null) return;

    // 1. Block if linked Purchase Returns exist
    final returnRows = await txn.rawQuery(
      'SELECT COUNT(*) AS cnt FROM purchase_returns WHERE purchase_id = ?',
      [purchaseId],
    );
    final returnCount = (returnRows.first['cnt'] as num?)?.toInt() ?? 0;
    if (returnCount > 0) {
      throw StateError(
        'Cannot $actionLabel purchase "${purchase.refNo}" because $returnCount linked Purchase Return(s) exist. '
        'Remove or settle the linked return(s) first.',
      );
    }

    // 2. Block if any serials/batches from this purchase were already sold
    final soldBatchRows = await txn.rawQuery(
      "SELECT COUNT(*) AS cnt FROM product_serials_batches "
      "WHERE purchase_id = ? AND (sale_id IS NOT NULL OR LOWER(COALESCE(status, '')) = 'sold')",
      [purchaseId],
    );
    final soldBatchCount = (soldBatchRows.first['cnt'] as num?)?.toInt() ?? 0;
    if (soldBatchCount > 0) {
      throw StateError(
        'Cannot $actionLabel purchase "${purchase.refNo}" because serialized/batch items from this purchase have already been sold. '
        'Use Purchase Return or Sale Return instead.',
      );
    }

    // 3. Aggregate net base-unit stock reduction per product & variation
    final oldQtyByProd = <int, double>{};
    final oldQtyByVar = <int, double>{};
    for (final item in oldItems) {
      final pid = await _resolvePurchaseProductId(txn, item);
      if (pid == null) continue;
      final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
      final bonus = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
      final mult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
      final baseQty = (qty + bonus) * (mult > 0 ? mult : 1.0);
      oldQtyByProd[pid] = (oldQtyByProd[pid] ?? 0.0) + baseQty;
      final vid = item['variation_id'] as int?;
      if (vid != null) {
        oldQtyByVar[vid] = (oldQtyByVar[vid] ?? 0.0) + baseQty;
      }
    }

    final newQtyByProd = <int, double>{};
    final newQtyByVar = <int, double>{};
    for (final item in newItems) {
      final pid = await _resolvePurchaseProductId(txn, item);
      if (pid == null) continue;
      final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
      final bonus = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
      final mult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
      final baseQty = (qty + bonus) * (mult > 0 ? mult : 1.0);
      newQtyByProd[pid] = (newQtyByProd[pid] ?? 0.0) + baseQty;
      final vid = item['variation_id'] as int?;
      if (vid != null) {
        newQtyByVar[vid] = (newQtyByVar[vid] ?? 0.0) + baseQty;
      }
    }

    final locId = purchase.locationId > 0 ? purchase.locationId : 1;
    String fmt(double v) =>
        v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

    for (final entry in oldQtyByProd.entries) {
      final pid = entry.key;
      final netReduction = entry.value - (newQtyByProd[pid] ?? 0.0);
      if (netReduction <= 0.0001) continue;

      final prodRows = await txn.query(
        'products',
        columns: ['name', 'stock_quantity', 'manage_stock'],
        where: 'id = ?',
        whereArgs: [pid],
        limit: 1,
      );
      if (prodRows.isEmpty) continue;
      final manageStock = (prodRows.first['manage_stock'] as int? ?? 1) != 0;
      if (!manageStock) continue;
      final prodName = (prodRows.first['name'] as String?) ?? 'Product #$pid';
      final globalQty =
          (prodRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;

      if (globalQty + 0.0001 < netReduction) {
        throw StateError(
          'Cannot $actionLabel purchase "${purchase.refNo}": stock for "$prodName" has already been sold or consumed '
          '(Available: ${fmt(globalQty)}, Required to reverse: ${fmt(netReduction)}). '
          'Use Purchase Return instead to keep inventory and profit accurate.',
        );
      }

      final locRows = await txn.query(
        'product_locations',
        columns: ['qty_available'],
        where: 'product_id = ? AND location_id = ?',
        whereArgs: [pid, locId],
        limit: 1,
      );
      if (locRows.isNotEmpty) {
        final locQty =
            (locRows.first['qty_available'] as num?)?.toDouble() ?? 0.0;
        if (locQty + 0.0001 < netReduction) {
          throw StateError(
            'Cannot $actionLabel purchase "${purchase.refNo}": branch stock for "$prodName" is only ${fmt(locQty)} '
            '(Required to reverse: ${fmt(netReduction)}). Stock has already been sold or transferred — use Purchase Return instead.',
          );
        }
      }
    }

    for (final entry in oldQtyByVar.entries) {
      final vid = entry.key;
      final netReduction = entry.value - (newQtyByVar[vid] ?? 0.0);
      if (netReduction <= 0.0001) continue;
      final vRows = await txn.query(
        'variations',
        columns: ['name', 'stock_quantity'],
        where: 'id = ?',
        whereArgs: [vid],
        limit: 1,
      );
      if (vRows.isEmpty) continue;
      final varQty = (vRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      if (varQty + 0.0001 < netReduction) {
        final vName = (vRows.first['name'] as String?) ?? 'Variation #$vid';
        throw StateError(
          'Cannot $actionLabel purchase "${purchase.refNo}": variation "$vName" has already been sold or consumed '
          '(Available: ${fmt(varQty)}, Required to reverse: ${fmt(netReduction)}). Use Purchase Return instead.',
        );
      }
    }
  }

  Future<bool> deletePurchase(int purchaseId, {String? reason}) async {
    requirePermission('purchase.delete');
    bool wasReceivedFlag = false;
    final deleted = await db.transaction((txn) async {
      final rows = await txn.query('purchases',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [purchaseId],
          limit: 1);
      if (rows.isEmpty) return false;
      final purchase = Purchase.fromMap(rows.first);
      await enforceFiscalLock(txn, purchase.createdAt);
      final statusLower = purchase.status.trim().toLowerCase();
      final wasReceived = statusLower == 'received' || statusLower == 'partial';
      wasReceivedFlag = wasReceived;
      final affectedProductIds = <int>{};

      // 1. Guard & reverse stock + branch location stock if goods were received/partial into inventory
      if (wasReceived) {
        await _assertPurchaseStockReversible(
          txn,
          purchase: purchase,
          oldItems: purchase.getItems(),
          actionLabel: 'delete',
        );
        final locId = purchase.locationId > 0 ? purchase.locationId : 1;
        final useAvcoDelete = await _isAvcoEnabled(txn);
        for (final item in purchase.getItems()) {
          final productId = await _resolvePurchaseProductId(txn, item);
          final variationId = item['variation_id'] as int?;
          final orderedQty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
          final qty = (statusLower == 'partial' &&
                  item['received_quantity'] != null)
              ? ((item['received_quantity'] as num?)?.toDouble() ?? orderedQty)
              : orderedQty;
          final bonusQty = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
          final unitMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
          final safeMult = unitMult > 0 ? unitMult : 1.0;
          final paidBaseQty = qty * safeMult;
          final stockDelta = (qty + bonusQty) * safeMult;
          final rawUnitCost = (item['purchase_price'] as num?)?.toDouble() ??
              (item['unit_cost'] as num?)?.toDouble();
          if (productId != null && stockDelta > 0) {
            affectedProductIds.add(productId);
            if (useAvcoDelete) {
              await _revertAvcoContributionInTxn(
                txn,
                productId: productId,
                variationId: variationId,
                paidBaseQty: paidBaseQty,
                stockDelta: stockDelta,
                rawUnitCost: rawUnitCost,
                safeMult: safeMult,
              );
            }
            await adjustLocationStock(
              txn,
              productId: productId,
              locationId: locId,
              delta: -stockDelta,
            );
            await adjustProductAndVariationStock(
              txn,
              productId: productId,
              variationId: variationId,
              delta: -stockDelta,
            );
          }
        }
      }

      // 2. Reverse batch entries
      await txn.delete('product_serials_batches',
          where: 'purchase_id = ?', whereArgs: [purchaseId]);

      // 3. Reverse supplier balance if received/partial (without clamping advance credit to 0)
      if (wasReceived &&
          purchase.supplierId != null &&
          purchase.dueAmount > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [purchase.dueAmount, purchase.supplierId],
        );
      }

      // 4. Reverse all recorded payment_transactions installments & restore payment accounts / cash register
      await _reversePurchasePaymentsInTxn(txn, purchase);

      // 5. If deleting a GRN converted from a PO, distribute received_quantity reversal across all matching PO lines
      if (purchase.convertedFromPoId != null) {
        final poRows = await txn.query(
          'purchases',
          where: 'id = ?',
          whereArgs: [purchase.convertedFromPoId],
          limit: 1,
        );
        if (poRows.isNotEmpty) {
          final parentPo = Purchase.fromMap(poRows.first);
          final poItems = parentPo.getItems();
          for (final grnItem in purchase.getItems()) {
            final grnProdId = grnItem['product_id'];
            final grnVarId = grnItem['variation_id'];
            double remToRevert =
                (grnItem['quantity'] as num?)?.toDouble() ?? 0.0;
            for (final poLine in poItems) {
              if (remToRevert <= 0.0001) break;
              if (poLine['product_id'] == grnProdId &&
                  poLine['variation_id'] == grnVarId) {
                final prevRecv =
                    (poLine['received_quantity'] as num?)?.toDouble() ?? 0.0;
                if (prevRecv <= 0) continue;
                final take = prevRecv >= remToRevert ? remToRevert : prevRecv;
                poLine['received_quantity'] =
                    (prevRecv - take).clamp(0.0, double.infinity);
                remToRevert -= take;
              }
            }
          }
          final anyRecv = poItems.any(
              (l) => ((l['received_quantity'] as num?)?.toDouble() ?? 0.0) > 0);
          await txn.update(
            'purchases',
            {
              'status': anyRecv ? 'partial' : 'ordered',
              'items_json': jsonEncode(poItems),
            },
            where: 'id = ?',
            whereArgs: [purchase.convertedFromPoId],
          );
        }
      }

      // 5. Delete contact_payment associated with this purchase ref
      await txn.delete('contact_payments',
          where: 'ref_no = ? AND payment_type = ?',
          whereArgs: [purchase.refNo, 'pay']);

      // 6. Soft-delete purchase (preserves audit trail while excluding from active queries/reports)
      await softDeleteRow(txn, 'purchases', purchaseId, reason: reason);

      // 7. Sync queue (purchase delete + reversed product snapshots)
      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase',
        entityId: purchaseId.toString(),
        action: 'delete',
        payload: {'id': purchaseId, 'ref_no': purchase.refNo},
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'deleted',
        entityType: 'purchase',
        entityId: purchaseId,
        oldValues: {
          'ref_no': purchase.refNo,
          'supplier_name': purchase.supplierName,
          'total_amount': purchase.totalAmount,
        },
        txn: txn,
      );

      return true;
    });
    if (deleted) {
      notifySyncAndRealtime(
        stockChanged: wasReceivedFlag,
        source: 'purchase_delete',
        extra: {'purchaseId': purchaseId},
      );
    }
    return deleted;
  }

  @override
  Future<List<Purchase>> getPurchases() async {
    final rows = await db.query(
      'purchases',
      where: 'deleted_at IS NULL',
      orderBy: 'id DESC',
    );
    return rows.map((e) => Purchase.fromMap(e)).toList();
  }

  @override
  Future<PagedResult<Purchase>> getPurchasesPaged({
    String? status,
    String? paymentStatus,
    String? search,
    bool? purchaseOrdersOnly,
    int page = 1,
    int pageSize = 25,
    int? cursorId,
    bool includeTotalCount = true,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize < 1 ? 25 : pageSize;
    final baseConditions = <String>['deleted_at IS NULL'];
    final baseArgs = <dynamic>[];

    if (purchaseOrdersOnly == true) {
      baseConditions.add('is_purchase_order = 1');
    } else if (purchaseOrdersOnly == false) {
      baseConditions.add('COALESCE(is_purchase_order, 0) = 0');
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      baseConditions.add('status = ?');
      baseArgs.add(status);
    }
    if (paymentStatus != null &&
        paymentStatus.isNotEmpty &&
        paymentStatus != 'all') {
      baseConditions.add('payment_status = ?');
      baseArgs.add(paymentStatus);
    }
    final cleanSearch = search?.trim() ?? '';
    if (cleanSearch.isNotEmpty) {
      final q = '%$cleanSearch%';
      baseConditions.add(
          '(ref_no LIKE ? OR supplier_name LIKE ? OR COALESCE(representative_name, \'\') LIKE ?)');
      baseArgs.addAll([q, q, q]);
    }

    final queryConditions = List<String>.from(baseConditions);
    final queryArgs = List<dynamic>.from(baseArgs);
    if (cursorId != null) {
      queryConditions.add('id < ?');
      queryArgs.add(cursorId);
    }

    final rows = await db.query(
      'purchases',
      where: queryConditions.isNotEmpty ? queryConditions.join(' AND ') : null,
      whereArgs: queryArgs.isNotEmpty ? queryArgs : null,
      orderBy: 'id DESC',
      limit: safePageSize + 1,
      offset: cursorId != null ? null : (safePage - 1) * safePageSize,
    );

    final hasMore = rows.length > safePageSize;
    final items = rows.take(safePageSize).map(Purchase.fromMap).toList();

    int totalCount = 0;
    if (includeTotalCount) {
      final baseWhere = baseConditions.isNotEmpty
          ? 'WHERE ${baseConditions.join(' AND ')}'
          : '';
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS total FROM purchases $baseWhere',
        baseArgs,
      );
      totalCount = (countRows.first['total'] as int?) ?? 0;
    }

    return PagedResult<Purchase>(
      items: items,
      totalCount: totalCount,
      currentPage: safePage,
      pageSize: safePageSize,
      nextCursorId: items.isNotEmpty ? items.last.id : cursorId,
      hasMore: hasMore,
    );
  }

  /// Computes purchase summary metrics and tab counts in a single SQL query.
  Future<Map<String, num>> getPurchaseSummaryStats() async {
    final rows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_count,
        COALESCE(SUM(total_amount), 0.0) AS total_amount,
        COALESCE(SUM(CASE WHEN total_amount - paid_amount > 0 THEN total_amount - paid_amount ELSE 0 END), 0.0) AS total_due,
        COALESCE(SUM(CASE WHEN status = 'received' THEN 1 ELSE 0 END), 0) AS received_count,
        COALESCE(SUM(CASE WHEN status = 'ordered' THEN 1 ELSE 0 END), 0) AS ordered_count,
        COALESCE(SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END), 0) AS pending_count
      FROM purchases
      WHERE deleted_at IS NULL AND COALESCE(is_purchase_order, 0) = 0
    ''');
    final r = rows.first;
    return {
      'totalCount': (r['total_count'] as num?)?.toInt() ?? 0,
      'totalAmount': (r['total_amount'] as num?)?.toDouble() ?? 0.0,
      'totalDue': (r['total_due'] as num?)?.toDouble() ?? 0.0,
      'receivedCount': (r['received_count'] as num?)?.toInt() ?? 0,
      'orderedCount': (r['ordered_count'] as num?)?.toInt() ?? 0,
      'pendingCount': (r['pending_count'] as num?)?.toInt() ?? 0,
    };
  }

  // Stock Transfers

  // ===================== PURCHASE RETURNS =====================
  Future<List<PurchaseReturn>> getPurchaseReturns() async {
    final rows = await db.query('purchase_returns', orderBy: 'id DESC');
    final List<PurchaseReturn> list = [];
    for (final r in rows) {
      final retId = r['id'] as int;
      final itemRows = await db.query('purchase_return_items',
          where: 'return_id = ?', whereArgs: [retId]);
      final items =
          itemRows.map((ir) => PurchaseReturnItem.fromMap(ir)).toList();
      list.add(PurchaseReturn.fromMap(r, items: items));
    }
    return list;
  }

  Future<String> generateNextPurchaseReturnRef() async {
    final res = await db
        .rawQuery('SELECT COALESCE(MAX(id), 0) as c FROM purchase_returns');
    final nextId = ((res.first['c'] as num?)?.toInt() ?? 0) + 1;
    return 'PR-${DateTime.now().year}-${nextId.toString().padLeft(4, '0')}';
  }

  Future<int> addPurchaseReturn(PurchaseReturn pr, {int locationId = 1}) async {
    requirePermission('purchase.return');
    if (pr.items.isEmpty) {
      throw ArgumentError('Purchase return must contain at least one item.');
    }
    for (final item in pr.items) {
      if (item.quantity <= 0 || item.unitPrice <= 0) {
        throw ArgumentError(
          'Purchase return item "${item.productName}" must have positive quantity and unit price.',
        );
      }
    }
    return await db.transaction((txn) async {
      await enforceFiscalLock(txn, pr.date);
      int targetLocId = locationId > 0 ? locationId : 1;
      Purchase? linkedPurchase;
      if (pr.purchaseId != null && pr.purchaseId! > 0) {
        final pRows = await txn.query(
          'purchases',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [pr.purchaseId],
          limit: 1,
        );
        if (pRows.isNotEmpty) {
          linkedPurchase = Purchase.fromMap(pRows.first);
          targetLocId = linkedPurchase.locationId > 0
              ? linkedPurchase.locationId
              : targetLocId;
        }
      }

      // Validate return quantities against both remaining purchased quantity and available on-hand stock
      if (linkedPurchase != null) {
        final purchasedByKey = <String, double>{};
        for (final pItem in linkedPurchase.getItems()) {
          final pid = await _resolvePurchaseProductId(txn, pItem);
          if (pid == null) continue;
          final vid = (pItem['variation_id'] as num?)?.toInt();
          final pQty = (pItem['quantity'] as num?)?.toDouble() ?? 0.0;
          final pBonus = (pItem['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
          final pMult = (pItem['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
          final basePurchased = (pQty + pBonus) * (pMult > 0 ? pMult : 1.0);
          final key = '$pid:${vid ?? 0}';
          purchasedByKey[key] = (purchasedByKey[key] ?? 0.0) + basePurchased;
        }
        final priorReturnedByKey = <String, double>{};
        final priorRows = await txn.rawQuery(
          'SELECT pri.product_id, pri.variation_id, '
          'COALESCE(SUM(pri.quantity * CASE WHEN COALESCE(pri.unit_multiplier, 1.0) > 0 THEN COALESCE(pri.unit_multiplier, 1.0) ELSE 1.0 END), 0.0) AS ret_qty '
          'FROM purchase_return_items pri '
          'JOIN purchase_returns prh ON pri.return_id = prh.id '
          'WHERE prh.purchase_id = ? '
          'GROUP BY pri.product_id, pri.variation_id',
          [pr.purchaseId],
        );
        for (final r in priorRows) {
          final pid = (r['product_id'] as num).toInt();
          final vid = (r['variation_id'] as num?)?.toInt();
          final key = '$pid:${vid ?? 0}';
          priorReturnedByKey[key] = (priorReturnedByKey[key] ?? 0.0) +
              ((r['ret_qty'] as num?)?.toDouble() ?? 0.0);
        }
        final reqByKey = <String, double>{};
        for (final item in pr.items) {
          final mult = item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
          final baseReq = item.quantity * mult;
          final key = '${item.productId}:${item.variationId ?? 0}';
          reqByKey[key] = (reqByKey[key] ?? 0.0) + baseReq;
          final purchased = purchasedByKey[key] ?? 0.0;
          final prior = priorReturnedByKey[key] ?? 0.0;
          final maxReturnable = (purchased - prior).clamp(0.0, double.infinity);
          if (purchased > 0 && reqByKey[key]! > maxReturnable + 0.0001) {
            throw StateError(
              'Cannot return ${reqByKey[key]!.toStringAsFixed(2)} of "${item.productName}": '
              'only ${maxReturnable.toStringAsFixed(2)} remaining returnable from purchase "${linkedPurchase.refNo}".',
            );
          }
        }
      }
      for (final item in pr.items) {
        final mult = item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
        final deductBaseQty = item.quantity * mult;
        final pRows = await txn.query('products',
            columns: ['stock_quantity', 'manage_stock'],
            where: 'id = ?',
            whereArgs: [item.productId],
            limit: 1);
        if (pRows.isNotEmpty &&
            ((pRows.first['manage_stock'] as int?) ?? 1) != 0) {
          final onHand =
              (pRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
          if (deductBaseQty > onHand + 0.0001) {
            throw StateError(
              'Cannot return ${deductBaseQty.toStringAsFixed(2)} of "${item.productName}": '
              'only ${onHand.toStringAsFixed(2)} currently in stock.',
            );
          }
          final locRows = await txn.query(
            'product_locations',
            columns: ['qty_available'],
            where: 'product_id = ? AND location_id = ?',
            whereArgs: [item.productId, targetLocId],
            limit: 1,
          );
          if (locRows.isNotEmpty) {
            final locQty =
                (locRows.first['qty_available'] as num?)?.toDouble() ?? 0.0;
            if (deductBaseQty > locQty + 0.0001) {
              throw StateError(
                'Cannot return ${deductBaseQty.toStringAsFixed(2)} of "${item.productName}": '
                'branch stock at this location is only ${locQty.toStringAsFixed(2)}.',
              );
            }
          }
          if (item.variationId != null) {
            final vRows = await txn.query(
              'variations',
              columns: ['stock_quantity'],
              where: 'id = ?',
              whereArgs: [item.variationId],
              limit: 1,
            );
            if (vRows.isNotEmpty) {
              final varQty =
                  (vRows.first['stock_quantity'] as num?)?.toDouble() ?? 0.0;
              if (deductBaseQty > varQty + 0.0001) {
                throw StateError(
                  'Cannot return ${deductBaseQty.toStringAsFixed(2)} of "${item.productName}": '
                  'variation stock is only ${varQty.toStringAsFixed(2)}.',
                );
              }
            }
          }
        }
      }

      final explicitMethod = pr.refundMethod.trim().toLowerCase();
      final resolvedMethod = explicitMethod.isNotEmpty
          ? explicitMethod
          : (pr.note.toLowerCase().contains('cash_refund')
              ? 'cash'
              : (pr.note.toLowerCase().contains('credit_note')
                  ? 'credit_note'
                  : 'credit_note'));

      final map = {
        if (pr.id != null) 'id': pr.id,
        'ref_no': pr.returnNo,
        'purchase_id': pr.purchaseId ?? 0,
        'purchase_ref': pr.purchaseRef,
        'supplier_id': pr.supplierId,
        'supplier_name': pr.supplierName,
        'total_amount': pr.totalAmount,
        'refund_amount': pr.refundAmount,
        'refund_method': resolvedMethod,
        'status': pr.status,
        'date': pr.date,
        'reason': pr.reason,
        'note': pr.note.isNotEmpty ? pr.note : pr.reason,
        'items_json': jsonEncode(pr.items.map((i) => i.toMap()).toList()),
      };
      final id = await txn.insert('purchase_returns', map);
      final useAvcoOnReturn = await _isAvcoEnabled(txn);
      final affectedProductIds = <int>{};
      for (final item in pr.items) {
        final itemMap = item.toMap();
        itemMap['return_id'] = id;
        await txn.insert('purchase_return_items', itemMap);

        final mult = item.unitMultiplier > 0 ? item.unitMultiplier : 1.0;
        final deductBaseQty = item.quantity * mult;
        affectedProductIds.add(item.productId);

        if (useAvcoOnReturn && deductBaseQty > 0 && item.unitPrice > 0) {
          await _revertAvcoContributionInTxn(
            txn,
            productId: item.productId,
            variationId: item.variationId,
            paidBaseQty: deductBaseQty,
            stockDelta: deductBaseQty,
            rawUnitCost: item.unitPrice,
            safeMult: mult,
          );
        }

        // Deduct returned quantity from branch location stock AND global/variation stock
        await adjustLocationStock(
          txn,
          productId: item.productId,
          locationId: targetLocId,
          delta: -deductBaseQty,
        );
        await adjustProductAndVariationStock(
          txn,
          productId: item.productId,
          variationId: item.variationId,
          delta: -deductBaseQty,
        );

        // Deduct returned quantity from in-stock purchase batches (matching batch_number & linked purchase first)
        if (deductBaseQty > 0) {
          double remToDeduct = deductBaseQty;
          final targetBatch = item.batchNumber.trim();
          final batchRows = await txn.rawQuery(
            "SELECT id, quantity FROM product_serials_batches "
            "WHERE product_id = ? AND location_id = ? AND status = 'in_stock' AND COALESCE(quantity, 0) > 0 "
            "ORDER BY "
            "CASE WHEN ? != '' AND LOWER(TRIM(COALESCE(batch_number, ''))) = LOWER(TRIM(?)) THEN 0 ELSE 1 END, "
            "CASE WHEN purchase_id = ? THEN 0 ELSE 1 END, id DESC",
            [
              item.productId,
              targetLocId,
              targetBatch,
              targetBatch,
              pr.purchaseId ?? -1,
            ],
          );
          for (final b in batchRows) {
            if (remToDeduct <= 0.0001) break;
            final bId = b['id'] as int;
            final bQty = (b['quantity'] as num?)?.toDouble() ?? 0.0;
            final take = bQty >= remToDeduct ? remToDeduct : bQty;
            final newQty = (bQty - take).clamp(0.0, double.infinity);
            await txn.update(
              'product_serials_batches',
              {
                'quantity': newQty,
                if (newQty <= 0.0001) 'status': 'returned',
              },
              where: 'id = ?',
              whereArgs: [bId],
            );
            remToDeduct -= take;
          }
        }
      }

      // Reduce supplier payable on credit_note / debit_note / credit / balance_adjustment;
      // otherwise credit Payment Account ledger (never Cash Register)
      if (pr.supplierId != null &&
          pr.refundAmount > 0 &&
          (resolvedMethod == 'credit_note' ||
              resolvedMethod == 'debit_note' ||
              resolvedMethod == 'credit' ||
              resolvedMethod == 'balance_adjustment')) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance - ? WHERE id = ?',
          [pr.refundAmount, pr.supplierId],
        );
      } else if (pr.refundAmount > 0) {
        final isCheque = resolvedMethod == 'cheque';
        final defaultAccId = await resolveLocationDefaultAccountId(
          txn,
          locationId: targetLocId,
          paymentMethod: resolvedMethod,
        );
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: resolvedMethod,
          delta: pr.refundAmount,
          preferredAccountId: defaultAccId,
        );
        final acctId = acc.$1;
        final acctName = acc.$2;
        final nowStr = DateTime.now().toIso8601String();
        final opDate = pr.date.isNotEmpty ? pr.date : nowStr;
        final returnNote = pr.note.isNotEmpty
            ? pr.note
            : 'Vendor refund for Purchase Return ${pr.returnNo}';
        final ptId = await txn.insert('payment_transactions', {
          'transaction_type': 'purchase_return',
          'parent_id': id,
          'contact_id': pr.supplierId,
          'contact_name': pr.supplierName,
          'payment_method': resolvedMethod,
          'amount': pr.refundAmount,
          'account_id': acctId,
          'account_name': acctName,
          'transaction_date': opDate,
          'ref_no': pr.returnNo,
          'note': returnNote,
          if (isCheque) 'cheque_status': 'pending',
          'created_by': 'System',
          'created_at': nowStr,
        });
        if (resolvedMethod == 'cash') {
          final openRegRows = await txn.query(
            'cash_registers',
            columns: ['id'],
            where: "status = 'open'",
            orderBy: 'id DESC',
            limit: 1,
          );
          if (openRegRows.isNotEmpty) {
            final regId = openRegRows.first['id'] as int;
            await txn.rawUpdate(
              'UPDATE cash_registers SET total_cash_in = COALESCE(total_cash_in, 0.0) + ? WHERE id = ?',
              [pr.refundAmount, regId],
            );
            await txn.insert('cash_register_movements', {
              'cash_register_id': regId,
              'type': 'cash_in',
              'amount': pr.refundAmount,
              'reason': returnNote,
              'created_by': 'System',
              'created_at': nowStr,
            });
          }
        }
        if (!isCheque && acctId != null && acctId > 0) {
          await recordAccountTransactionInTxn(
            txn,
            accountId: acctId,
            type: 'credit',
            subType: 'purchase_return',
            amount: pr.refundAmount,
            refNo: pr.returnNo,
            operationDate: opDate,
            note: returnNote,
            transactionId: id,
            transactionPaymentId: ptId,
            createdBy: 'System',
          );
        }
      }
      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase_return',
        entityId: id.toString(),
        action: 'create',
        payload: {
          'return': {...map, 'id': id}
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);
      return id;
    }).then((returnId) {
      notifySyncAndRealtime(
        stockChanged: true,
        source: 'purchase_return',
        extra: {'returnId': returnId},
      );
      return returnId;
    });
  }

  // ==================== STEP 6.2: PURCHASE ORDERS WORKFLOW ====================

  Future<String> generateNextPurchaseOrderRef() async {
    final rows = await db.rawQuery('SELECT MAX(id) as max_id FROM purchases');
    final maxId = (rows.first['max_id'] as int?) ?? 100;
    return 'PO-ORD-${maxId + 1}';
  }

  Future<Map<String, dynamic>> getPendingPurchaseOrdersSummary(
      {int limit = 5}) async {
    final rows = await db.query(
      'purchases',
      where:
          "deleted_at IS NULL AND is_purchase_order = 1 AND status != 'received'",
      orderBy: 'id DESC',
    );
    final orders = rows.map((e) => Purchase.fromMap(e)).toList();
    final totalAmt = orders.fold<double>(0.0, (s, o) => s + o.totalAmount);
    return {
      'count': orders.length,
      'totalAmount': totalAmt,
      'orders': orders.take(limit).toList(),
    };
  }

  /// Receives partial or full line-item quantities for a Purchase Order, creating a
  /// linked GRN Purchase record, incrementing product/variation stock, updating supplier
  /// balance, and transitioning PO status across `ordered` -> `partial` -> `received`.
  Future<int> receivePurchaseOrderItems({
    required int poId,
    Map<int, double>? receiveQtyByLineIndex,
    String supplierInvoiceRef = '',
    double paidNow = 0.0,
    String paymentMethod = 'cash',
    int? paymentAccountId,
    String note = '',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
  }) async {
    requirePermission('purchase.edit', anyOf: const ['purchase.create']);
    final grnPurchaseId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, DateTime.now().toIso8601String());
      final rows = await txn.query(
        'purchases',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [poId],
        limit: 1,
      );
      if (rows.isEmpty) throw Exception('Purchase Order #$poId not found');
      final po = Purchase.fromMap(rows.first);
      if (po.status == 'received') {
        throw Exception(
            'Purchase Order ${po.refNo} is already fully received.');
      }

      final poItems = po.getItems();
      if (poItems.isEmpty) {
        throw Exception('Purchase Order ${po.refNo} has no items.');
      }

      final grnItems = <Map<String, dynamic>>[];
      double grnGoodsSubtotal = 0.0;
      double poTotalGoodsSubtotal = 0.0;
      for (final l in poItems) {
        final oq = (l['quantity'] as num?)?.toDouble() ?? 0.0;
        final uc = (l['purchase_price'] as num?)?.toDouble() ??
            (l['unit_cost'] as num?)?.toDouble() ??
            0.0;
        poTotalGoodsSubtotal += uc * oq;
      }

      final poLocId = po.locationId > 0 ? po.locationId : 1;
      final affectedProductIds = <int>{};
      final useAvco = await _isAvcoEnabled(txn);
      final grnBatchEntries = <Map<String, dynamic>>[];

      for (int i = 0; i < poItems.length; i++) {
        final line = poItems[i];
        final orderedQty = (line['quantity'] as num?)?.toDouble() ?? 0.0;
        final alreadyReceived =
            (line['received_quantity'] as num?)?.toDouble() ?? 0.0;
        final remaining =
            (orderedQty - alreadyReceived).clamp(0.0, double.infinity);
        if (remaining <= 0) continue;

        final req = receiveQtyByLineIndex != null
            ? (receiveQtyByLineIndex[i] ?? 0.0)
            : remaining;
        final recvQty = req.clamp(0.0, remaining).toDouble();
        if (recvQty <= 0) continue;

        final unitCost = (line['purchase_price'] as num?)?.toDouble() ??
            (line['unit_cost'] as num?)?.toDouble() ??
            0.0;
        final sellingPrice = (line['selling_price'] as num?)?.toDouble();
        final unitMult = (line['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
        final safeMult = unitMult > 0 ? unitMult : 1.0;
        final poBonus = (line['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
        final proratedBonus =
            orderedQty > 0 ? poBonus * (recvQty / orderedQty) : 0.0;
        final paidBaseQty = recvQty * safeMult;
        final stockDelta = (recvQty + proratedBonus) * safeMult;

        final subtotal = double.parse((unitCost * recvQty).toStringAsFixed(2));
        grnGoodsSubtotal += subtotal;

        line['received_quantity'] = alreadyReceived + recvQty;
        grnItems.add({
          ...line,
          'quantity': recvQty,
          'bonus_quantity': proratedBonus,
          'unit_multiplier': safeMult,
          'subtotal': subtotal,
        });

        final productId = await _resolvePurchaseProductId(txn, line);
        final variationId = line['variation_id'] as int?;
        final rawBaseCost = unitCost > 0
            ? double.parse((unitCost / safeMult).toStringAsFixed(4))
            : null;
        if (productId != null) {
          affectedProductIds.add(productId);
          final resolvedCost = await _computeIncomingUnitCost(
            txn,
            productId: productId,
            variationId: variationId,
            paidBaseQty: paidBaseQty,
            totalAddedBaseQty: stockDelta,
            baseUnitCost: rawBaseCost,
            useWeightedAverageCost: useAvco,
          );
          if (variationId != null && resolvedCost != null && resolvedCost > 0) {
            await txn.rawUpdate(
              'UPDATE variations SET purchase_price = ? WHERE id = ?',
              [resolvedCost, variationId],
            );
          } else if (resolvedCost != null && resolvedCost > 0) {
            await txn.rawUpdate(
              'UPDATE products SET purchase_price = ? WHERE id = ?',
              [resolvedCost, productId],
            );
          }
          if (sellingPrice != null && sellingPrice > 0) {
            if (variationId != null) {
              await txn.rawUpdate(
                'UPDATE variations SET selling_price = ? WHERE id = ?',
                [sellingPrice, variationId],
              );
            } else {
              await txn.rawUpdate(
                'UPDATE products SET selling_price = ? WHERE id = ?',
                [sellingPrice, productId],
              );
            }
          }
          await adjustLocationStock(
            txn,
            productId: productId,
            locationId: poLocId,
            delta: stockDelta,
          );
          await adjustProductAndVariationStock(
            txn,
            productId: productId,
            variationId: variationId,
            delta: stockDelta,
          );
          final batchNo =
              (line['batch_number'] ?? line['lot_number'])?.toString().trim();
          final dilutedBatchCost = (unitCost > 0 && stockDelta > 0)
              ? double.parse(
                  ((recvQty * unitCost) / stockDelta).toStringAsFixed(4))
              : (resolvedCost ?? rawBaseCost ?? 0.0);
          if (batchNo != null && batchNo.isNotEmpty) {
            grnBatchEntries.add({
              'product_id': productId,
              'product_name': line['product_name']?.toString() ?? 'Product',
              'sku': line['sku']?.toString() ?? '',
              'batch_number': batchNo,
              'manufacturing_date':
                  line['manufacturing_date']?.toString().trim() ?? '',
              'expiry_date': (line['expiry_date'] ?? line['exp_date'])
                      ?.toString()
                      .trim() ??
                  '',
              'warranty_months':
                  (line['warranty_months'] as num?)?.toInt() ?? 0,
              'purchase_price': dilutedBatchCost,
              'selling_price': sellingPrice ?? 0.0,
              'quantity': stockDelta,
            });
          }
        }
      }

      if (grnItems.isEmpty) {
        throw Exception('No remaining item quantity selected to receive.');
      }

      // Prorate PO-level discounts, taxes, shipping, and additional expenses across GRNs
      final ratio = poTotalGoodsSubtotal > 0
          ? (grnGoodsSubtotal / poTotalGoodsSubtotal).clamp(0.0, 1.0)
          : 1.0;
      final proratedDisc =
          double.parse((po.discountAmount * ratio).toStringAsFixed(2));
      final netAfterDisc =
          (grnGoodsSubtotal - proratedDisc).clamp(0.0, double.infinity);
      final proratedTax = po.taxRate > 0
          ? double.parse(
              (netAfterDisc * (po.taxRate / 100.0)).toStringAsFixed(2))
          : double.parse((po.taxAmount * ratio).toStringAsFixed(2));
      final proratedShipping =
          double.parse((po.shippingCharges * ratio).toStringAsFixed(2));
      final proratedAddExp =
          double.parse((po.additionalExpenses * ratio).toStringAsFixed(2));
      final grnTotal = double.parse(
        (netAfterDisc + proratedTax + proratedShipping + proratedAddExp)
            .toStringAsFixed(2),
      );

      final allReceived = poItems.every((line) {
        final orderedQty = (line['quantity'] as num?)?.toDouble() ?? 0.0;
        final recvQty = (line['received_quantity'] as num?)?.toDouble() ?? 0.0;
        return recvQty >= orderedQty - 0.0001;
      });
      final newPoStatus = allReceived ? 'received' : 'partial';

      await txn.update(
        'purchases',
        {
          'status': newPoStatus,
          'items_json': jsonEncode(poItems),
        },
        where: 'id = ?',
        whereArgs: [poId],
      );

      final maxRows =
          await txn.rawQuery('SELECT MAX(id) as max_id FROM purchases');
      final maxId = (maxRows.first['max_id'] as int?) ?? 100;
      final nowStr = DateTime.now().toIso8601String();
      final effectiveRef = supplierInvoiceRef.trim().isNotEmpty
          ? supplierInvoiceRef.trim()
          : 'GRN-${maxId + 1}';

      final clampedPaid = paidNow.clamp(0.0, grnTotal);
      final payStatus = clampedPaid >= grnTotal
          ? 'paid'
          : (clampedPaid > 0 ? 'partial' : 'due');

      final grnPurchase = Purchase(
        refNo: effectiveRef,
        supplierId: po.supplierId,
        supplierName: po.supplierName,
        locationId: po.locationId,
        locationName: po.locationName,
        totalAmount: grnTotal,
        paidAmount: clampedPaid,
        status: 'received',
        paymentStatus: payStatus,
        createdAt: nowStr,
        note: note.trim().isNotEmpty
            ? note.trim()
            : 'Goods received against PO ${po.refNo}',
        itemsJson: jsonEncode(grnItems),
        discountAmount: proratedDisc,
        discountType: 'fixed',
        taxAmount: proratedTax,
        taxRate: po.taxRate,
        shippingCharges: proratedShipping,
        additionalExpenses: proratedAddExp,
        paymentMethod: paymentMethod,
        paymentAccountId: paymentAccountId,
        purchaseDate: nowStr,
        isPurchaseOrder: false,
        convertedFromPoId: poId,
      );

      final grnId = await txn.insert('purchases', grnPurchase.toMap());

      for (final b in grnBatchEntries) {
        await txn.insert('product_serials_batches', {
          ...b,
          'status': 'in_stock',
          'purchase_id': grnId,
          'location_id': poLocId,
          'notes': 'Recorded via GRN $effectiveRef (PO ${po.refNo})',
          'created_at': nowStr,
        });
      }

      final dueAmt = (grnTotal - clampedPaid).clamp(0.0, double.infinity);
      if (po.supplierId != null && dueAmt > 0) {
        await txn.rawUpdate(
          'UPDATE contacts SET balance = balance + ? WHERE id = ?',
          [dueAmt, po.supplierId],
        );
      }

      if (clampedPaid > 0) {
        await _recordPurchasePaymentInTxn(
          txn,
          purchaseId: grnId,
          locationId: poLocId,
          supplierId: po.supplierId,
          supplierName: po.supplierName,
          amount: clampedPaid,
          paymentMethod: paymentMethod,
          preferredAccountId: paymentAccountId,
          refNo: effectiveRef,
          transactionDate: nowStr,
          note: 'GRN payment for PO ${po.refNo}',
          createdBy: 'System',
          chequeNumber: chequeNumber,
          bankName: bankName,
          chequeDueDate: chequeDueDate,
        );
      }

      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase',
        entityId: grnId.toString(),
        action: 'create',
        payload: {
          'purchase': grnPurchase.toMap()..['id'] = grnId,
          'items': grnItems,
        },
      );
      await queueSyncItemInTxn(
        txn,
        entityType: 'purchase',
        entityId: poId.toString(),
        action: 'update_status',
        payload: {
          'id': poId,
          'ref_no': po.refNo,
          'status': newPoStatus,
          'purchase': po.toMap()
            ..['id'] = poId
            ..['status'] = newPoStatus,
        },
      );
      await queueProductSnapshotsInTxn(txn, affectedProductIds);

      await recordActivity(
        action: 'received',
        entityType: 'purchase_order',
        entityId: poId,
        newValues: {
          'grn_ref': effectiveRef,
          'grn_id': grnId,
          'po_status': newPoStatus,
          'total_amount': grnTotal,
        },
        txn: txn,
      );

      return grnId;
    });

    notifySyncAndRealtime(
      stockChanged: true,
      source: 'po_receive',
      extra: {'poId': poId, 'grnId': grnPurchaseId},
    );
    return grnPurchaseId;
  }
}
