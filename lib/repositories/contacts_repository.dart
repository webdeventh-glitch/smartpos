import '../models/models.dart';
import '../services/app_logger.dart';
import 'base_repository.dart';

abstract class IContactsRepository {
  Future<List<Contact>> getContacts({String? type, String? search});
  Future<PagedResult<Contact>> getContactsPaged({
    String? type,
    String? search,
    String balanceFilter = 'all',
    int page = 1,
    int pageSize = 25,
    String? cursorName,
    int? cursorId,
    bool includeTotalCount = true,
  });
  Future<Contact?> getContactById(int id);
  Future<int> addContact(Contact contact);
  Future<int> updateContact(Contact contact);
  Future<int> deleteContact(int id);
  Future<void> updateContactBalance(int contactId, double delta);
  Future<bool> isWalkInCustomer(int? contactId);
  Future<int> addContactPayment(ContactPayment payment);
  Future<List<ContactPayment>> getContactPayments(int contactId);
  Future<List<PaymentTransaction>> getPaymentTransactionsForContact(
      int contactId);
  Future<List<CustomerGroup>> getCustomerGroups();
  Future<CustomerGroup?> getCustomerGroupById(int id);
  Future<int> addCustomerGroup(CustomerGroup group);
  Future<int> updateCustomerGroup(CustomerGroup group);
  Future<int> deleteCustomerGroup(int id);
  Future<void> assignCustomerToGroup(int contactId, int? groupId);
}

/// Manages customers, suppliers, customer groups, khata balances, loyalty points, contact payments, and split payment transactions.
class ContactsRepository extends BaseRepository implements IContactsRepository {
  const ContactsRepository([super.dbService]);

  // Contacts
  @override
  Future<List<Contact>> getContacts({String? type, String? search}) async {
    final List<String> conditions = ['c.deleted_at IS NULL'];
    final List<dynamic> whereArgs = [];

    if (type != null) {
      conditions.add('c.type = ?');
      whereArgs.add(type);
    }
    if (search != null && search.isNotEmpty) {
      conditions.add('(c.name LIKE ? OR c.phone LIKE ?)');
      whereArgs.addAll(['%$search%', '%$search%']);
    }

    final whereClause =
        conditions.isNotEmpty ? 'WHERE ${conditions.join(' AND ')}' : '';
    final rows = await db.rawQuery('''
      SELECT c.*, cg.name AS customer_group_name
      FROM contacts c
      LEFT JOIN customer_groups cg ON cg.id = c.customer_group_id
      $whereClause
      ORDER BY c.name ASC
    ''', whereArgs);
    return rows.map((e) => Contact.fromMap(e)).toList();
  }

  @override
  Future<PagedResult<Contact>> getContactsPaged({
    String? type,
    String? search,
    String balanceFilter = 'all',
    int page = 1,
    int pageSize = 25,
    String? cursorName,
    int? cursorId,
    bool includeTotalCount = true,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize < 1 ? 25 : pageSize;
    final baseConditions = <String>['c.deleted_at IS NULL'];
    final baseArgs = <dynamic>[];

    if (type != null && type.isNotEmpty) {
      baseConditions.add('c.type = ?');
      baseArgs.add(type);
    }
    if (balanceFilter == 'defaulters') {
      baseConditions.add('c.balance > 0');
    } else if (balanceFilter == 'over_limit') {
      baseConditions.add('(c.credit_limit > 0 AND c.balance > c.credit_limit)');
    } else if (balanceFilter == 'clear') {
      baseConditions.add('c.balance <= 0');
    }
    final cleanSearch = search?.trim() ?? '';
    if (cleanSearch.isNotEmpty) {
      final q = '%$cleanSearch%';
      baseConditions.add('(c.name LIKE ? OR c.phone LIKE ?)');
      baseArgs.addAll([q, q]);
    }

    final queryConditions = List<String>.from(baseConditions);
    final queryArgs = List<dynamic>.from(baseArgs);
    final useCursor = cursorName != null && cursorId != null;
    if (useCursor) {
      queryConditions.add(
        '(c.name COLLATE NOCASE > ? COLLATE NOCASE OR (c.name COLLATE NOCASE = ? COLLATE NOCASE AND c.id > ?))',
      );
      queryArgs.addAll([cursorName, cursorName, cursorId]);
    }

    final whereClause = queryConditions.isNotEmpty
        ? 'WHERE ${queryConditions.join(' AND ')}'
        : '';
    final limitOffset = useCursor
        ? 'LIMIT ${safePageSize + 1}'
        : 'LIMIT ${safePageSize + 1} OFFSET ${(safePage - 1) * safePageSize}';

    final rows = await db.rawQuery('''
      SELECT c.*, cg.name AS customer_group_name
      FROM contacts c
      LEFT JOIN customer_groups cg ON cg.id = c.customer_group_id
      $whereClause
      ORDER BY c.name COLLATE NOCASE ASC, c.id ASC
      $limitOffset
    ''', queryArgs);

    final hasMore = rows.length > safePageSize;
    final items = rows.take(safePageSize).map(Contact.fromMap).toList();

    int totalCount = 0;
    if (includeTotalCount) {
      final baseWhere = baseConditions.isNotEmpty
          ? 'WHERE ${baseConditions.join(' AND ')}'
          : '';
      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS total FROM contacts c $baseWhere',
        baseArgs,
      );
      totalCount = (countRows.first['total'] as int?) ?? 0;
    }

    return PagedResult<Contact>(
      items: items,
      totalCount: totalCount,
      currentPage: safePage,
      pageSize: safePageSize,
      nextCursorId: items.isNotEmpty ? items.last.id : cursorId,
      nextCursorSortValue: items.isNotEmpty ? items.last.name : cursorName,
      hasMore: hasMore,
    );
  }

