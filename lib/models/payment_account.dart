/// Payment Account (Bank account, Cash in Hand, Mobile Wallet, Merchant POS)
class PaymentAccount {
  final int? id;
  final String name;
  final String accountNumber;
  final String accountType; // 'cash', 'bank', 'pos_terminal', 'mobile_wallet'
  final double openingBalance;
  final double currentBalance;
  final String note;
  final bool isClosed;

  PaymentAccount({
    this.id,
    required this.name,
    this.accountNumber = '',
    this.accountType = 'bank',
    this.openingBalance = 0.0,
    required this.currentBalance,
    this.note = '',
    this.isClosed = false,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'account_number': accountNumber,
        'account_type': accountType,
        'opening_balance': openingBalance,
        'current_balance': currentBalance,
        'note': note,
        'is_closed': isClosed ? 1 : 0,
      };

  factory PaymentAccount.fromMap(Map<String, dynamic> map) => PaymentAccount(
        id: map['id'] as int?,
        name: map['name'] as String,
        accountNumber: map['account_number'] as String? ?? '',
        accountType: map['account_type'] as String? ?? 'bank',
        openingBalance: (map['opening_balance'] as num?)?.toDouble() ?? 0.0,
        currentBalance: (map['current_balance'] as num?)?.toDouble() ?? 0.0,
        note: map['note'] as String? ?? '',
        isClosed: ((map['is_closed'] as num?)?.toInt() ?? 0) == 1,
      );
}

/// Double-entry Debit / Credit ledger entry for Payment Accounts (Ultimate POS parity)
class AccountTransaction {
  final int? id;
  final int accountId;
  final String type; // 'debit' | 'credit'
  final String
      subType; // 'purchase', 'purchase_return', 'sell', 'expense', 'fund_transfer', 'deposit', 'opening_balance'
  final double amount;
  final String refNo;
  final String operationDate;
  final String note;
  final int? transactionId;
  final int? transactionPaymentId;
  final int? transferTransactionId;
  final String createdBy;
  final String? deletedAt;
  final String createdAt;

  const AccountTransaction({
    this.id,
    required this.accountId,
    required this.type,
    required this.subType,
    required this.amount,
    this.refNo = '',
    required this.operationDate,
    this.note = '',
    this.transactionId,
    this.transactionPaymentId,
    this.transferTransactionId,
    this.createdBy = 'System',
    this.deletedAt,
    required this.createdAt,
  });

  bool get isDebit => type.toLowerCase() == 'debit';
  bool get isCredit => type.toLowerCase() == 'credit';

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'account_id': accountId,
        'type': type,
        'sub_type': subType,
        'amount': amount,
        'ref_no': refNo,
        'operation_date': operationDate,
        'note': note,
        'transaction_id': transactionId,
        'transaction_payment_id': transactionPaymentId,
        'transfer_transaction_id': transferTransactionId,
        'created_by': createdBy,
        'deleted_at': deletedAt,
        'created_at': createdAt,
      };

  factory AccountTransaction.fromMap(Map<String, dynamic> map) =>
      AccountTransaction(
        id: (map['id'] as num?)?.toInt(),
        accountId: (map['account_id'] as num?)?.toInt() ?? 0,
        type: (map['type'] as String? ?? 'debit').toLowerCase(),
        subType: (map['sub_type'] as String? ?? 'purchase').toLowerCase(),
        amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
        refNo: map['ref_no'] as String? ?? '',
        operationDate: map['operation_date'] as String? ?? '',
        note: map['note'] as String? ?? '',
        transactionId: (map['transaction_id'] as num?)?.toInt(),
        transactionPaymentId: (map['transaction_payment_id'] as num?)?.toInt(),
        transferTransactionId:
            (map['transfer_transaction_id'] as num?)?.toInt(),
        createdBy: map['created_by'] as String? ?? 'System',
        deletedAt: map['deleted_at'] as String?,
        createdAt: map['created_at'] as String? ?? '',
      );
}

/// Fund Transfer between Payment Accounts
class AccountTransfer {
  final int? id;
  final int fromAccountId;
  final String fromAccountName;
  final int toAccountId;
  final String toAccountName;
  final double amount;
  final String date;
  final String refNo;
  final String note;

  AccountTransfer({
    this.id,
    required this.fromAccountId,
    required this.fromAccountName,
    required this.toAccountId,
    required this.toAccountName,
    required this.amount,
    required this.date,
    required this.refNo,
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'from_account_id': fromAccountId,
        'from_account_name': fromAccountName,
        'to_account_id': toAccountId,
        'to_account_name': toAccountName,
        'amount': amount,
        'date': date,
        'ref_no': refNo,
        'note': note,
      };

  factory AccountTransfer.fromMap(Map<String, dynamic> map) => AccountTransfer(
        id: map['id'] as int?,
        fromAccountId: map['from_account_id'] as int,
        fromAccountName: map['from_account_name'] as String,
        toAccountId: map['to_account_id'] as int,
        toAccountName: map['to_account_name'] as String,
        amount: (map['amount'] as num).toDouble(),
        date: map['date'] as String,
        refNo: map['ref_no'] as String? ?? '',
        note: map['note'] as String? ?? '',
      );
}
