import 'dart:convert';
import 'sale.dart';
import 'sale_item.dart';

/// Sales Return Model
class SaleReturn {
  /// Computes the exact net refundable unit price for [item] on [sale],
  /// prorating line discounts, invoice-level order/loyalty discounts, and tax
  /// (excluding shipping charges).
  static double calculateLineRefundableUnitPrice(
    Sale sale,
    SaleItem item,
    List<SaleItem> allItems,
  ) {
    if (item.quantity <= 0) return item.unitPrice;
    final lineNet = item.subtotal > 0
        ? item.subtotal
        : ((item.unitPrice * item.quantity) - item.discount)
            .clamp(0.0, double.infinity);

    final positiveItemsNet =
        allItems.where((it) => it.quantity > 0).fold<double>(0.0, (sum, it) {
      final net = it.subtotal > 0
          ? it.subtotal
          : ((it.unitPrice * it.quantity) - it.discount)
              .clamp(0.0, double.infinity);
      return sum + net;
    });
    final itemsNetSum = positiveItemsNet > 0 ? positiveItemsNet : sale.subtotal;
    final lineShare =
        itemsNetSum > 0 ? (lineNet / itemsNetSum).clamp(0.0, 1.0) : 0.0;

    final allocatedOrderDisc = sale.discount * lineShare;
    final lineAfterAllDisc =
        (lineNet - allocatedOrderDisc).clamp(0.0, double.infinity);

    final sumItemTaxes = allItems
        .where((it) => it.quantity > 0)
        .fold<double>(0.0, (sum, it) => sum + it.taxAmount);
    final allocatedTax =
        (sumItemTaxes > 0 && (sumItemTaxes - sale.taxAmount).abs() <= 0.05)
            ? item.taxAmount
            : (sale.taxAmount * lineShare);

    final rawRefundableTotal = item.taxInclusive
        ? lineAfterAllDisc
        : (lineAfterAllDisc + allocatedTax);
    // On exchange invoices (containing negative return lines), totalAmount is net of
    // those returned items; restore the exchange credit so positive items retain their
    // true paid value while still enforcing order-level discounts and shipping exclusions.
    final negativeExchangeCredit =
        allItems.where((it) => it.quantity < 0).fold<double>(0.0, (sum, it) {
      final lineCredit =
          it.subtotal.abs() + (it.taxInclusive ? 0.0 : it.taxAmount.abs());
      return sum + lineCredit;
    });
    final invoiceMaxExShipping =
        (sale.totalAmount - sale.shipping + negativeExchangeCredit)
            .clamp(0.0, double.infinity);
    final lineRefundableTotal =
        rawRefundableTotal.clamp(0.0, invoiceMaxExShipping);
    return double.parse(
        (lineRefundableTotal / item.quantity).toStringAsFixed(4));
  }

  final int? id;
  final String returnNo;
  final int? saleId;
  final String invoiceNo;
  final int? customerId;
  final String customerName;
  final String date;
  final double totalAmount;
  final double refundAmount;
  final String refundStatus; // 'completed', 'pending'
  final String paymentMethod; // 'cash', 'credit_note', 'bank'
  final String reason;
  final String note;
  final String representativeName;
  final String createdBy;
  final List<SaleReturnItem> items;

  SaleReturn({
    this.id,
    required this.returnNo,
    this.saleId,
    required this.invoiceNo,
    this.customerId,
    required this.customerName,
    required this.date,
    required this.totalAmount,
    required this.refundAmount,
    this.refundStatus = 'completed',
    this.paymentMethod = 'cash',
    this.reason = 'Customer Return',
    this.note = '',
    this.representativeName = '',
    this.createdBy = 'Admin',
    this.items = const [],
  });

