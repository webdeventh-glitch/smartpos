import 'dart:convert';
import 'package:intl/intl.dart';
import '../core/money.dart';
import '../models/models.dart';
import '../services/app_logger.dart';
import 'base_repository.dart';

/// Manages double-entry ledgers, payment accounts, fund transfers, journal vouchers, trial balance, and fiscal closing.
class AccountingRepository extends BaseRepository {
  const AccountingRepository([super.dbService]);

  // ===================== MODERN ACCOUNTING & DOUBLE-ENTRY LEDGERS =====================

  /// Retrieves a unified double-entry ledger for any contact (Customer or Supplier)
  Future<Map<String, dynamic>> getContactLedger({
    required int contactId,
    required String contactType,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final contactRows = await db.query('contacts',
        where: 'id = ?', whereArgs: [contactId], limit: 1);
    if (contactRows.isEmpty) {
      return {
        'contact': null,
        'openingBalance': 0.0,
        'totalDebit': 0.0,
        'totalCredit': 0.0,
        'closingBalance': 0.0,
        'entries': <LedgerEntry>[],
      };
    }
    final contact = Contact.fromMap(contactRows.first);
    final isCustomer = contactType.toLowerCase() == 'customer';
    final List<Map<String, dynamic>> rawItems = [];

    if (isCustomer) {
      // 1. Finalized Sales for this customer (exclude drafts, quotations, sales orders)
      final sales = await db.query(
        'sales',
        where:
            "customer_id = ? AND sale_status = 'final' AND deleted_at IS NULL",
        whereArgs: [contactId],
        orderBy: 'created_at ASC, id ASC',
      );
      for (final s in sales) {
        final saleId = s['id'] as int?;
        final total = (s['total_amount'] as num?)?.toDouble() ?? 0.0;
        final paid = (s['paid_amount'] as num?)?.toDouble() ?? 0.0;
        final due = ((total - paid).clamp(0.0, double.infinity));
        final dateStr = s['created_at'] as String? ?? '';
        final inv = s['invoice_no'] as String? ?? '';
        final noteStr = s['note'] as String? ?? '';
        final repStr = (s['representative_name'] as String? ?? '').trim();

        if (total > 0) {
          rawItems.add({
            'date': dateStr,
            'type': 'sale_invoice',
            'refNo': inv,
            'desc':
                'Sales Invoice ($inv) - Due: ${due > 0 ? due.toStringAsFixed(2) : "Paid"}${repStr.isNotEmpty ? " [Salesman / Handover: $repStr]" : ""}',
            'method': s['payment_method'] ?? 'cash',
            'account': 'Accounts Receivable',
            'debit': total,
            'credit': 0.0,
            'id': saleId,
          });
        } else {
          final exMatch = RegExp(
            r'Exchange Net Refund:\s*[^\d]*([\d.]+)\s*\(CREDIT_NOTE\)',
          ).firstMatch(noteStr);
          if (exMatch != null) {
            final exCredit = double.tryParse(exMatch.group(1)!) ?? 0.0;
            if (exCredit > 0) {
              rawItems.add({
                'date': dateStr,
                'type': 'sale_return',
                'refNo': inv,
                'desc': 'Exchange Credit Note ($inv)',
                'method': 'credit_note',
                'account': 'Sales Returns',
                'debit': 0.0,
                'credit': exCredit,
                'id': saleId,
              });
            }
          }
        }

        // Emit actual payment_transactions installments with their real settlement dates
        final saleTxns = saleId != null
            ? await db.query(
                'payment_transactions',
                where:
                    "transaction_type = 'sale' AND parent_id = ? AND LOWER(COALESCE(cheque_status, '')) NOT IN ('bounced', 'cancelled')",
                whereArgs: [saleId],
                orderBy: 'transaction_date ASC, id ASC',
              )
            : const <Map<String, Object?>>[];

        if (saleTxns.isNotEmpty) {
          for (final pt in saleTxns) {
            final ptAmt = (pt['amount'] as num?)?.toDouble() ?? 0.0;
            if (ptAmt <= 0) continue;
            final ptDate =
                (pt['transaction_date'] as String?)?.isNotEmpty == true
                    ? pt['transaction_date'] as String
                    : dateStr;
            final ptMethod = pt['payment_method'] as String? ?? 'cash';
            rawItems.add({
              'date': ptDate,
              'type': 'customer_payment',
              'refNo': (pt['ref_no'] as String?)?.isNotEmpty == true
                  ? pt['ref_no'] as String
                  : inv,
              'desc': (pt['note'] as String?)?.isNotEmpty == true
                  ? pt['note'] as String
                  : 'Payment received for $inv',
              'method': ptMethod,
              'account': pt['account_name'] as String? ??
                  (ptMethod == 'cash' ? 'Cash Register' : 'Bank Account'),
              'debit': 0.0,
              'credit': ptAmt,
              'id': pt['id'],
              'documentPath': (pt['document_path'] as String?) ?? '',
            });
          }
        } else if (paid > 0) {
          rawItems.add({
            'date': dateStr,
            'type': 'customer_payment',
            'refNo': inv,
            'desc': 'Counter Payment received for $inv',
            'method': s['payment_method'] ?? 'cash',
            'account': s['payment_method'] == 'cash'
                ? 'Cash Register'
                : 'Bank Account',
            'debit': 0.0,
            'credit': paid,
            'id': saleId,
          });
        }
      }

      // 2. Direct Customer Payments & Refunds (excluding bounced/cancelled cheques)
      final payments = await db.query(
        'contact_payments',
        where:
            "contact_id = ? AND payment_type IN ('receive', 'pay') AND LOWER(COALESCE(cheque_status, '')) NOT IN ('bounced', 'cancelled')",
        whereArgs: [contactId],
        orderBy: 'date ASC, id ASC',
      );
      for (final p in payments) {
        final amt = (p['amount'] as num?)?.toDouble() ?? 0.0;
        if (amt <= 0) continue;
        final isReceive =
            (p['payment_type'] as String? ?? 'receive').toLowerCase() ==
                'receive';
        final dateStr = p['date'] as String? ?? '';
        final ref = p['ref_no'] as String? ?? '';
        final note = p['note'] as String? ?? '';
        final repName = (p['representative_name'] as String? ?? '').trim();
        final repTag = repName.isNotEmpty
            ? ' [${isReceive ? "Received from" : "Paid to"}: $repName]'
            : '';
        rawItems.add({
          'date': dateStr,
          'type': isReceive ? 'customer_payment' : 'customer_refund',
          'refNo': ref.isNotEmpty ? ref : 'PAY-$dateStr',
          'desc':
              '${isReceive ? "Payment received" : "Refund paid"} (${p['payment_method']?.toString().toUpperCase()})$repTag ${note.isNotEmpty ? "- $note" : ""}',
          'method': p['payment_method'] ?? 'cash',
          'account':
              p['payment_method'] == 'cash' ? 'Cash Register' : 'Bank Account',
          'debit': isReceive ? 0.0 : amt,
          'credit': isReceive ? amt : 0.0,
          'id': p['id'],
          'documentPath': (p['document_path'] as String?) ?? '',
        });
      }

      // 3. Sales Returns (with offsetting cash/bank payout leg so cash returns net to 0 on Khata)
      final returns = await db.query(
        'sale_returns',
        where: 'customer_id = ?',
        whereArgs: [contactId],
        orderBy: 'date ASC, id ASC',
      );
      for (final r in returns) {
        final refund = (r['refund_amount'] as num?)?.toDouble() ?? 0.0;
        if (refund <= 0) continue;
        final dateStr = r['date'] as String? ?? '';
        final ref = r['ref_no'] as String? ?? '';
        final repName = (r['representative_name'] as String? ?? '').trim();
        final rMethod =
            (r['refund_method'] as String? ?? 'cash').trim().toLowerCase();
        rawItems.add({
          'date': dateStr,
          'type': 'sale_return',
          'refNo': ref,
          'desc':
              'Sales Return ($ref)${repName.isNotEmpty ? " [Returned by: $repName]" : ""}',
          'method': rMethod,
          'account': 'Sales Returns',
          'debit': 0.0,
          'credit': refund,
          'id': r['id'],
        });
        if (rMethod != 'credit_note' &&
            rMethod != 'debit_note' &&
            rMethod != 'credit' &&
            rMethod != 'balance_adjustment') {
          rawItems.add({
            'date': dateStr,
            'type': 'sale_return_refund',
            'refNo': ref,
            'desc':
                'Immediate Refund Paid Out ($ref via ${rMethod.toUpperCase()})',
            'method': rMethod,
            'account': rMethod == 'cash' ? 'Cash Register' : 'Bank Account',
            'debit': refund,
            'credit': 0.0,
            'id': r['id'],
          });
        }
      }
    } else {
      // 1. Supplier Received/Partial Purchases (exclude Purchase Orders & ordered/pending)
      final purchases = await db.query(
        'purchases',
        where:
            "supplier_id = ? AND deleted_at IS NULL AND COALESCE(is_purchase_order, 0) = 0 AND LOWER(COALESCE(status, '')) IN ('received', 'partial')",
        whereArgs: [contactId],
        orderBy: 'created_at ASC, id ASC',
      );
      for (final p in purchases) {
        final purchaseId = p['id'] as int?;
        final total = (p['total_amount'] as num?)?.toDouble() ?? 0.0;
        final paid = (p['paid_amount'] as num?)?.toDouble() ?? 0.0;
        final dateStr = p['created_at'] as String? ?? '';
        final ref = p['ref_no'] as String? ?? '';
        final repName = (p['representative_name'] as String? ?? '').trim();

        rawItems.add({
          'date': dateStr,
          'type': 'purchase_bill',
          'refNo': ref,
          'desc':
              'Purchase Bill ($ref)${repName.isNotEmpty ? " [Salesman / Delivered By: $repName]" : ""}',
          'method': 'credit',
          'account': 'Accounts Payable',
          'debit': 0.0,
          'credit': total,
          'id': purchaseId,
        });

        final purTxns = purchaseId != null
            ? await db.query(
                'payment_transactions',
                where:
                    "transaction_type = 'purchase' AND parent_id = ? AND LOWER(COALESCE(cheque_status, '')) NOT IN ('bounced', 'cancelled') "
                    "AND LOWER(COALESCE(payment_method, '')) != 'advance'",
                whereArgs: [purchaseId],
                orderBy: 'transaction_date ASC, id ASC',
              )
            : const <Map<String, Object?>>[];

        if (purTxns.isNotEmpty) {
          for (final pt in purTxns) {
            final ptAmt = (pt['amount'] as num?)?.toDouble() ?? 0.0;
            if (ptAmt <= 0) continue;
            final ptDate =
                (pt['transaction_date'] as String?)?.isNotEmpty == true
                    ? pt['transaction_date'] as String
                    : dateStr;
            final ptMethod = pt['payment_method'] as String? ?? 'cash';
            rawItems.add({
              'date': ptDate,
              'type': 'supplier_payment',
              'refNo': (pt['ref_no'] as String?)?.isNotEmpty == true
                  ? pt['ref_no'] as String
                  : ref,
              'desc': (pt['note'] as String?)?.isNotEmpty == true
                  ? pt['note'] as String
                  : 'Payment made against bill $ref',
              'method': ptMethod,
              'account': pt['account_name'] as String? ?? 'Cash / Bank',
              'debit': ptAmt,
              'credit': 0.0,
              'id': pt['id'],
              'documentPath': (pt['document_path'] as String?) ?? '',
            });
          }
        } else if (paid > 0 &&
            (p['payment_method'] as String? ?? '').trim().toLowerCase() !=
                'advance') {
          rawItems.add({
            'date': dateStr,
            'type': 'supplier_payment',
            'refNo': ref,
            'desc': 'Payment made against bill $ref',
            'method': p['payment_method'] ?? 'cash',
            'account': 'Cash / Bank',
            'debit': paid,
            'credit': 0.0,
            'id': purchaseId,
          });
        }
      }

      // 2. Direct Supplier Payments & Refunds (excluding bounced/cancelled cheques)
      final payments = await db.query(
        'contact_payments',
        where:
            "contact_id = ? AND payment_type IN ('pay', 'receive') AND LOWER(COALESCE(cheque_status, '')) NOT IN ('bounced', 'cancelled')",
        whereArgs: [contactId],
        orderBy: 'date ASC, id ASC',
      );
      for (final p in payments) {
        final amt = (p['amount'] as num?)?.toDouble() ?? 0.0;
        if (amt <= 0) continue;
        final isPay =
            (p['payment_type'] as String? ?? 'pay').toLowerCase() == 'pay';
        final dateStr = p['date'] as String? ?? '';
        final ref = p['ref_no'] as String? ?? '';
        final note = p['note'] as String? ?? '';
        final repName = (p['representative_name'] as String? ?? '').trim();
        final repTag = repName.isNotEmpty
            ? ' [${isPay ? "Paid to" : "Received from"}: $repName]'
            : '';
        rawItems.add({
          'date': dateStr,
          'type': isPay ? 'supplier_payment' : 'supplier_refund',
          'refNo': ref.isNotEmpty ? ref : 'PAY-$dateStr',
          'desc':
              '${isPay ? "Vendor Payment" : "Vendor Refund Received"} (${p['payment_method']?.toString().toUpperCase()})$repTag ${note.isNotEmpty ? "- $note" : ""}',
          'method': p['payment_method'] ?? 'cash',
          'account':
              p['payment_method'] == 'cash' ? 'Cash Register' : 'Bank Account',
          'debit': isPay ? amt : 0.0,
          'credit': isPay ? 0.0 : amt,
          'id': p['id'],
          'documentPath': (p['document_path'] as String?) ?? '',
        });
      }

      // 3. Purchase Returns (with offsetting cash/bank refund leg when settled in cash/bank)
      final returns = await db.query(
        'purchase_returns',
        where: 'supplier_id = ?',
        whereArgs: [contactId],
        orderBy: 'date ASC, id ASC',
      );
      for (final r in returns) {
        final refund = (r['refund_amount'] as num?)?.toDouble() ?? 0.0;
        if (refund <= 0) continue;
        final dateStr = r['date'] as String? ?? '';
        final ref = r['ref_no'] as String? ?? '';
        final repName = (r['representative_name'] as String? ?? '').trim();
        final rMethod = (r['refund_method'] as String? ?? 'credit_note')
            .trim()
            .toLowerCase();
        rawItems.add({
          'date': dateStr,
          'type': 'purchase_return',
          'refNo': ref,
          'desc':
              'Purchase Return Debit Note ($ref)${repName.isNotEmpty ? " [Handover / Rep: $repName]" : ""}',
          'method': rMethod,
          'account': 'Purchase Returns',
          'debit': refund,
          'credit': 0.0,
          'id': r['id'],
        });
        if (rMethod != 'credit_note' &&
            rMethod != 'debit_note' &&
            rMethod != 'credit' &&
            rMethod != 'balance_adjustment') {
          rawItems.add({
            'date': dateStr,
            'type': 'purchase_return_refund',
            'refNo': ref,
            'desc': 'Vendor Cash/Bank Refund Received ($ref)',
            'method': rMethod,
            'account': rMethod == 'cash' ? 'Cash Register' : 'Bank Account',
            'debit': 0.0,
            'credit': refund,
            'id': r['id'],
          });
        }
      }
    }

    // Sort chronologically (normalizing space vs T timestamps)
    rawItems.sort((a, b) {
      final da = (a['date'] as String).replaceFirst(' ', 'T');
      final dbStr = (b['date'] as String).replaceFirst(' ', 'T');
      return da.compareTo(dbStr);
    });

    final effectiveEndDate = (endDate != null &&
            endDate.hour == 0 &&
            endDate.minute == 0 &&
            endDate.second == 0 &&
            endDate.millisecond == 0 &&
            endDate.microsecond == 0)
        ? DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999)
        : endDate;

    double openingBalance = contact.openingBalance;
    final List<LedgerEntry> periodEntries = [];
    double runningBalance = contact.openingBalance;

    for (final item in rawItems) {
      final dateStr = item['date'] as String;
      DateTime? itemDate;
      try {
        itemDate = DateTime.parse(dateStr.replaceFirst(' ', 'T'));
      } catch (e, st) {
        AppLogger.warning(
            'DatabaseService', 'Invalid contact ledger date "$dateStr"', e, st);
      }

      final dr = item['debit'] as double;
      final cr = item['credit'] as double;
      final delta = isCustomer ? (dr - cr) : (cr - dr);

      if (startDate != null &&
          itemDate != null &&
          itemDate.isBefore(startDate)) {
        openingBalance =
            double.parse((openingBalance + delta).toStringAsFixed(2));
      } else if (effectiveEndDate != null &&
          itemDate != null &&
          itemDate.isAfter(effectiveEndDate)) {
        // after period
      } else {
        if (periodEntries.isEmpty) {
          runningBalance =
              double.parse((openingBalance + delta).toStringAsFixed(2));
        } else {
          runningBalance =
              double.parse((runningBalance + delta).toStringAsFixed(2));
        }

        periodEntries.add(LedgerEntry(
          date: dateStr,
          transactionType: item['type'] as String,
          refNo: item['refNo'] as String,
          description: item['desc'] as String,
          paymentMethod: item['method'] as String,
          accountName: item['account'] as String,
          debit: dr,
          credit: cr,
          runningBalance: runningBalance,
          parentId: item['id'] as int?,
          documentPath: (item['documentPath'] as String?) ?? '',
        ));
      }
    }

    final totalDebit = periodEntries.fold(0.0, (sum, e) => sum + e.debit);
    final totalCredit = periodEntries.fold(0.0, (sum, e) => sum + e.credit);
    final closingBalance = periodEntries.isNotEmpty
        ? periodEntries.last.runningBalance
        : openingBalance;

    return {
      'contact': contact,
      'openingBalance': openingBalance,
      'totalDebit': totalDebit,
      'totalCredit': totalCredit,
      'closingBalance': closingBalance,
      'entries': periodEntries,
    };
  }