  /// Computes contact summary totals for a contact type (`customer` or `supplier`).
  Future<Map<String, num>> getContactSummaryStats(
      {required String type}) async {
    final rows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total_count,
        COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0.0) AS total_receivable,
        COALESCE(SUM(CASE WHEN balance > 0 THEN 1 ELSE 0 END), 0) AS active_dues_count,
        COALESCE(SUM(CASE WHEN credit_limit > 0 AND balance > credit_limit THEN 1 ELSE 0 END), 0) AS over_limit_count,
        COALESCE(SUM(CASE WHEN balance <= 0 THEN 1 ELSE 0 END), 0) AS clear_count
      FROM contacts
      WHERE deleted_at IS NULL AND type = ?
    ''', [type]);
    final r = rows.first;
    return {
      'totalCount': (r['total_count'] as num?)?.toInt() ?? 0,
      'totalReceivable': (r['total_receivable'] as num?)?.toDouble() ?? 0.0,
      'activeDuesCount': (r['active_dues_count'] as num?)?.toInt() ?? 0,
      'overLimitCount': (r['over_limit_count'] as num?)?.toInt() ?? 0,
      'clearCount': (r['clear_count'] as num?)?.toInt() ?? 0,
    };
  }

  @override
  Future<int> deleteContact(int id, {String? reason}) async {
    final existing = await getContactById(id);
    if (existing == null) return 0;
    if (existing.type == 'supplier') {
      requirePermission('supplier.manage');
    } else {
      requirePermission('customer.manage');
    }
    if (existing.isDefaultWalkIn) {
      throw StateError('Cannot delete the default Walk-in Customer account.');
    }
    if (existing.balance.abs() > 0.009) {
      throw StateError(
        'Cannot delete ${existing.type} "${existing.name}" because they have an unsettled Khata balance (${existing.balance.toStringAsFixed(2)}). '
        'Settle the balance to 0 before deleting.',
      );
    }
    final saleRes = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sales WHERE deleted_at IS NULL AND customer_id = ?',
      [id],
    );
    final saleCount = (saleRes.first['cnt'] as num?)?.toInt() ?? 0;
    if (saleCount > 0) {
      throw StateError(
        'Cannot delete ${existing.type} "${existing.name}" because $saleCount linked Sale invoice(s) exist.',
      );
    }
    final purRes = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM purchases WHERE deleted_at IS NULL AND supplier_id = ?',
      [id],
    );
    final purCount = (purRes.first['cnt'] as num?)?.toInt() ?? 0;
    if (purCount > 0) {
      throw StateError(
        'Cannot delete ${existing.type} "${existing.name}" because $purCount linked Purchase invoice(s) exist.',
      );
    }

    final count = await softDeleteRow(db, 'contacts', id, reason: reason);
    if (count > 0) {
      await recordActivity(
        action: 'deleted',
        entityType: 'contact',
        entityId: id,
        oldValues: {
          'name': existing.name,
          'type': existing.type,
          'phone': existing.phone,
        },
      );
    }
    return count;
  }

  @override
  Future<int> addContact(Contact contact) async {
    if (contact.type == 'supplier') {
      requirePermission('supplier.manage');
    } else {
      requirePermission('customer.manage', anyOf: const ['pos.access']);
    }
    final effectiveBalance =
        (contact.balance == 0.0 && contact.openingBalance != 0.0)
            ? contact.openingBalance
            : contact.balance;
    final map = contact.toMap()
      ..['balance'] = effectiveBalance
      ..['opening_balance'] = contact.openingBalance
      ..['opening_balance_date'] = contact.openingBalanceDate ??
          (contact.openingBalance != 0.0
              ? DateTime.now().toIso8601String()
              : null);

    final id = await db.insert('contacts', map);
    final cMap = Map<String, dynamic>.from(map)..['id'] = id;
    await dbService.queueSyncItem(
      entityType: 'contact',
      entityId: id.toString(),
      action: 'create',
      payload: cMap,
    );
    await recordActivity(
      action: 'created',
      entityType: 'contact',
      entityId: id,
      newValues: {
        'name': contact.name,
        'type': contact.type,
        'phone': contact.phone,
        'opening_balance': contact.openingBalance,
        if (contact.customerGroupId != null)
          'customer_group_id': contact.customerGroupId,
      },
    );
    dbService.triggerAsyncMySqlSync();
    return id;
  }

  @override
  Future<int> updateContact(Contact contact) async {
    if (contact.type == 'supplier') {
      requirePermission('supplier.manage');
    } else {
      requirePermission('customer.manage');
    }
    final existing =
        contact.id != null ? await getContactById(contact.id!) : null;
    final res = await db.update('contacts', contact.toMap(),
        where: 'id = ?', whereArgs: [contact.id]);
    await dbService.queueSyncItem(
      entityType: 'contact',
      entityId: (contact.id ?? 0).toString(),
      action: 'update',
      payload: contact.toMap(),
    );
    await recordActivity(
      action: 'updated',
      entityType: 'contact',
      entityId: contact.id,
      oldValues: existing == null
          ? null
          : {
              'name': existing.name,
              'type': existing.type,
              'phone': existing.phone,
              'customer_group_id': existing.customerGroupId,
            },
      newValues: {
        'name': contact.name,
        'type': contact.type,
        'phone': contact.phone,
        'customer_group_id': contact.customerGroupId,
      },
    );
    dbService.triggerAsyncMySqlSync();
    return res;
  }

  @override
  Future<Contact?> getContactById(int id) async {
    final rows = await db.rawQuery('''
      SELECT c.*, cg.name AS customer_group_name
      FROM contacts c
      LEFT JOIN customer_groups cg ON cg.id = c.customer_group_id
      WHERE c.id = ? AND c.deleted_at IS NULL
      LIMIT 1
    ''', [id]);
    if (rows.isNotEmpty) return Contact.fromMap(rows.first);
    return null;
  }

  /// Direct customer or supplier ledger payment recording
  Future<void> recordContactPayment({
    required int contactId,
    required double amount,
    required String paymentMethod,
    String transactionType = 'customer_payment',
    String accountName = 'Cash Register',
    String refNo = '',
    String note = '',
    String createdBy = 'Cashier',
    String chequeNumber = '',
    String bankName = '',
    String chequeDueDate = '',
    String documentPath = '',
  }) async {
    requirePermission('contact.khata_payment');
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }
    final nowStr = DateTime.now().toIso8601String();
    await db.transaction((txn) async {
      await enforceFiscalLock(txn, nowStr);
      final rows = await txn.query('contacts',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [contactId],
          limit: 1);
      if (rows.isEmpty) throw Exception('Contact #$contactId not found');
      final contact = Contact.fromMap(rows.first);

      final methodKey = paymentMethod.toLowerCase();
      final isCheque = methodKey == 'cheque';
      final isReceive = transactionType == 'customer_payment' ||
          transactionType == 'supplier_refund' ||
          transactionType == 'contact_payment';
      final isSupplier = contact.type.toLowerCase() == 'supplier';
      // Customer: receive reduces AR (-amt), pay/refund reduces credit (+amt).
      // Supplier: pay reduces AP (-amt), receive/refund reduces prepayment (+amt).
      final contactBalanceDelta = isSupplier
          ? (isReceive ? amount : -amount)
          : (isReceive ? -amount : amount);
      await txn.rawUpdate(
        'UPDATE contacts SET balance = balance + ? WHERE id = ?',
        [contactBalanceDelta, contactId],
      );

      final actualRef = refNo.isNotEmpty
          ? refNo
          : 'REC-${DateTime.now().millisecondsSinceEpoch}';
      final actualNote = note.isNotEmpty
          ? note
          : 'Direct ledger settlement for ${contact.name}';

      int? resolvedAccountId;
      String resolvedAccountName = accountName;
      if (methodKey == 'cash') {
        final delta = isReceive ? amount : -amount;
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_sales_cash = total_sales_cash + ? WHERE status = 'open'",
          [delta],
        );
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: 'cash',
          delta: delta,
          accountNameHint: accountName,
        );
        resolvedAccountId = acc.$1;
        resolvedAccountName = acc.$2;
      } else {
        List<Map<String, Object?>> bankRows = const [];
        if (accountName.trim().isNotEmpty &&
            accountName.trim().toLowerCase() != 'cash register') {
          bankRows = await txn.query(
            'payment_accounts',
            columns: ['id', 'name'],
            where: 'LOWER(name) = ?',
            whereArgs: [accountName.trim().toLowerCase()],
            limit: 1,
          );
        }
        if (bankRows.isEmpty) {
          bankRows = await txn.query(
            'payment_accounts',
            columns: ['id', 'name'],
            where: "LOWER(account_type) != 'cash'",
            orderBy: 'id ASC',
            limit: 1,
          );
        }
        if (bankRows.isNotEmpty) {
          resolvedAccountId = bankRows.first['id'] as int?;
          final dbName = (bankRows.first['name'] as String?)?.trim() ?? '';
          if (dbName.isNotEmpty) resolvedAccountName = dbName;
          if (!isCheque && resolvedAccountId != null) {
            final delta = isReceive ? amount : -amount;
            if (delta < 0) {
              await assertSufficientAccountBalance(
                txn,
                accountId: resolvedAccountId,
                accountName: resolvedAccountName,
                requiredAmount: amount,
              );
            }
            await txn.rawUpdate(
              'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
              [delta, resolvedAccountId],
            );
          }
        }
      }

      final paymentId = await txn.insert('contact_payments', {
        'contact_id': contactId,
        'contact_name': contact.name,
        'payment_type': isReceive ? 'receive' : 'pay',
        'amount': amount,
        'payment_method': paymentMethod,
        'date': nowStr,
        'ref_no': actualRef,
        'note': actualNote,
        'cheque_number': chequeNumber,
        'bank_name': bankName,
        'cheque_due_date': chequeDueDate,
        'cheque_status': isCheque ? 'pending' : '',
        if (documentPath.isNotEmpty) 'document_path': documentPath,
      });

      final ptId = await txn.insert('payment_transactions', {
        'transaction_type': transactionType,
        'parent_id': paymentId,
        'contact_id': contactId,
        'contact_name': contact.name,
        'payment_method': paymentMethod,
        'amount': amount,
        if (resolvedAccountId != null) 'account_id': resolvedAccountId,
        'account_name': resolvedAccountName,
        'transaction_date': nowStr,
        'ref_no': actualRef,
        'note': actualNote,
        'created_by': createdBy,
        'created_at': nowStr,
        'cheque_number': chequeNumber,
        'bank_name': bankName,
        'cheque_due_date': chequeDueDate,
        'cheque_status': isCheque ? 'pending' : '',
        'document_path': documentPath,
      });
      if (!isCheque && resolvedAccountId != null && resolvedAccountId > 0) {
        await recordAccountTransactionInTxn(
          txn,
          accountId: resolvedAccountId,
          type: isReceive ? 'credit' : 'debit',
          subType: transactionType,
          amount: amount,
          refNo: actualRef,
          operationDate: nowStr,
          note: actualNote,
          transactionId: paymentId,
          transactionPaymentId: ptId,
          createdBy: createdBy,
        );
      }
    });
    dbService.invalidateReportCache();
  }

  // Contact Payments & Due Collections
  Future<String> generateNextPaymentRef() async {
    final rows =
        await db.rawQuery('SELECT MAX(id) as max_id FROM contact_payments');
    final maxId = (rows.first['max_id'] as int?) ?? 0;
    return 'PAY-${DateTime.now().year}-${(maxId + 1).toString().padLeft(4, '0')}';
  }

  @override
  Future<int> addContactPayment(ContactPayment payment) async {
    requirePermission('contact.khata_payment');
    if (!payment.amount.isFinite || payment.amount <= 0) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }
    final resId = await db.transaction((txn) async {
      final effectiveDate = payment.date.isNotEmpty
          ? payment.date
          : DateTime.now().toIso8601String();
      await enforceFiscalLock(txn, effectiveDate);
      final cRows = await txn.query('contacts',
          columns: ['type'],
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [payment.contactId],
          limit: 1);
      if (cRows.isEmpty) {
        throw StateError('Contact #${payment.contactId} not found.');
      }
      final cType =
          (cRows.first['type'] as String? ?? 'customer').toLowerCase();
      final isReceive = payment.paymentType == 'receive';
      final isSupplier = cType == 'supplier';
      final contactBalanceDelta = isSupplier
          ? (isReceive ? payment.amount : -payment.amount)
          : (isReceive ? -payment.amount : payment.amount);

      final paymentId = await txn.insert('contact_payments', payment.toMap());

      await txn.rawUpdate(
        'UPDATE contacts SET balance = balance + ? WHERE id = ?',
        [contactBalanceDelta, payment.contactId],
      );

      final methodKey = payment.paymentMethod.toLowerCase();
      final isCheque = methodKey == 'cheque';
      int? resolvedAccountId;
      String resolvedAccountName =
          (methodKey == 'cash') ? 'Cash Register' : 'Main Bank Account';

      if (methodKey == 'cash') {
        final delta = isReceive ? payment.amount : -payment.amount;
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_sales_cash = total_sales_cash + ? WHERE status = 'open'",
          [delta],
        );
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: 'cash',
          delta: delta,
        );
        resolvedAccountId = acc.$1;
        resolvedAccountName = acc.$2;
      } else if (!isCheque) {
        final delta = isReceive ? payment.amount : -payment.amount;
        final acc = await adjustPaymentAccountBalance(
          txn,
          paymentMethod: payment.paymentMethod,
          delta: delta,
          accountNameHint: payment.bankName,
        );
        resolvedAccountId = acc.$1;
        resolvedAccountName = acc.$2;
      } else {
        final bankRows = await txn.query(
          'payment_accounts',
          columns: ['id', 'name'],
          where: "LOWER(account_type) != 'cash'",
          orderBy: 'id ASC',
          limit: 1,
        );
        if (bankRows.isNotEmpty) {
          resolvedAccountId = bankRows.first['id'] as int?;
          final dbName = (bankRows.first['name'] as String?)?.trim() ?? '';
          if (dbName.isNotEmpty) resolvedAccountName = dbName;
        }
      }

      final repName = payment.representativeName.trim();
      final repTag = repName.isEmpty
          ? ''
          : (isReceive ? 'Received from: $repName' : 'Paid to: $repName');
      final txnNote = [
        if (repTag.isNotEmpty) repTag,
        if (payment.note.trim().isNotEmpty) payment.note.trim(),
      ].join(' • ');

      // Record in payment_transactions table for unified ledger history
      final nowStr = DateTime.now().toIso8601String();
      final opDate = payment.date.isNotEmpty ? payment.date : nowStr;
      final txnType = isSupplier
          ? (isReceive ? 'supplier_refund' : 'supplier_payment')
          : (isReceive ? 'customer_payment' : 'customer_refund');
      final ptId = await txn.insert('payment_transactions', {
        'transaction_type': txnType,
        'parent_id': paymentId,
        'contact_id': payment.contactId,
        'contact_name': payment.contactName,
        'payment_method': payment.paymentMethod,
        'amount': payment.amount,
        if (resolvedAccountId != null) 'account_id': resolvedAccountId,
        'account_name': resolvedAccountName,
        'transaction_date': opDate,
        'ref_no': payment.refNo,
        'note': txnNote,
        'created_by': 'Cashier',
        'created_at': nowStr,
        'cheque_number': payment.chequeNumber,
        'bank_name': payment.bankName,
        'cheque_due_date': payment.chequeDueDate,
        'cheque_status': isCheque
            ? (payment.chequeStatus.isNotEmpty
                ? payment.chequeStatus
                : 'pending')
            : '',
        'document_path': payment.documentPath ?? '',
      });
      if (!isCheque && resolvedAccountId != null && resolvedAccountId > 0) {
        await recordAccountTransactionInTxn(
          txn,
          accountId: resolvedAccountId,
          type: isReceive ? 'credit' : 'debit',
          subType: txnType,
          amount: payment.amount,
          refNo: payment.refNo,
          operationDate: opDate,
          note: txnNote,
          transactionId: paymentId,
          transactionPaymentId: ptId,
          createdBy: 'Cashier',
        );
      }

      return paymentId;
    });
    await recordActivity(
      action: 'created',
      entityType: 'contact_payment',
      entityId: resId,
      newValues: {
        'contact_name': payment.contactName,
        'payment_type': payment.paymentType,
        'amount': payment.amount,
        'payment_method': payment.paymentMethod,
        'ref_no': payment.refNo,
        if (payment.representativeName.trim().isNotEmpty)
          'representative_name': payment.representativeName.trim(),
        if (payment.note.trim().isNotEmpty) 'note': payment.note.trim(),
      },
    );
    dbService.invalidateReportCache();
    return resId;
  }

  @override
  Future<List<ContactPayment>> getContactPayments(int contactId) async {
    final rows = await db.query(
      'contact_payments',
      where: 'contact_id = ?',
      whereArgs: [contactId],
      orderBy: 'id DESC',
    );
    return rows.map((e) => ContactPayment.fromMap(e)).toList();
  }

  // Expenses

  // Customer & Supplier shortcuts
  Future<List<Contact>> getCustomers() async => getContacts(type: 'customer');
  Future<List<Contact>> getSuppliers() async => getContacts(type: 'supplier');

  // ===================== PAYMENT TRANSACTIONS (SPLIT & DUE RECOVERIES) =====================

  Future<int> addPaymentTransaction(PaymentTransaction transaction) async {
    final id = await db.insert('payment_transactions', transaction.toMap());
    try {
      await dbService.queueSyncItem(
        entityType: 'payment_transaction',
        entityId: id.toString(),
        action: 'create',
        payload: transaction.toMap(),
      );
    } catch (e, st) {
      AppLogger.warning('DatabaseService',
          'Failed queuing payment_transaction sync item', e, st);
    }
    return id;
  }

  Future<List<PaymentTransaction>> getPaymentTransactionsForSale(
      int saleId) async {
    final res = await db.query(
      'payment_transactions',
      where: "transaction_type = 'sale' AND parent_id = ?",
      whereArgs: [saleId],
      orderBy: 'id ASC',
    );
    return res.map((m) => PaymentTransaction.fromMap(m)).toList();
  }

  Future<List<PaymentTransaction>> getPaymentTransactionsForPurchase(
      int purchaseId) async {
    final res = await db.query(
      'payment_transactions',
      where: "transaction_type = 'purchase' AND parent_id = ?",
      whereArgs: [purchaseId],
      orderBy: 'id ASC',
    );
    return res.map((m) => PaymentTransaction.fromMap(m)).toList();
  }

  @override
  Future<List<PaymentTransaction>> getPaymentTransactionsForContact(
      int contactId) async {
    final res = await db.query(
      'payment_transactions',
      where: 'contact_id = ?',
      whereArgs: [contactId],
      orderBy: 'id DESC',
    );
    return res.map((m) => PaymentTransaction.fromMap(m)).toList();
  }

  Future<List<PaymentTransaction>> getAllPaymentTransactions(
      {int limit = 100}) async {
    final res = await db.query(
      'payment_transactions',
      orderBy: 'id DESC',
      limit: limit,
    );
    return res.map((m) => PaymentTransaction.fromMap(m)).toList();
  }

  Future<int> deletePaymentTransaction(int id) async {
    requirePermission('contact.khata_payment', anyOf: const ['account.manage']);
    final deletedCount = await db.transaction((txn) async {
      final rows = await txn.query('payment_transactions',
          where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return 0;
      final row = rows.first;
      final txnDate = (row['transaction_date'] as String?) ?? '';
      if (txnDate.isNotEmpty) {
        await enforceFiscalLock(txn, txnDate);
      }

      final amount = (row['amount'] as num?)?.toDouble() ?? 0.0;
      final type = (row['transaction_type'] as String? ?? '').toLowerCase();
      final method = (row['payment_method'] as String? ?? 'cash').toLowerCase();
      final chequeStatus =
          (row['cheque_status'] as String? ?? '').toLowerCase();
      final accountId = (row['account_id'] as num?)?.toInt();
      final accountName = (row['account_name'] as String?) ?? '';
      final contactId = (row['contact_id'] as num?)?.toInt();
      final parentId = (row['parent_id'] as num?)?.toInt();

      final isInflow = type == 'sale' ||
          type == 'customer_payment' ||
          type == 'contact_payment' ||
          type == 'supplier_refund' ||
          type == 'deposit' ||
          type == 'journal_debit' ||
          type == 'expense_refund' ||
          type == 'purchase_return';

      // 1. Reverse payment_accounts & open cash_registers if funds actually moved
      final reversedLedger = await reverseAccountTransactionsInTxn(
        txn,
        transactionPaymentId: id,
      );
      final chequeDidNotMoveFunds = chequeStatus == 'pending' ||
          chequeStatus == 'bounced' ||
          chequeStatus == 'cancelled';
      if (amount > 0 && !chequeDidNotMoveFunds) {
        final reverseDelta = isInflow ? -amount : amount;
        final isPurchaseTxn = type == 'purchase' || type == 'purchase_return';
        if (!isPurchaseTxn && method != 'advance') {
          if (type == 'sale') {
            final col = method == 'cash'
                ? 'total_sales_cash'
                : (method == 'card' ? 'total_sales_card' : 'total_sales_other');
            await txn.rawUpdate(
              "UPDATE cash_registers SET $col = $col + ? WHERE status = 'open'",
              [reverseDelta],
            );
          } else if (method == 'cash') {
            await txn.rawUpdate(
              "UPDATE cash_registers SET total_sales_cash = total_sales_cash + ? WHERE status = 'open'",
              [reverseDelta],
            );
          }
        }
        if (!reversedLedger) {
          await adjustPaymentAccountBalance(
            txn,
            paymentMethod: method,
            delta: reverseDelta,
            preferredAccountId: accountId,
            accountNameHint: accountName,
            skipBalanceMutationForCheque: false,
          );
        }
      }

      // 2. Reverse contact balance if payment affected it (and wasn't already voided cheque)
      final chequeVoided =
          chequeStatus == 'bounced' || chequeStatus == 'cancelled';
      if (amount > 0 && !chequeVoided && contactId != null && contactId > 0) {
        if (type == 'customer_payment' ||
            type == 'supplier_payment' ||
            type == 'contact_payment' ||
            type == 'customer_refund' ||
            type == 'supplier_refund') {
          final cRows = await txn.query('contacts',
              columns: ['type'],
              where: 'id = ?',
              whereArgs: [contactId],
              limit: 1);
          final isSupplier = cRows.isNotEmpty &&
              (cRows.first['type'] as String? ?? '').toLowerCase() ==
                  'supplier';
          final wasReceive = type == 'customer_payment' ||
              type == 'contact_payment' ||
              type == 'supplier_refund';
          final origDelta = isSupplier
              ? (wasReceive ? amount : -amount)
              : (wasReceive ? -amount : amount);
          await txn.rawUpdate(
            'UPDATE contacts SET balance = balance - ? WHERE id = ?',
            [origDelta, contactId],
          );
        } else if (type == 'sale') {
          await txn.rawUpdate(
            'UPDATE contacts SET balance = balance + ? WHERE id = ?',
            [amount, contactId],
          );
        } else if (type == 'purchase') {
          bool wasReceived = true;
          if (parentId != null && parentId > 0) {
            final pRows = await txn.query(
              'purchases',
              columns: ['status'],
              where: 'id = ?',
              whereArgs: [parentId],
              limit: 1,
            );
            if (pRows.isNotEmpty) {
              final st =
                  (pRows.first['status'] as String? ?? '').trim().toLowerCase();
              wasReceived = st == 'received' || st == 'partial';
            }
          }
          if (method == 'advance') {
            if (!wasReceived) {
              await txn.rawUpdate(
                'UPDATE contacts SET balance = balance - ? WHERE id = ?',
                [amount, contactId],
              );
            }
          } else if (wasReceived) {
            await txn.rawUpdate(
              'UPDATE contacts SET balance = balance + ? WHERE id = ?',
              [amount, contactId],
            );
          }
        }
      }

      // 3. Reverse parent invoice / purchase / contact_payment linkage
      if (amount > 0 && !chequeVoided && parentId != null && parentId > 0) {
        if (type == 'sale') {
          final sRows = await txn.query('sales',
              where: 'id = ?', whereArgs: [parentId], limit: 1);
          if (sRows.isNotEmpty) {
            final total =
                (sRows.first['total_amount'] as num?)?.toDouble() ?? 0.0;
            final paid =
                (sRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
            final nextPaid = double.parse(
                (paid - amount).clamp(0.0, total).toStringAsFixed(2));
            final nextDue = double.parse((total - nextPaid)
                .clamp(0.0, double.infinity)
                .toStringAsFixed(2));
            final nextStatus = (nextPaid * 100).round() >= (total * 100).round()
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
        } else if (type == 'purchase') {
          final pRows = await txn.query('purchases',
              where: 'id = ?', whereArgs: [parentId], limit: 1);
          if (pRows.isNotEmpty) {
            final total =
                (pRows.first['total_amount'] as num?)?.toDouble() ?? 0.0;
            final paid =
                (pRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
            final nextPaid = double.parse(
                (paid - amount).clamp(0.0, total).toStringAsFixed(2));
            final nextStatus = (nextPaid * 100).round() >= (total * 100).round()
                ? 'paid'
                : (nextPaid > 0 ? 'partial' : 'due');
            await txn.update(
              'purchases',
              {'paid_amount': nextPaid, 'payment_status': nextStatus},
              where: 'id = ?',
              whereArgs: [parentId],
            );
          }
        } else if (type == 'expense' || type == 'expense_refund') {
          final targetExpId = (row['expense_id'] as num?)?.toInt() ?? parentId;
          final eRows = await txn.query('expenses',
              where: 'id = ?', whereArgs: [targetExpId], limit: 1);
          if (eRows.isNotEmpty) {
            final total = (eRows.first['amount'] as num?)?.toDouble() ?? 0.0;
            final paid =
                (eRows.first['paid_amount'] as num?)?.toDouble() ?? 0.0;
            final nextPaid = double.parse(
                (paid - amount).clamp(0.0, total).toStringAsFixed(2));
            final nextStatus = (nextPaid * 100).round() >= (total * 100).round()
                ? 'paid'
                : (nextPaid > 0 ? 'partial' : 'due');
            await txn.update(
              'expenses',
              {'paid_amount': nextPaid, 'payment_status': nextStatus},
              where: 'id = ?',
              whereArgs: [targetExpId],
            );
          }
        } else if (type == 'customer_payment' ||
            type == 'supplier_payment' ||
            type == 'customer_refund' ||
            type == 'supplier_refund' ||
            type == 'contact_payment') {
          await txn.delete('contact_payments',
              where: 'id = ?', whereArgs: [parentId]);
        }
      }

      return await txn
          .delete('payment_transactions', where: 'id = ?', whereArgs: [id]);
    });
    if (deletedCount > 0) dbService.invalidateReportCache();
    return deletedCount;
  }

  // ===================== CONTACT LEDGER & WALK-IN HELPERS =====================

  @override
  Future<void> updateContactBalance(int contactId, double deltaAmount) async {
    requirePermission('contact.khata_payment',
        anyOf: const ['customer.manage', 'supplier.manage', 'pos.sell']);
    await db.rawUpdate('''
      UPDATE contacts 
      SET balance = balance + ? 
      WHERE id = ?
    ''', [deltaAmount, contactId]);
  }

  Future<void> updateContactLoyaltyPoints(
      int contactId, double deltaPoints) async {
    requirePermission('customer.manage', anyOf: const ['pos.sell']);
    await db.rawUpdate('''
      UPDATE contacts 
      SET loyalty_points = MAX(0.0, COALESCE(loyalty_points, 0.0) + ?) 
      WHERE id = ?
    ''', [deltaPoints, contactId]);
  }

  @override
  Future<bool> isWalkInCustomer(int? customerId) async {
    if (customerId == null) return true;
    final res = await db.query('contacts',
        where: 'id = ?', whereArgs: [customerId], limit: 1);
    if (res.isEmpty) return true;
    final name = (res.first['name'] as String? ?? '').toLowerCase();
    final isWalkIn = (res.first['is_default_walk_in'] as int? ?? 0) == 1;
    return isWalkIn || name.contains('walk-in') || name.contains('walk in');
  }

  // ===================== CUSTOMER GROUPS (TIERED PRICING) =====================

  @override
  Future<List<CustomerGroup>> getCustomerGroups() async {
    final rows = await db.query('customer_groups', orderBy: 'id ASC');
    return rows.map((e) => CustomerGroup.fromMap(e)).toList();
  }

  @override
  Future<CustomerGroup?> getCustomerGroupById(int id) async {
    final rows = await db.query(
      'customer_groups',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return CustomerGroup.fromMap(rows.first);
  }

  @override
  Future<int> addCustomerGroup(CustomerGroup group) async {
    requirePermission('customer.manage');
    final map = Map<String, dynamic>.from(group.toMap())..remove('id');
    final id = await db.insert('customer_groups', map);
    await recordActivity(
      action: 'created',
      entityType: 'customer_group',
      entityId: id,
      newValues: {
        'name': group.name,
        'amount': group.amount,
        'price_calculation_type': group.priceCalculationType,
      },
    );
    return id;
  }

  @override
  Future<int> updateCustomerGroup(CustomerGroup group) async {
    requirePermission('customer.manage');
    if (group.id == null) return 0;
    final existing = await getCustomerGroupById(group.id!);
    final map = Map<String, dynamic>.from(group.toMap())..remove('id');
    final count = await db.update(
      'customer_groups',
      map,
      where: 'id = ?',
      whereArgs: [group.id],
    );
    await recordActivity(
      action: 'updated',
      entityType: 'customer_group',
      entityId: group.id,
      oldValues: existing == null
          ? null
          : {
              'name': existing.name,
              'amount': existing.amount,
              'price_calculation_type': existing.priceCalculationType,
            },
      newValues: {
        'name': group.name,
        'amount': group.amount,
        'price_calculation_type': group.priceCalculationType,
      },
    );
    return count;
  }

  @override
  Future<int> deleteCustomerGroup(int id) async {
    requirePermission('customer.manage');
    final existing = await getCustomerGroupById(id);
    final count = await db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE contacts SET customer_group_id = NULL WHERE customer_group_id = ?',
        [id],
      );
      return await txn.delete(
        'customer_groups',
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    if (count > 0) {
      await recordActivity(
        action: 'deleted',
        entityType: 'customer_group',
        entityId: id,
        oldValues: existing == null
            ? null
            : {'name': existing.name, 'amount': existing.amount},
      );
    }
    return count;
  }

  @override
  Future<void> assignCustomerToGroup(int contactId, int? groupId) async {
    requirePermission('customer.manage');
    final existing = await getContactById(contactId);
    await db.update(
      'contacts',
      {'customer_group_id': groupId},
      where: 'id = ?',
      whereArgs: [contactId],
    );
    await recordActivity(
      action: 'updated',
      entityType: 'contact',
      entityId: contactId,
      oldValues: {'customer_group_id': existing?.customerGroupId},
      newValues: {'customer_group_id': groupId},
    );
  }
}