  String get refNo => returnNo;

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'ref_no': returnNo,
        'sale_id': saleId ?? 0,
        'invoice_no': invoiceNo,
        'customer_id': customerId,
        'customer_name': customerName,
        'date': date,
        'total_amount': totalAmount,
        'refund_amount': refundAmount,
        'status': refundStatus,
        'refund_method': paymentMethod,
        'reason': reason,
        'note': note,
        'representative_name': representativeName,
        'created_by': createdBy,
        'items_json': jsonEncode(items.map((i) => i.toMap()).toList()),
      };

  factory SaleReturn.fromMap(Map<String, dynamic> map,
          {List<SaleReturnItem> items = const []}) =>
      SaleReturn(
        id: map['id'] as int?,
        returnNo: (map['return_no'] ?? map['ref_no']) as String? ?? '',
        saleId: map['sale_id'] as int?,
        invoiceNo: map['invoice_no'] as String? ?? '',
        customerId: map['customer_id'] as int?,
        customerName: map['customer_name'] as String? ?? '',
        date: map['date'] as String? ?? '',
        totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
        refundAmount: (map['refund_amount'] as num?)?.toDouble() ?? 0.0,
        refundStatus:
            (map['refund_status'] ?? map['status']) as String? ?? 'completed',
        paymentMethod:
            (map['payment_method'] ?? map['refund_method']) as String? ??
                'cash',
        reason: map['reason'] as String? ?? '',
        note: map['note'] as String? ?? '',
        representativeName: map['representative_name'] as String? ?? '',
        createdBy: map['created_by'] as String? ?? 'Admin',
        items: items,
      );
}

class SaleReturnItem {
  final int? id;
  final int returnId;
  final int? saleItemId;
  final int productId;
  final int? variationId;
  final String? variationName;
  final String productName;
  final String sku;
  final String batchNumber;
  final double quantity;
  final double unitMultiplier;
  final double unitPrice;
  final double subtotal;
  final bool isDamaged;
  final String destination; // 'active' or 'damaged'

  SaleReturnItem({
    this.id,
    required this.returnId,
    this.saleItemId,
    required this.productId,
    this.variationId,
    this.variationName,
    required this.productName,
    this.sku = '',
    this.batchNumber = '',
    required this.quantity,
    this.unitMultiplier = 1.0,
    required this.unitPrice,
    required this.subtotal,
    this.isDamaged = false,
    this.destination = 'active',
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'return_id': returnId,
        if (saleItemId != null) 'sale_item_id': saleItemId,
        'product_id': productId,
        if (variationId != null) 'variation_id': variationId,
        if (variationName != null && variationName!.isNotEmpty)
          'variation_name': variationName,
        'product_name': productName,
        'sku': sku,
        'batch_number': batchNumber,
        'quantity': quantity,
        'unit_multiplier': unitMultiplier,
        'unit_price': unitPrice,
        'subtotal': subtotal,
        'is_damaged': isDamaged ? 1 : 0,
        'destination': destination,
      };

  factory SaleReturnItem.fromMap(Map<String, dynamic> map) => SaleReturnItem(
        id: map['id'] as int?,
        returnId: map['return_id'] as int? ?? 0,
        saleItemId: map['sale_item_id'] as int?,
        productId: map['product_id'] as int? ?? 0,
        variationId: map['variation_id'] as int?,
        variationName: (map['variation_name'] as String?)?.isNotEmpty == true
            ? map['variation_name'] as String
            : null,
        productName: map['product_name'] as String? ?? '',
        sku: map['sku'] as String? ?? '',
        batchNumber: map['batch_number'] as String? ?? '',
        quantity: (map['quantity'] as num?)?.toDouble() ?? 0.0,
        unitMultiplier: (map['unit_multiplier'] as num?)?.toDouble() ?? 1.0,
        unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0.0,
        subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0.0,
        isDamaged: (map['is_damaged'] == 1 || map['is_damaged'] == true),
        destination: map['destination'] as String? ??
            ((map['is_damaged'] == 1 || map['is_damaged'] == true)
                ? 'damaged'
                : 'active'),
      );
}