  /// Reconciles `contacts.balance` against the mathematical double-entry Khata
  /// closing balance (`openingBalance + net ledger entries`) and optionally heals drift.
  Future<Map<String, dynamic>> reconcileContactBalance(
    int contactId, {
    bool applyFix = true,
  }) async {
    final rows = await db.query(
      'contacts',
      where: 'id = ?',
      whereArgs: [contactId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Contact #$contactId not found.');
    }
    final contact = Contact.fromMap(rows.first);
    final ledger = await getContactLedger(
      contactId: contactId,
      contactType: contact.type,
    );
    final storedBalance = double.parse(contact.balance.toStringAsFixed(2));
    final calculatedBalance = double.parse(
      ((ledger['closingBalance'] as num?)?.toDouble() ?? 0.0)
          .toStringAsFixed(2),
    );
    final drift =
        double.parse((calculatedBalance - storedBalance).toStringAsFixed(2));
    bool wasUpdated = false;

    if (applyFix && drift.abs() >= 0.01) {
      await db.update(
        'contacts',
        {'balance': calculatedBalance},
        where: 'id = ?',
        whereArgs: [contactId],
      );
      wasUpdated = true;
      await recordActivity(
        action: 'reconciled_balance',
        entityType: 'contact',
        entityId: contactId,
        oldValues: {'balance': storedBalance},
        newValues: {'balance': calculatedBalance, 'drift_healed': drift},
      );
    }

    return {
      'contactId': contactId,
      'storedBalance': storedBalance,
      'calculatedBalance': calculatedBalance,
      'drift': drift,
      'wasUpdated': wasUpdated,
    };
  }

  /// Computes FIFO Accounts Receivable / Payable aging buckets (`0-30`, `31-60`,
  /// `61-90`, `90+` days) for a customer or supplier, ensuring the bucket sum
  /// matches the exact unpaid closing balance to the paisa.
  Future<Map<String, double>> getContactAgingBreakdown({
    required int contactId,
    required String contactType,
    DateTime? asOfDate,
  }) async {
    final refNow = asOfDate ?? DateTime.now();
    final refDay = DateTime(refNow.year, refNow.month, refNow.day);
    final ledger = await getContactLedger(
      contactId: contactId,
      contactType: contactType,
      endDate: DateTime(refNow.year, refNow.month, refNow.day, 23, 59, 59),
    );
    final contact = ledger['contact'] as Contact?;
    if (contact == null) {
      return const {
        'current0To30': 0.0,
        'days31To60': 0.0,
        'days61To90': 0.0,
        'days90Plus': 0.0,
        'totalOutstanding': 0.0,
      };
    }

    final isCustomer = contactType.toLowerCase() == 'customer';
    final entries = (ledger['entries'] as List<LedgerEntry>?) ?? const [];

    // Collect chronological balance-increasing charges & total balance-reducing credits in paisa
    final charges = <({DateTime date, int paisa})>[];
    int totalReductionPaisa = 0;

    final openBal = contact.openingBalance;
    if (Money.gt(openBal, 0.0)) {
      final openDt = DateTime.tryParse(
            (contact.openingBalanceDate ?? '').replaceFirst(' ', 'T'),
          ) ??
          refDay.subtract(const Duration(days: 91));
      charges.add((
        date: DateTime(openDt.year, openDt.month, openDt.day),
        paisa: Money.toPaisa(openBal),
      ));
    } else if (Money.lt(openBal, 0.0)) {
      totalReductionPaisa += Money.toPaisa(openBal.abs());
    }

    for (final e in entries) {
      final inc = isCustomer ? e.debit : e.credit;
      final dec = isCustomer ? e.credit : e.debit;
      if (Money.gt(inc, 0.0)) {
        final dt = DateTime.tryParse(e.date.replaceFirst(' ', 'T')) ?? refDay;
        charges.add((
          date: DateTime(dt.year, dt.month, dt.day),
          paisa: Money.toPaisa(inc),
        ));
      }
      if (Money.gt(dec, 0.0)) {
        totalReductionPaisa += Money.toPaisa(dec);
      }
    }

    // Apply payments/credits FIFO against oldest charges first
    int b0To30 = 0;
    int b31To60 = 0;
    int b61To90 = 0;
    int b90Plus = 0;
    int remainingCredit = totalReductionPaisa;

    for (final ch in charges) {
      int unpaid = ch.paisa;
      if (remainingCredit > 0) {
        final offset = remainingCredit >= unpaid ? unpaid : remainingCredit;
        unpaid -= offset;
        remainingCredit -= offset;
      }
      if (unpaid <= 0) continue;
      final ageDays = refDay.difference(ch.date).inDays;
      if (ageDays <= 30) {
        b0To30 += unpaid;
      } else if (ageDays <= 60) {
        b31To60 += unpaid;
      } else if (ageDays <= 90) {
        b61To90 += unpaid;
      } else {
        b90Plus += unpaid;
      }
    }

    final totalPaisa = b0To30 + b31To60 + b61To90 + b90Plus;
    return {
      'current0To30': b0To30 / 100.0,
      'days31To60': b31To60 / 100.0,
      'days61To90': b61To90 / 100.0,
      'days90Plus': b90Plus / 100.0,
      'totalOutstanding': totalPaisa / 100.0,
    };
  }

  /// Retrieves a comprehensive bank/cash passbook statement for a payment account
  Future<Map<String, dynamic>> getPaymentAccountStatement({
    required int accountId,
    required String accountName,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final accRows = await db.query('payment_accounts',
        where: 'id = ?', whereArgs: [accountId], limit: 1);
    final double initialOpening = accRows.isNotEmpty
        ? ((accRows.first['opening_balance'] as num?)?.toDouble() ?? 0.0)
        : 0.0;

    final rawItems = <Map<String, dynamic>>[];

    // 1. Transactions from payment_transactions table (strict account_id match, exact fallback only when account_id IS NULL)
    final txns = await db.query(
      'payment_transactions',
      where:
          "(account_id = ? OR (account_id IS NULL AND LOWER(TRIM(account_name)) = LOWER(TRIM(?)))) "
          "AND LOWER(COALESCE(cheque_status, '')) NOT IN ('pending', 'bounced', 'cancelled')",
      whereArgs: [accountId, accountName],
      orderBy: 'transaction_date ASC, id ASC',
    );
    for (final t in txns) {
      final amt = (t['amount'] as num?)?.toDouble() ?? 0.0;
      final type = (t['transaction_type'] as String? ?? '').toLowerCase();
      final isDeposit = type == 'sale' ||
          type == 'customer_payment' ||
          type == 'contact_payment' ||
          type == 'supplier_refund' ||
          type == 'deposit' ||
          type == 'journal_debit' ||
          type == 'expense_refund' ||
          type == 'purchase_return';
      rawItems.add({
        'date': (t['transaction_date'] ?? t['created_at'] ?? '').toString(),
        'type': type,
        'refNo': t['ref_no'] ?? '',
        'desc': '${t['note'] ?? ''} (${t['contact_name'] ?? ''})'.trim(),
        'method': t['payment_method'] ?? 'cash',
        'debit': isDeposit ? amt : 0.0,
        'credit': isDeposit ? 0.0 : amt,
        'id': t['id'],
        'documentPath': (t['document_path'] as String?) ?? '',
      });
    }

    // 2. Transfers into this account
    final transfersIn = await db.query('account_transfers',
        where: 'to_account_id = ?', whereArgs: [accountId]);
    for (final tr in transfersIn) {
      final amt = (tr['amount'] as num?)?.toDouble() ?? 0.0;
      rawItems.add({
        'date': tr['date'] ?? '',
        'type': 'transfer_in',
        'refNo': tr['ref_no'] ?? '',
        'desc':
            'Transfer In from ${tr['from_account_name']} ${tr['note'] != null && tr['note'].toString().isNotEmpty ? "- ${tr['note']}" : ""}'
                .trim(),
        'method': 'transfer',
        'debit': amt,
        'credit': 0.0,
        'id': tr['id'],
      });
    }

    // 3. Transfers out of this account
    final transfersOut = await db.query('account_transfers',
        where: 'from_account_id = ?', whereArgs: [accountId]);
    for (final tr in transfersOut) {
      final amt = (tr['amount'] as num?)?.toDouble() ?? 0.0;
      rawItems.add({
        'date': tr['date'] ?? '',
        'type': 'transfer_out',
        'refNo': tr['ref_no'] ?? '',
        'desc':
            'Transfer Out to ${tr['to_account_name']} ${tr['note'] != null && tr['note'].toString().isNotEmpty ? "- ${tr['note']}" : ""}'
                .trim(),
        'method': 'transfer',
        'debit': 0.0,
        'credit': amt,
        'id': tr['id'],
      });
    }

    // Sort chronologically (normalize space vs 'T' ISO separator)
    rawItems.sort((a, b) => (a['date'] as String)
        .replaceFirst(' ', 'T')
        .compareTo((b['date'] as String).replaceFirst(' ', 'T')));

    double openingBalance = Money.round2(initialOpening);
    final List<LedgerEntry> periodEntries = [];
    double runningBalance = openingBalance;

    for (final item in rawItems) {
      final dateStr = item['date'] as String;
      DateTime? itemDate;
      try {
        itemDate = DateTime.parse(dateStr.replaceFirst(' ', 'T'));
      } catch (e, st) {
        AppLogger.warning('DatabaseService',
            'Invalid account statement date "$dateStr"', e, st);
      }

      final dr = Money.round2(item['debit'] as double);
      final cr = Money.round2(item['credit'] as double);
      final delta = Money.round2(dr - cr);

      final effectiveEndDate = (endDate != null &&
              endDate.hour == 0 &&
              endDate.minute == 0 &&
              endDate.second == 0 &&
              endDate.millisecond == 0 &&
              endDate.microsecond == 0)
          ? DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59, 999)
          : endDate;

      if (startDate != null &&
          itemDate != null &&
          itemDate.isBefore(startDate)) {
        openingBalance = Money.round2(openingBalance + delta);
      } else if (effectiveEndDate != null &&
          itemDate != null &&
          itemDate.isAfter(effectiveEndDate)) {
        // after period
      } else {
        if (periodEntries.isEmpty) {
          runningBalance = Money.round2(openingBalance + delta);
        } else {
          runningBalance = Money.round2(runningBalance + delta);
        }
        periodEntries.add(LedgerEntry(
          date: dateStr,
          transactionType: item['type'] as String,
          refNo: item['refNo'] as String,
          description: item['desc'] as String,
          paymentMethod: item['method'] as String,
          accountName: accountName,
          debit: dr,
          credit: cr,
          runningBalance: runningBalance,
          parentId: item['id'] as int?,
          documentPath: (item['documentPath'] as String?) ?? '',
        ));
      }
    }

    final totalInflow =
        Money.round2(periodEntries.fold(0.0, (sum, e) => sum + e.debit));
    final totalOutflow =
        Money.round2(periodEntries.fold(0.0, (sum, e) => sum + e.credit));
    final closingBalance = Money.round2(periodEntries.isNotEmpty
        ? periodEntries.last.runningBalance
        : openingBalance);

    return {
      'accountName': accountName,
      'openingBalance': openingBalance,
      'totalInflow': totalInflow,
      'totalOutflow': totalOutflow,
      'closingBalance': closingBalance,
      'entries': periodEntries,
    };
  }

  /// Computes live financial summary for Modern Chart of Accounts & Trial Balance
  Future<Map<String, dynamic>> getFinancialTrialBalance() async {
    // 1. Cash In Hand — use Cash-type Payment Accounts as canonical cash ledger when present
    //    (avoid double-counting with open cash_registers which mirror the same cash sales/payments).
    final cashAcctRows = await db.rawQuery(
        "SELECT COUNT(*) as cnt, COALESCE(SUM(current_balance), 0.0) as cash_acct FROM payment_accounts WHERE LOWER(account_type) = 'cash'");
    final cashAcctCount = (cashAcctRows.first['cnt'] as num?)?.toInt() ?? 0;
    final cashAcctBal =
        (cashAcctRows.first['cash_acct'] as num?)?.toDouble() ?? 0.0;
    double openCash = cashAcctBal;
    if (cashAcctCount == 0) {
      final regRows = await db.rawQuery(
          "SELECT COALESCE(SUM(opening_amount + total_sales_cash + COALESCE(total_cash_in, 0) - COALESCE(total_cash_out, 0)), 0.0) as cash FROM cash_registers WHERE status = 'open'");
      openCash = (regRows.first['cash'] as num?)?.toDouble() ?? 0.0;
    }

    // 2. Bank Accounts
    final bankRows = await db.rawQuery(
        "SELECT SUM(current_balance) as bank_total FROM payment_accounts WHERE LOWER(account_type) != 'cash'");
    final bankTotal = (bankRows.first['bank_total'] as num?)?.toDouble() ?? 0.0;

    // 3. Accounts Receivable & Customer Advances (negative customer balances = customer credit/liability)
    final arRows = await db.rawQuery(
        "SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0.0) as ar, "
        "COALESCE(SUM(CASE WHEN balance < 0 THEN -balance ELSE 0 END), 0.0) as cust_adv "
        "FROM contacts WHERE deleted_at IS NULL AND type = 'customer'");
    final accountsReceivable = (arRows.first['ar'] as num?)?.toDouble() ?? 0.0;
    final customerAdvances =
        (arRows.first['cust_adv'] as num?)?.toDouble() ?? 0.0;

    // 4. Accounts Payable & Supplier Prepayments (negative supplier balances = supplier advance/asset)
    final apRows = await db.rawQuery(
        "SELECT COALESCE(SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END), 0.0) as ap, "
        "COALESCE(SUM(CASE WHEN balance < 0 THEN -balance ELSE 0 END), 0.0) as sup_adv "
        "FROM contacts WHERE deleted_at IS NULL AND type = 'supplier'");
    final accountsPayable = (apRows.first['ap'] as num?)?.toDouble() ?? 0.0;
    final supplierAdvances =
        (apRows.first['sup_adv'] as num?)?.toDouble() ?? 0.0;

    // 4b. Unpaid Operating Expenses (Accrued Expense Liabilities)
    final unpaidExpRows = await db.rawQuery(
        "SELECT COALESCE(SUM(MAX(0, amount - COALESCE(paid_amount, 0))), 0.0) as accrued_exp "
        "FROM expenses WHERE deleted_at IS NULL AND COALESCE(is_refund, 0) = 0");
    final accruedExpenses =
        (unpaidExpRows.first['accrued_exp'] as num?)?.toDouble() ?? 0.0;

    // 5. Inventory Valuation (variations & tracked active batches first, fallback to product purchase_price)
    final prodRows = await db.rawQuery(
      "SELECT id, stock_quantity, purchase_price FROM products WHERE deleted_at IS NULL AND COALESCE(manage_stock, 1) != 0 AND stock_quantity > 0",
    );
    final varValRows = await db.rawQuery(
      "SELECT v.product_id, COALESCE(SUM(CASE WHEN v.stock_quantity > 0 THEN v.stock_quantity * v.purchase_price ELSE 0 END), 0.0) as var_val "
      "FROM variations v JOIN products p ON v.product_id = p.id "
      "WHERE p.deleted_at IS NULL AND COALESCE(p.manage_stock, 1) != 0 "
      "GROUP BY v.product_id",
    );
    final varValByProd = <int, double>{
      for (final r in varValRows)
        if (r['product_id'] != null)
          (r['product_id'] as int): (r['var_val'] as num?)?.toDouble() ?? 0.0,
    };
    final batchValRows = await db.rawQuery(
      "SELECT product_id, COALESCE(SUM(quantity), 0.0) as batch_qty, "
      "COALESCE(SUM(quantity * purchase_price), 0.0) as batch_val "
      "FROM product_serials_batches "
      "WHERE status = 'in_stock' AND COALESCE(quantity, 0) > 0 AND COALESCE(purchase_price, 0) > 0 "
      "GROUP BY product_id",
    );
    final batchByProd = <int, ({double qty, double val})>{
      for (final r in batchValRows)
        if (r['product_id'] != null)
          (r['product_id'] as int): (
            qty: (r['batch_qty'] as num?)?.toDouble() ?? 0.0,
            val: (r['batch_val'] as num?)?.toDouble() ?? 0.0,
          ),
    };
    double inventoryValuation = 0.0;
    for (final p in prodRows) {
      final pid = p['id'] as int?;
      if (pid == null) continue;
      final stockQty = (p['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      final baseCost = (p['purchase_price'] as num?)?.toDouble() ?? 0.0;
      if (varValByProd.containsKey(pid)) {
        inventoryValuation += varValByProd[pid]!;
        continue;
      }
      final b = batchByProd[pid];
      if (b != null && b.qty > 0) {
        if (b.qty <= stockQty + 0.0001) {
          final unbatched = (stockQty - b.qty).clamp(0.0, stockQty);
          inventoryValuation += b.val + (unbatched * baseCost);
        } else {
          final weightedBatchAvg = b.val / b.qty;
          inventoryValuation += stockQty * weightedBatchAvg;
        }
      } else {
        inventoryValuation += stockQty * baseCost;
      }
    }
    inventoryValuation = Money.round2(inventoryValuation);

    // 6. Net Sales Revenue Ex-Tax (Gross Final Sales minus Sale Returns minus Net Output Tax)
    final salesRows = await db.rawQuery(
        "SELECT COALESCE(SUM(total_amount), 0.0) as total_rev, COALESCE(SUM(COALESCE(tax_amount, 0)), 0.0) as output_tax "
        "FROM sales WHERE deleted_at IS NULL AND sale_status = 'final'");
    final grossSalesRev =
        (salesRows.first['total_rev'] as num?)?.toDouble() ?? 0.0;
    final grossOutputTax =
        (salesRows.first['output_tax'] as num?)?.toDouble() ?? 0.0;
    double retRev = 0.0;
    double retTax = 0.0;
    try {
      final retRows = await db.rawQuery(
          'SELECT COALESCE(SUM(sr.total_amount), 0.0) as total_ret, '
          'COALESCE(SUM(CASE WHEN (COALESCE(s.total_amount, 0) - COALESCE(s.shipping, 0)) > 0 '
          'THEN sr.total_amount * (COALESCE(s.tax_amount, 0) / (COALESCE(s.total_amount, 0) - COALESCE(s.shipping, 0))) ELSE 0 END), 0.0) as ret_tax '
          'FROM sale_returns sr LEFT JOIN sales s ON sr.sale_id = s.id');
      retRev = (retRows.first['total_ret'] as num?)?.toDouble() ?? 0.0;
      retTax = (retRows.first['ret_tax'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {}
    final netOutputTax =
        (grossOutputTax - retTax).clamp(0.0, grossOutputTax).toDouble();
    final salesRevenue =
        (grossSalesRev - retRev - netOutputTax).clamp(0.0, double.infinity);

    // 7. True Cost of Goods Sold (prefer historical unit_cost_at_sale snapshot, net of good-stock sale returns)
    final cogsRows = await db.rawQuery(
      "SELECT SUM((si.quantity + COALESCE(si.bonus_quantity, 0)) * (CASE WHEN si.unit_multiplier > 0 THEN si.unit_multiplier ELSE 1.0 END) * "
      "(CASE WHEN COALESCE(si.unit_cost_at_sale, 0) > 0 THEN si.unit_cost_at_sale ELSE COALESCE(p.purchase_price, 0) END)) as cogs "
      "FROM sale_items si JOIN sales s ON si.sale_id = s.id LEFT JOIN products p ON si.product_id = p.id "
      "WHERE s.deleted_at IS NULL AND s.sale_status = 'final'",
    );
    final grossCogsTotal = (cogsRows.first['cogs'] as num?)?.toDouble() ?? 0.0;
    double returnedCogsTotal = 0.0;
    try {
      final retCogsRows = await db.rawQuery(
        'SELECT COALESCE(SUM(sri.quantity * (CASE WHEN sri.unit_multiplier > 0 THEN sri.unit_multiplier ELSE 1.0 END) * '
        '(CASE WHEN COALESCE(si.unit_cost_at_sale, 0) > 0 THEN si.unit_cost_at_sale ELSE COALESCE(p.purchase_price, 0) END)), 0) as ret_cogs '
        "FROM sale_return_items sri LEFT JOIN sale_items si ON sri.sale_item_id = si.id LEFT JOIN products p ON sri.product_id = p.id "
        "WHERE COALESCE(sri.is_damaged, 0) = 0 AND COALESCE(sri.destination, 'active') != 'damaged'",
      );
      returnedCogsTotal =
          (retCogsRows.first['ret_cogs'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {}
    final cogsTotal =
        (grossCogsTotal - returnedCogsTotal).clamp(0.0, double.infinity);

    // 7b. Net Inventory Shrinkage Loss (exclude increases, edit reconciliations, and damaged return quarantine)
    double shrinkageLoss = 0.0;
    try {
      final shrinkRows = await db.rawQuery(
        "SELECT COALESCE(SUM(MAX(0, total_amount - COALESCE(recovered_amount, 0))), 0.0) as net_loss "
        "FROM stock_adjustments "
        "WHERE LOWER(COALESCE(adjustment_type, 'normal')) NOT IN ('increase', 'addition', 'damaged_return_quarantine') "
        "AND COALESCE(location_name, '') != 'Damaged Stock Quarantine' "
        "AND COALESCE(ref_no, '') NOT LIKE 'ADJ-EDIT-%'",
      );
      shrinkageLoss = (shrinkRows.first['net_loss'] as num?)?.toDouble() ?? 0.0;
    } catch (_) {}

    // 8. Operating Expenses (subtracting expense refunds)
    final expRows = await db.rawQuery(
      "SELECT SUM(CASE WHEN COALESCE(is_refund, 0) = 1 THEN -amount ELSE amount END) as total_exp FROM expenses WHERE deleted_at IS NULL",
    );
    final expensesTotal =
        (expRows.first['total_exp'] as num?)?.toDouble() ?? 0.0;

    // 9. Total Assets (include supplier prepayments/advances)
    final totalAssets = openCash +
        bankTotal +
        accountsReceivable +
        supplierAdvances +
        inventoryValuation;

    // 10. Total Liabilities (include customer advances, unpaid accrued expenses & net output tax payable)
    final totalLiabilities =
        accountsPayable + customerAdvances + accruedExpenses + netOutputTax;

    // 10b. Nominal Journal Voucher accounts (non-bank/cash accounts posted via JVs)
    final jvNomRows = await db.rawQuery(
      "SELECT TRIM(COALESCE(contact_name, account_name, '')) as nom_name, "
      "SUM(CASE WHEN transaction_type = 'journal_debit' THEN amount ELSE 0 END) as dr_amt, "
      "SUM(CASE WHEN transaction_type = 'journal_credit' THEN amount ELSE 0 END) as cr_amt "
      "FROM payment_transactions "
      "WHERE transaction_type IN ('journal_debit', 'journal_credit') AND account_id IS NULL "
      "GROUP BY LOWER(TRIM(COALESCE(contact_name, account_name, '')))",
    );
    final nominalJournalAccounts = jvNomRows
        .where((r) => ((r['nom_name'] as String?) ?? '').isNotEmpty)
        .map((r) {
      final dr = (r['dr_amt'] as num?)?.toDouble() ?? 0.0;
      final cr = (r['cr_amt'] as num?)?.toDouble() ?? 0.0;
      return {
        'name': (r['nom_name'] as String).trim(),
        'debit': Money.round2(dr),
        'credit': Money.round2(cr),
        'balance': Money.round2(dr - cr),
      };
    }).toList();

    // 11. Gross & Net Profit = Net Revenue (Ex-Tax) - COGS - Expenses - Shrinkage
    final grossProfit = salesRevenue - cogsTotal;
    final netProfit = grossProfit - expensesTotal - shrinkageLoss;

    // 12. Owner Equity = Assets - Liabilities
    final equity = Money.round2(totalAssets - totalLiabilities);

    return {
      'cashInHand': openCash,
      'bankBalances': bankTotal,
      'accountsReceivable': accountsReceivable,
      'supplierAdvances': supplierAdvances,
      'inventoryValuation': inventoryValuation,
      'totalAssets': totalAssets,
      'accountsPayable': accountsPayable,
      'customerAdvances': customerAdvances,
      'accruedExpenses': accruedExpenses,
      'totalLiabilities': totalLiabilities,
      'salesRevenue': salesRevenue,
      'netSalesExTax': salesRevenue,
      'netOutputTax': netOutputTax,
      'costOfGoods': cogsTotal,
      'shrinkageLoss': shrinkageLoss,
      'operatingExpenses': expensesTotal,
      'grossProfit': grossProfit,
      'netProfit': netProfit,
      'ownerEquity': equity,
      'nominalJournalAccounts': nominalJournalAccounts,
    };
  }

  /// Posts a balanced double-entry Journal Voucher (JV)
  Future<int> addJournalVoucher({
    required String narration,
    required String debitAccount,
    required String creditAccount,
    required double amount,
    String? refNo,
  }) async {
    requirePermission('account.manage');
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('Journal voucher amount must be greater than zero.');
    }
    final cleanDebit = debitAccount.trim();
    final cleanCredit = creditAccount.trim();
    if (cleanDebit.isEmpty || cleanCredit.isEmpty) {
      throw ArgumentError('Both debit and credit accounts are required.');
    }
    if (cleanDebit.toLowerCase() == cleanCredit.toLowerCase()) {
      throw ArgumentError('Debit and credit accounts must be different.');
    }
    final nowStr = DateTime.now().toIso8601String();
    final voucherRef =
        refNo ?? 'JV-${DateTime.now().millisecondsSinceEpoch % 100000}';

    final resId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, nowStr);

      final debitAccRows = await txn.query(
        'payment_accounts',
        where: 'LOWER(TRIM(name)) = LOWER(TRIM(?))',
        whereArgs: [cleanDebit],
        limit: 1,
      );
      final creditAccRows = await txn.query(
        'payment_accounts',
        where: 'LOWER(TRIM(name)) = LOWER(TRIM(?))',
        whereArgs: [cleanCredit],
        limit: 1,
      );
      final debitAccId = debitAccRows.isNotEmpty
          ? (debitAccRows.first['id'] as num?)?.toInt()
          : null;
      final creditAccId = creditAccRows.isNotEmpty
          ? (creditAccRows.first['id'] as num?)?.toInt()
          : null;
      if (creditAccId != null) {
        await assertSufficientAccountBalance(
          txn,
          accountId: creditAccId,
          accountName: cleanCredit,
          requiredAmount: amount,
        );
      }

      // 1. Debit Entry
      await txn.insert('payment_transactions', {
        'transaction_type': 'journal_debit',
        'parent_id': 0,
        'contact_id': 0,
        'contact_name': cleanDebit,
        'payment_method': 'voucher',
        'amount': amount,
        if (debitAccId != null) 'account_id': debitAccId,
        'account_name': cleanDebit,
        'transaction_date': nowStr,
        'ref_no': voucherRef,
        'note': 'JV Debit: $narration (Credit to $cleanCredit)',
        'created_by': 'Accountant',
        'created_at': nowStr,
      });

      // 2. Credit Entry
      final creditId = await txn.insert('payment_transactions', {
        'transaction_type': 'journal_credit',
        'parent_id': 0,
        'contact_id': 0,
        'contact_name': cleanCredit,
        'payment_method': 'voucher',
        'amount': amount,
        if (creditAccId != null) 'account_id': creditAccId,
        'account_name': cleanCredit,
        'transaction_date': nowStr,
        'ref_no': voucherRef,
        'note': 'JV Credit: $narration (Debit to $cleanDebit)',
        'created_by': 'Accountant',
        'created_at': nowStr,
      });

      // 3. Update matching payment_accounts & open cash register if cash account
      if (debitAccId != null) {
        await txn.rawUpdate(
          'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
          [amount, debitAccId],
        );
        if ((debitAccRows.first['account_type'] as String? ?? '')
                .toLowerCase() ==
            'cash') {
          await txn.rawUpdate(
            "UPDATE cash_registers SET total_cash_in = COALESCE(total_cash_in, 0) + ? WHERE status = 'open'",
            [amount],
          );
        }
      }
      if (creditAccId != null) {
        await txn.rawUpdate(
          'UPDATE payment_accounts SET current_balance = current_balance - ? WHERE id = ?',
          [amount, creditAccId],
        );
        if ((creditAccRows.first['account_type'] as String? ?? '')
                .toLowerCase() ==
            'cash') {
          await txn.rawUpdate(
            "UPDATE cash_registers SET total_cash_out = COALESCE(total_cash_out, 0) + ? WHERE status = 'open'",
            [amount],
          );
        }
      }

      return creditId;
    });
    dbService.invalidateReportCache();
    return resId;
  }

  /// Retrieves all recorded double-entry Journal Vouchers
  Future<List<Map<String, dynamic>>> getJournalVouchers() async {
    final rows = await db.query(
      'payment_transactions',
      where: "transaction_type = 'journal_debit'",
      orderBy: 'id DESC',
    );
    final List<Map<String, dynamic>> vouchers = [];
    for (final r in rows) {
      final ref = r['ref_no'] as String? ?? '';
      // Find matching credit entry
      final crRows = await db.query(
        'payment_transactions',
        where: "transaction_type = 'journal_credit' AND ref_no = ?",
        whereArgs: [ref],
        limit: 1,
      );
      final crAccount = crRows.isNotEmpty
          ? (crRows.first['contact_name'] ??
              crRows.first['account_name'] ??
              'General')
          : 'General';
      final dateStr = (r['transaction_date'] as String? ?? '').split('T').first;
      final rawNote = r['note'] as String? ?? '';
      final narration = rawNote.replaceAll(RegExp(r'^JV Debit:\s*'), '');

      vouchers.add({
        'voucherNo': ref,
        'date': dateStr.isNotEmpty ? dateStr : 'Recent',
        'narration': narration.isNotEmpty ? narration : 'Journal Voucher',
        'debitAcc': r['contact_name'] ?? r['account_name'] ?? 'Debit Account',
        'creditAcc': crAccount,
        'amount': (r['amount'] as num?)?.toDouble() ?? 0.0,
      });
    }
    return vouchers;
  }

  // Parked / Suspended Sales

  Future<String> generateNextAccountTransferRef() async {
    final rows =
        await db.rawQuery('SELECT MAX(id) as max_id FROM account_transfers');
    final maxId = (rows.first['max_id'] as int?) ?? 0;
    return 'TRF-${DateTime.now().year}-${(maxId + 1).toString().padLeft(4, '0')}';
  }

  Future<List<PaymentAccount>> getPaymentAccounts(
      {bool activeOnly = false}) async {
    final rows = await db.query(
      'payment_accounts',
      where: activeOnly ? 'COALESCE(is_closed, 0) = 0' : null,
      orderBy: 'id ASC',
    );
    return rows.map((e) => PaymentAccount.fromMap(e)).toList();
  }

  Future<List<AccountTransaction>> getAccountTransactions({
    int? accountId,
    String? subType,
    int? transactionId,
  }) async {
    final whereParts = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (accountId != null && accountId > 0) {
      whereParts.add('account_id = ?');
      args.add(accountId);
    }
    if (subType != null && subType.trim().isNotEmpty) {
      whereParts.add('LOWER(sub_type) = ?');
      args.add(subType.trim().toLowerCase());
    }
    if (transactionId != null && transactionId > 0) {
      whereParts.add('transaction_id = ?');
      args.add(transactionId);
    }
    final rows = await db.query(
      'account_transactions',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'operation_date DESC, id DESC',
    );
    return rows.map((e) => AccountTransaction.fromMap(e)).toList();
  }

  Future<int> addPaymentAccount(PaymentAccount account) async {
    requirePermission('account.manage');
    return await db.insert('payment_accounts', account.toMap());
  }

  Future<List<AccountTransfer>> getAccountTransfers() async {
    final rows = await db.query('account_transfers', orderBy: 'id DESC');
    return rows.map((e) => AccountTransfer.fromMap(e)).toList();
  }

  Future<int> transferAccountFunds(AccountTransfer transfer) async {
    requirePermission('account.manage');
    if (!transfer.amount.isFinite || transfer.amount <= 0) {
      throw ArgumentError('Transfer amount must be greater than zero.');
    }
    if (transfer.fromAccountId == transfer.toAccountId) {
      throw ArgumentError('Source and destination accounts must be different.');
    }
    final resId = await db.transaction((txn) async {
      await enforceFiscalLock(txn, transfer.date);
      await assertSufficientAccountBalance(
        txn,
        accountId: transfer.fromAccountId,
        accountName: transfer.fromAccountName,
        requiredAmount: transfer.amount,
      );
      final fromRows = await txn.query('payment_accounts',
          columns: ['account_type'],
          where: 'id = ?',
          whereArgs: [transfer.fromAccountId],
          limit: 1);
      final toRows = await txn.query('payment_accounts',
          columns: ['account_type'],
          where: 'id = ?',
          whereArgs: [transfer.toAccountId],
          limit: 1);

      final transferId =
          await txn.insert('account_transfers', transfer.toMap());

      // Deduct from sender account
      await txn.rawUpdate(
        'UPDATE payment_accounts SET current_balance = current_balance - ? WHERE id = ?',
        [transfer.amount, transfer.fromAccountId],
      );
      if (fromRows.isNotEmpty &&
          (fromRows.first['account_type'] as String? ?? '').toLowerCase() ==
              'cash') {
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_cash_out = COALESCE(total_cash_out, 0) + ? WHERE status = 'open'",
          [transfer.amount],
        );
      }

      // Add to receiver account
      await txn.rawUpdate(
        'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
        [transfer.amount, transfer.toAccountId],
      );
      if (toRows.isNotEmpty &&
          (toRows.first['account_type'] as String? ?? '').toLowerCase() ==
              'cash') {
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_cash_in = COALESCE(total_cash_in, 0) + ? WHERE status = 'open'",
          [transfer.amount],
        );
      }

      // Queue for live MySQL sync
      await txn.insert('sync_queue', {
        'entity_type': 'account_transfer',
        'entity_id': transferId.toString(),
        'action': 'create',
        'payload_json': jsonEncode(transfer.toMap()..['id'] = transferId),
        'status': 'pending',
        'retry_count': 0,
        'created_at': DateTime.now().toIso8601String(),
      });

      return transferId;
    });
    dbService.invalidateReportCache();
    return resId;
  }

  /// Reverses and deletes an inter-account fund transfer
  Future<bool> deleteAccountTransfer(int transferId) async {
    requirePermission('account.manage');
    final deleted = await db.transaction((txn) async {
      final rows = await txn.query('account_transfers',
          where: 'id = ?', whereArgs: [transferId], limit: 1);
      if (rows.isEmpty) return false;
      final transfer = AccountTransfer.fromMap(rows.first);
      await enforceFiscalLock(txn, transfer.date);
      await assertSufficientAccountBalance(
        txn,
        accountId: transfer.toAccountId,
        accountName: transfer.toAccountName,
        requiredAmount: transfer.amount,
      );

      final fromRows = await txn.query('payment_accounts',
          columns: ['account_type'],
          where: 'id = ?',
          whereArgs: [transfer.fromAccountId],
          limit: 1);
      final toRows = await txn.query('payment_accounts',
          columns: ['account_type'],
          where: 'id = ?',
          whereArgs: [transfer.toAccountId],
          limit: 1);

      // Restore sender balance (add back)
      await txn.rawUpdate(
        'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
        [transfer.amount, transfer.fromAccountId],
      );
      if (fromRows.isNotEmpty &&
          (fromRows.first['account_type'] as String? ?? '').toLowerCase() ==
              'cash') {
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_cash_out = MAX(0, COALESCE(total_cash_out, 0) - ?) WHERE status = 'open'",
          [transfer.amount],
        );
      }

      // Restore receiver balance (subtract back)
      await txn.rawUpdate(
        'UPDATE payment_accounts SET current_balance = current_balance - ? WHERE id = ?',
        [transfer.amount, transfer.toAccountId],
      );
      if (toRows.isNotEmpty &&
          (toRows.first['account_type'] as String? ?? '').toLowerCase() ==
              'cash') {
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_cash_in = MAX(0, COALESCE(total_cash_in, 0) - ?) WHERE status = 'open'",
          [transfer.amount],
        );
      }

      await txn.delete('account_transfers',
          where: 'id = ?', whereArgs: [transferId]);

      await txn.insert('sync_queue', {
        'entity_type': 'account_transfer',
        'entity_id': transferId.toString(),
        'action': 'delete',
        'payload_json':
            jsonEncode({'id': transferId, 'ref_no': transfer.refNo}),
        'status': 'pending',
        'retry_count': 0,
        'created_at': DateTime.now().toIso8601String(),
      });

      return true;
    });
    if (deleted) dbService.invalidateReportCache();
    return deleted;
  }

  /// Deposit funds into a payment account (e.g. capital injection, bank interest, cash top-up)
  Future<int> depositToAccount({
    required int accountId,
    required double amount,
    required String note,
    String paymentMethod = 'cash',
  }) async {
    requirePermission('account.manage');
    if (!amount.isFinite || amount <= 0) {
      throw ArgumentError('Deposit amount must be greater than zero.');
    }
    final resId = await db.transaction((txn) async {
      final nowDateStr =
          DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now());
      await enforceFiscalLock(txn, nowDateStr);
      final accRows = await txn.query('payment_accounts',
          where: 'id = ?', whereArgs: [accountId], limit: 1);
      final accName = accRows.isNotEmpty
          ? (accRows.first['name'] as String? ?? 'Account')
          : 'Account';
      final accType = accRows.isNotEmpty
          ? (accRows.first['account_type'] as String? ?? '').toLowerCase()
          : '';

      // Increment account balance
      await txn.rawUpdate(
        'UPDATE payment_accounts SET current_balance = current_balance + ? WHERE id = ?',
        [amount, accountId],
      );
      if (accType == 'cash') {
        await txn.rawUpdate(
          "UPDATE cash_registers SET total_cash_in = COALESCE(total_cash_in, 0) + ? WHERE status = 'open'",
          [amount],
        );
      }

      final ref = 'DEP-${DateTime.now().millisecondsSinceEpoch % 1000000}';

      // Record in payment_transactions table
      final txnId = await txn.insert('payment_transactions', {
        'transaction_type': 'deposit',
        'ref_no': ref,
        'amount': amount,
        'contact_id': null,
        'contact_name': 'Bank Deposit / Self',
        'payment_method': paymentMethod,
        'account_id': accountId,
        'account_name': accName,
        'transaction_date':
            DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now()),
        'note': note.isNotEmpty ? note : 'Deposit to $accName',
        'created_at': DateTime.now().toIso8601String(),
      });

      // Queue for live MySQL sync
      await txn.insert('sync_queue', {
        'entity_type': 'deposit',
        'entity_id': txnId.toString(),
        'action': 'create',
        'payload_json': jsonEncode({
          'account_id': accountId,
          'account_name': accName,
          'amount': amount,
          'payment_method': paymentMethod,
          'ref_no': ref,
          'note': note,
        }),
        'status': 'pending',
        'retry_count': 0,
        'created_at': DateTime.now().toIso8601String(),
      });

      return txnId;
    });
    dbService.invalidateReportCache();
    return resId;
  }

  // Cash Register

  // ===================== ANNUAL CLOSING =====================
  Future<List<FinancialYear>> getFinancialYears() async {
    final rows = await db.query('financial_years', orderBy: 'id DESC');
    return rows.map((r) => FinancialYear.fromMap(r)).toList();
  }

  Future<int> closeFinancialYear(FinancialYear fy) async {
    requirePermission('fiscal.close');
    return await db.transaction((txn) async {
      final lockDate = fy.endDate.trim().length >= 10
          ? fy.endDate.trim().substring(0, 10)
          : DateFormat('yyyy-MM-dd').format(DateTime.now());

      // Guard against duplicate closing of the same title or overlapping end date
      final dupRows = await txn.query(
        'financial_years',
        where: 'year_name = ? OR end_date >= ?',
        whereArgs: [fy.yearTitle, lockDate],
        limit: 1,
      );
      if (dupRows.isNotEmpty) {
        throw StateError(
          'Financial year "${fy.yearTitle}" (or a period ending on/after $lockDate) has already been closed.',
        );
      }

      final id = await txn.insert('financial_years', fy.toMap());

      // Post closing Retained Earnings carry-forward double entry
      if (fy.netProfit.abs() > 0.005) {
        final carryAmt = Money.round2(fy.netProfit.abs());
        final isProfit = fy.netProfit > 0;
        final debitAcct =
            isProfit ? 'Closing Income Summary' : 'Retained Earnings';
        final creditAcct =
            isProfit ? 'Retained Earnings' : 'Closing Income Summary';
        final nowStr = DateTime.now().toIso8601String();
        final ref = 'FYC-$id';
        await txn.insert('payment_transactions', {
          'transaction_type': 'journal_debit',
          'parent_id': id,
          'contact_id': 0,
          'contact_name': debitAcct,
          'payment_method': 'voucher',
          'amount': carryAmt,
          'account_name': debitAcct,
          'transaction_date': lockDate,
          'ref_no': ref,
          'note': 'Year-End Retained Earnings Closing (${fy.yearTitle})',
          'created_by': fy.closedBy.isNotEmpty ? fy.closedBy : 'System',
          'created_at': nowStr,
        });
        await txn.insert('payment_transactions', {
          'transaction_type': 'journal_credit',
          'parent_id': id,
          'contact_id': 0,
          'contact_name': creditAcct,
          'payment_method': 'voucher',
          'amount': carryAmt,
          'account_name': creditAcct,
          'transaction_date': lockDate,
          'ref_no': ref,
          'note': 'Year-End Retained Earnings Closing (${fy.yearTitle})',
          'created_by': fy.closedBy.isNotEmpty ? fy.closedBy : 'System',
          'created_at': nowStr,
        });
      }

      // Compute next fiscal start date from configured financial_year_start_month
      final bsRows = await txn.query(
        'business_settings',
        columns: ['financial_year_start_month'],
        orderBy: 'id DESC',
        limit: 1,
      );
      final rawMonth = bsRows.isNotEmpty
          ? (bsRows.first['financial_year_start_month'] as String? ?? 'January')
              .trim()
              .toLowerCase()
          : 'january';
      const monthMap = {
        'january': 1,
        'february': 2,
        'march': 3,
        'april': 4,
        'may': 5,
        'june': 6,
        'july': 7,
        'august': 8,
        'september': 9,
        'october': 10,
        'november': 11,
        'december': 12,
      };
      final startMonth = monthMap[rawMonth] ?? 1;
      final endDt = DateTime.tryParse(lockDate) ?? DateTime.now();
      final nextDay = endDt.add(const Duration(days: 1));
      final nextStartDt = nextDay.month == startMonth && nextDay.day == 1
          ? nextDay
          : DateTime(
              endDt.month >= startMonth ? endDt.year + 1 : endDt.year,
              startMonth,
              1,
            );
      final nextStartIso = DateFormat('yyyy-MM-dd').format(nextStartDt);

      await txn.rawUpdate(
        'UPDATE business_settings SET start_date = ?, fiscal_lock_date = ?',
        [nextStartIso, lockDate],
      );
      return id;
    });
  }

  /// Reconciles every payment account's stored `current_balance` with its
  /// live statement ledger (`openingBalance + totalInflow - totalOutflow`).
  /// Returns the number of accounts updated.
  Future<int> reconcilePaymentAccountsFromLedger() async {
    requirePermission('account.manage');
    final accounts = await getPaymentAccounts();
    final updates = <({
      int id,
      String name,
      double oldBalance,
      double newBalance,
    })>[];

    for (final acc in accounts) {
      final accId = acc.id;
      if (accId == null) continue;
      final stmt = await getPaymentAccountStatement(
        accountId: accId,
        accountName: acc.name,
      );
      final expected = Money.round2(
        (stmt['closingBalance'] as num?)?.toDouble() ?? acc.openingBalance,
      );
      if (Money.toPaisa(acc.currentBalance) != Money.toPaisa(expected)) {
        updates.add((
          id: accId,
          name: acc.name,
          oldBalance: acc.currentBalance,
          newBalance: expected,
        ));
      }
    }

    if (updates.isEmpty) return 0;

    await db.transaction((txn) async {
      for (final u in updates) {
        await txn.update(
          'payment_accounts',
          {'current_balance': u.newBalance},
          where: 'id = ?',
          whereArgs: [u.id],
        );
      }
    });

    for (final u in updates) {
      await recordActivity(
        action: 'reconciled_balance',
        entityType: 'payment_account',
        entityId: u.id,
        oldValues: {'name': u.name, 'current_balance': u.oldBalance},
        newValues: {'name': u.name, 'current_balance': u.newBalance},
      );
    }

    dbService.invalidateReportCache();
    return updates.length;
  }

  /// Allows an authorized manager/admin to manually correct or reset a payment
  /// account's opening and current balances (for example, to clear negative
  /// overdraft drift or set actual bank cash on hand).
  Future<void> updatePaymentAccountBalances({
    required int accountId,
    required double openingBalance,
    required double currentBalance,
    String note = '',
  }) async {
    requirePermission('account.manage');
    if (!openingBalance.isFinite || !currentBalance.isFinite) {
      throw ArgumentError(
          'Opening and current balances must be valid numbers.');
    }
    final cleanOpening = Money.round2(openingBalance);
    final cleanCurrent = Money.round2(currentBalance);

    late final double oldOpening;
    late final double oldCurrent;
    late final String accName;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'payment_accounts',
        where: 'id = ?',
        whereArgs: [accountId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Payment account #$accountId not found.');
      }
      final row = rows.first;
      oldOpening = (row['opening_balance'] as num?)?.toDouble() ?? 0.0;
      oldCurrent = (row['current_balance'] as num?)?.toDouble() ?? 0.0;
      accName = row['name'] as String? ?? 'Account';

      await txn.update(
        'payment_accounts',
        {
          'opening_balance': cleanOpening,
          'current_balance': cleanCurrent,
        },
        where: 'id = ?',
        whereArgs: [accountId],
      );
    });

    await recordActivity(
      action: 'adjusted_balance',
      entityType: 'payment_account',
      entityId: accountId,
      oldValues: {
        'name': accName,
        'opening_balance': oldOpening,
        'current_balance': oldCurrent,
      },
      newValues: {
        'name': accName,
        'opening_balance': cleanOpening,
        'current_balance': cleanCurrent,
        if (note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    dbService.invalidateReportCache();
  }
}
