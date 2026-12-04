import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/pdf_export_service.dart';
import '../../utils/currency_formatter.dart';
import '../../widgets/app_toast.dart';

/// Full-screen Purchase & Goods Receipt Detail View.
/// Displays complete supplier, order, payment, shipping, line-item,
/// and financial breakdown details with PDF/Print/Copy actions.
class PurchaseDetailScreen extends StatefulWidget {
  final Purchase purchase;
  final BusinessSettings settings;
  final VoidCallback? onEdit;
  final VoidCallback? onBack;

  const PurchaseDetailScreen({
    super.key,
    required this.purchase,
    required this.settings,
    this.onEdit,
    this.onBack,
  });

  @override
  State<PurchaseDetailScreen> createState() => _PurchaseDetailScreenState();
}

class _PurchaseDetailScreenState extends State<PurchaseDetailScreen> {
  String _paperSize = 'A4 Sheet'; // 'A4 Sheet', '80mm Thermal'
  Contact? _supplier;
  PaymentAccount? _paymentAccount;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _loadRelatedDetails();
  }

  Future<void> _loadRelatedDetails() async {
    try {
      final db = await DatabaseService.initialize();
      Contact? sup;
      PaymentAccount? acc;
      if (widget.purchase.supplierId != null) {
        sup = await db.getContactById(widget.purchase.supplierId!);
      }
      if (widget.purchase.paymentAccountId != null) {
        final accounts = await db.getPaymentAccounts();
        acc = accounts
            .where((a) => a.id == widget.purchase.paymentAccountId)
            .firstOrNull;
      }
      if (mounted) {
        setState(() {
          _supplier = sup;
          _paymentAccount = acc;
        });
      }
    } catch (_) {
      // Non-fatal: fallback to fields already stored on Purchase
    }
  }

  String _generatePlainText() {
    final currency = widget.settings.currencySymbol;
    final p = widget.purchase;
    final items = p.getItems();
    final buffer = StringBuffer();

    buffer.writeln(
        '========================================================================');
    buffer.writeln(
        '                     PURCHASE VOUCHER / GOODS RECEIPT                   ');
    buffer.writeln(widget.settings.businessName.toUpperCase());
    buffer.writeln('Branch: ${p.locationName}');
    buffer.writeln(
        '------------------------------------------------------------------------');
    buffer.writeln('PO NUMBER:   ${p.refNo}           DATE: ${p.purchaseDate}');
    buffer.writeln('SUPPLIER:    ${p.supplierName}');
    if (p.representativeName.trim().isNotEmpty) {
      buffer.writeln('SUPPLIER REP: ${p.representativeName.trim()}');
    }
    if (_supplier != null && _supplier!.phone.isNotEmpty) {
      buffer.writeln('PHONE:       ${_supplier!.phone}');
    }
    buffer.writeln(
        'STATUS:      ${p.status.toUpperCase()}      PAYMENT: ${p.paymentStatus.toUpperCase()}');
    buffer.writeln('METHOD:      ${p.paymentMethod.toUpperCase()}');
    buffer.writeln(
        '------------------------------------------------------------------------');
    buffer.writeln(
        'ITEM DESCRIPTION                     QTY       UNIT COST       SUBTOTAL');
    buffer.writeln(
        '------------------------------------------------------------------------');

    for (final item in items) {
      final name = (item['product_name'] ?? 'Product').toString();
      final pName =
          name.length > 32 ? name.substring(0, 32) : name.padRight(32);
      final qty = ((item['quantity'] as num?)?.toDouble() ?? 1.0)
          .toStringAsFixed(1)
          .padLeft(8);
      final cost = CurrencyFormatter.exact(
              (((item['purchase_price'] as num?)?.toDouble() ?? 0.0))
                  .toDouble(),
              currency: currency)
          .padLeft(14);
      final sub = CurrencyFormatter.exact(
              (((item['subtotal'] as num?)?.toDouble() ?? 0.0)).toDouble(),
              currency: currency)
          .padLeft(14);
      buffer.writeln('$pName $qty $cost $sub');
    }

    buffer.writeln(
        '------------------------------------------------------------------------');
    if (p.discountAmount > 0) {
      buffer.writeln(
          'ORDER DISCOUNT:           -${CurrencyFormatter.exact((p.discountAmount).toDouble(), currency: currency)}');
    }
    if (p.taxAmount > 0) {
      buffer.writeln(
          'PURCHASE TAX:             +${CurrencyFormatter.exact((p.taxAmount).toDouble(), currency: currency)}');
    }
    if (p.shippingCharges > 0) {
      buffer.writeln(
          'SHIPPING / FREIGHT:       +${CurrencyFormatter.exact((p.shippingCharges).toDouble(), currency: currency)}');
    }
    if (p.additionalExpenses > 0) {
      buffer.writeln(
          'ADDITIONAL EXPENSES:      +${CurrencyFormatter.exact((p.additionalExpenses).toDouble(), currency: currency)}');
    }
    buffer.writeln(
        'TOTAL PURCHASE AMOUNT:    ${CurrencyFormatter.exact((p.totalAmount).toDouble(), currency: currency)}');
    buffer.writeln(
        'AMOUNT PAID TO SUPPLIER:  ${CurrencyFormatter.exact((p.paidAmount).toDouble(), currency: currency)}');
    if (p.dueAmount > 0) {
      buffer.writeln(
          'PAYABLE BALANCE DUE:      ${CurrencyFormatter.exact((p.dueAmount).toDouble(), currency: currency)}');
    }
    if (p.note.isNotEmpty) {
      buffer.writeln('NOTES: ${p.note}');
    }
    buffer.writeln(
        '========================================================================');
    buffer.writeln('Authorized Store Receiving Officer: ___________________');
    return buffer.toString();
  }

  Future<void> _exportOrPrintPdf({required bool isPrint}) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final messenger = AppToast.of(context);
      final p = widget.purchase;
      final bytes = await PdfExportService.generatePurchasePdf(
        purchase: p,
        settings: widget.settings,
      );
      final file = await PdfExportService.savePdfFile(
        bytes,
        'Purchase_${p.refNo}',
      );
      await PdfExportService.openPdfFile(file);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isPrint
                ? 'Purchase voucher ${p.refNo} PDF opened for printing!'
                : 'Purchase PDF saved: ${file.path}',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Color _statusBg(String status) => switch (status.toLowerCase()) {
        'received' => const Color(0xFFDCFCE7),
        'pending' => const Color(0xFFFEF3C7),
        _ => const Color(0xFFE0E7FF),
      };

  Color _statusFg(String status) => switch (status.toLowerCase()) {
        'received' => const Color(0xFF166534),
        'pending' => const Color(0xFF92400E),
        _ => const Color(0xFF3730A3),
      };

  Color _paymentColor(String paymentStatus) =>
      switch (paymentStatus.toLowerCase()) {
        'paid' => const Color(0xFF16A34A),
        'partial' => const Color(0xFFD97706),
        _ => const Color(0xFFDC2626),
      };

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;
    final p = widget.purchase;
    final items = p.getItems();
    final isThermal = _paperSize == '80mm Thermal';

    final itemsSubtotal = items.fold<double>(
      0.0,
      (sum, it) => sum + ((it['subtotal'] as num?)?.toDouble() ?? 0.0),
    );
    final hasAnyExtras = p.discountAmount > 0 ||
        p.taxAmount > 0 ||
        p.shippingCharges > 0 ||
        p.additionalExpenses > 0;

    final bgColor = isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
    final cardColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subTextColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        foregroundColor: Colors.white,
        elevation: 0,
        leadingWidth: 64,
        leading: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
          child: Material(
            color: const Color(0xFF004EEB),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            child: IconButton(
              icon: const Icon(
                Icons.arrow_back_rounded,
                size: 20,
                color: Colors.white,
              ),
              tooltip: PosLocalization.tr('Back'),
              onPressed: () {
                if (widget.onBack != null) {
                  widget.onBack!();
                } else if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
            ),
          ),
        ),
        titleSpacing: 4,
        title: Row(
          children: [
            const Icon(Icons.receipt_long_rounded,
                color: Color(0xFF38BDF8), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${PosLocalization.tr('Purchase Details')} • ${p.refNo}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${p.supplierName} • ${widget.settings.formatStoredDateTime(p.purchaseDate)}',
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // Format toggle
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: const Color(0xFF334155),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _formatBtn('A4 Sheet'),
                  _formatBtn('80mm Thermal'),
                ],
              ),
            ),
          ),
          if (widget.onEdit != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFF475569)),
                ),
                onPressed: () {
                  if (widget.onBack != null) {
                    widget.onBack!();
                  } else {
                    Navigator.of(context).pop();
                  }
                  widget.onEdit!();
                },
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: Text(PosLocalization.tr('Edit')),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFF475569)),
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _generatePlainText()));
                AppToast.of(context).showSnackBar(
                  SnackBar(
                    content: Text(PosLocalization.tr(
                        'Purchase Receipt text copied to clipboard!')),
                    backgroundColor: const Color(0xFF10B981),
                  ),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: Text(PosLocalization.tr('Copy Voucher Text')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFCA5A5),
                side: const BorderSide(color: Color(0xFFEF4444)),
              ),
              onPressed:
                  _isExporting ? null : () => _exportOrPrintPdf(isPrint: false),
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: Text(PosLocalization.tr('Export PDF')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF004EEB),
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              onPressed:
                  _isExporting ? null : () => _exportOrPrintPdf(isPrint: true),
              icon: _isExporting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.print_rounded, size: 16),
              label: Text(PosLocalization.tr('Print Purchase Voucher')),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isThermal ? 460 : 1240),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Voucher Header Banner
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 14,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.settings.businessName.toUpperCase(),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            p.isPurchaseOrder
                                ? PosLocalization.tr(
                                    'PURCHASE ORDER / PROCUREMENT VOUCHER')
                                : PosLocalization.tr(
                                    'INWARD STOCK RECEIPT / PURCHASE VOUCHER'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0284C7),
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${PosLocalization.tr('Receiving Location')}: ${p.locationName}',
                            style: TextStyle(fontSize: 13, color: subTextColor),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          _badgeBox(
                            title: p.refNo,
                            subtitle: 'Status: ${p.status.toUpperCase()}',
                            bg: _statusBg(p.status),
                            fg: _statusFg(p.status),
                          ),
                          _badgeBox(
                            title: p.paymentStatus.toUpperCase(),
                            subtitle:
                                '${PosLocalization.tr('Method')}: ${p.paymentMethod.replaceAll('_', ' ').toUpperCase()}',
                            bg: _paymentColor(p.paymentStatus)
                                .withValues(alpha: 0.12),
                            fg: _paymentColor(p.paymentStatus),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 2. Full Details Grid (Supplier | Order Info | Payment & Terms)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final useColumns =
                        !isThermal && constraints.maxWidth >= 820;
                    final cards = [
                      _buildInfoCard(
                        title: PosLocalization.tr('SUPPLIER / VENDOR DETAILS'),
                        icon: Icons.storefront_rounded,
                        cardColor: cardColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subTextColor: subTextColor,
                        rows: [
                          _DetailItem(
                            PosLocalization.tr('Supplier Name'),
                            p.supplierName,
                            isBold: true,
                          ),
                          if (p.representativeName.trim().isNotEmpty)
                            _DetailItem(
                              PosLocalization.tr('Salesman / Delivered By'),
                              p.representativeName.trim(),
                            ),
                          if ((_supplier?.businessName ?? '').isNotEmpty &&
                              _supplier!.businessName != p.supplierName)
                            _DetailItem(
                              PosLocalization.tr('Business'),
                              _supplier!.businessName!,
                            ),
                          if (_supplier != null && _supplier!.phone.isNotEmpty)
                            _DetailItem(
                              PosLocalization.tr('Phone'),
                              _supplier!.phone,
                            ),
                          if (_supplier?.email.isNotEmpty == true)
                            _DetailItem(
                              PosLocalization.tr('Email'),
                              _supplier!.email,
                            ),
                          if (_supplier?.address.isNotEmpty == true)
                            _DetailItem(
                              PosLocalization.tr('Address'),
                              _supplier!.address,
                            ),
                          if (_supplier?.taxNumber.isNotEmpty == true)
                            _DetailItem(
                              PosLocalization.tr('Tax / NTN'),
                              _supplier!.taxNumber,
                            ),
                        ],
                      ),
                      _buildInfoCard(
                        title: PosLocalization.tr('PURCHASE & ORDER INFO'),
                        icon: Icons.assignment_rounded,
                        cardColor: cardColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subTextColor: subTextColor,
                        rows: [
                          _DetailItem(
                            PosLocalization.tr('Reference No'),
                            p.refNo,
                            isBold: true,
                          ),
                          _DetailItem(
                            PosLocalization.tr('Purchase Date'),
                            widget.settings
                                .formatStoredDateTime(p.purchaseDate),
                          ),
                          if (p.createdAt.isNotEmpty &&
                              p.createdAt != p.purchaseDate)
                            _DetailItem(
                              PosLocalization.tr('Created At'),
                              widget.settings.formatStoredDateTime(p.createdAt),
                            ),
                          _DetailItem(
                            PosLocalization.tr('Location'),
                            p.locationName,
                          ),
                          _DetailItem(
                            PosLocalization.tr('Document Type'),
                            p.isPurchaseOrder
                                ? PosLocalization.tr('Purchase Order')
                                : PosLocalization.tr('Purchase Invoice'),
                          ),
                          if (p.convertedFromPoId != null)
                            _DetailItem(
                              PosLocalization.tr('Converted From PO'),
                              '#${p.convertedFromPoId}',
                            ),
                        ],
                      ),
                      _buildInfoCard(
                        title: PosLocalization.tr('PAYMENT & TERMS'),
                        icon: Icons.payments_rounded,
                        cardColor: cardColor,
                        borderColor: borderColor,
                        titleColor: titleColor,
                        subTextColor: subTextColor,
                        rows: [
                          _DetailItem(
                            PosLocalization.tr('Payment Status'),
                            p.paymentStatus.toUpperCase(),
                            valueColor: _paymentColor(p.paymentStatus),
                            isBold: true,
                          ),
                          _DetailItem(
                            PosLocalization.tr('Payment Method'),
                            p.paymentMethod.replaceAll('_', ' ').toUpperCase(),
                          ),
                          if (_paymentAccount != null)
                            _DetailItem(
                              PosLocalization.tr('Payment Account'),
                              _paymentAccount!.accountNumber.isNotEmpty
                                  ? '${_paymentAccount!.name} (${_paymentAccount!.accountNumber})'
                                  : _paymentAccount!.name,
                            ),
                          if (p.payTermNumber != null && p.payTermNumber! > 0)
                            _DetailItem(
                              PosLocalization.tr('Pay Term'),
                              '${p.payTermNumber} ${p.payTermType}',
                            ),
                          _DetailItem(
                            PosLocalization.tr('Total Items'),
                            '${items.length}',
                          ),
                          if (p.paymentNote.isNotEmpty)
                            _DetailItem(
                              PosLocalization.tr('Payment Note'),
                              p.paymentNote,
                            ),
                        ],
                      ),
                    ];

                    if (!useColumns) {
                      return Column(
                        children: [
                          for (int i = 0; i < cards.length; i++) ...[
                            cards[i],
                            if (i < cards.length - 1)
                              const SizedBox(height: 12),
                          ],
                        ],
                      );
                    }

                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: cards[0]),
                          const SizedBox(width: 14),
                          Expanded(child: cards[1]),
                          const SizedBox(width: 14),
                          Expanded(child: cards[2]),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),

                // 3. Full Line Items Table
                Container(
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        child: Row(
                          children: [
                            const Icon(Icons.inventory_2_rounded,
                                size: 18, color: Color(0xFF004EEB)),
                            const SizedBox(width: 8),
                            Text(
                              PosLocalization.tr(
                                  'Purchased Products & Details'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: titleColor,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF004EEB)
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${items.length} ${items.length == 1 ? 'Item' : 'Items'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF004EEB),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: borderColor),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: isThermal ? 420 : 960,
                          ),
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(
                              isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                            ),
                            dataRowMinHeight: 52,
                            dataRowMaxHeight: 88,
                            columnSpacing: 22,
                            columns: [
                              DataColumn(
                                  label: Text('#',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: titleColor))),
                              DataColumn(
                                  label: Text(
                                      PosLocalization.tr('Product Description'),
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: titleColor))),
                              DataColumn(
                                  numeric: true,
                                  label: Text(PosLocalization.tr('Qty'),
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: titleColor))),
                              if (!isThermal) ...[
                                DataColumn(
                                    numeric: true,
                                    label: Text(
                                        PosLocalization.tr('Unit Cost (Gross)'),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: titleColor))),
                                DataColumn(
                                    numeric: true,
                                    label: Text(PosLocalization.tr('Disc %'),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: titleColor))),
                              ],
                              DataColumn(
                                  numeric: true,
                                  label: Text(
                                      PosLocalization.tr('Net Cost Price'),
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: titleColor))),
                              if (!isThermal) ...[
                                DataColumn(
                                    numeric: true,
                                    label: Text(PosLocalization.tr('Margin %'),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: titleColor))),
                                DataColumn(
                                    numeric: true,
                                    label: Text(
                                        PosLocalization.tr('Selling Price'),
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: titleColor))),
                              ],
                              DataColumn(
                                  numeric: true,
                                  label: Text(PosLocalization.tr('Line Total'),
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: titleColor))),
                            ],
                            rows: items.isNotEmpty
                                ? List.generate(items.length, (idx) {
                                    final item = items[idx];
                                    return _buildItemRow(
                                      idx: idx,
                                      item: item,
                                      currency: currency,
                                      isThermal: isThermal,
                                      titleColor: titleColor,
                                      subTextColor: subTextColor,
                                    );
                                  })
                                : [
                                    DataRow(
                                      cells: [
                                        const DataCell(Text('1')),
                                        DataCell(Text(PosLocalization.tr(
                                            'Standard Restock Shipment'))),
                                        const DataCell(Text('1.0')),
                                        if (!isThermal) ...[
                                          DataCell(Text(CurrencyFormatter.exact(
                                              p.totalAmount,
                                              currency: currency))),
                                          const DataCell(Text('0%')),
                                        ],
                                        DataCell(Text(CurrencyFormatter.exact(
                                            p.totalAmount,
                                            currency: currency))),
                                        if (!isThermal) ...[
                                          const DataCell(Text('—')),
                                          const DataCell(Text('—')),
                                        ],
                                        DataCell(Text(
                                          CurrencyFormatter.exact(p.totalAmount,
                                              currency: currency),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold),
                                        )),
                                      ],
                                    ),
                                  ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 4. Bottom Section: Notes/Shipping/Document + Financial Breakdown
                LayoutBuilder(
                  builder: (context, constraints) {
                    final sideBySide =
                        !isThermal && constraints.maxWidth >= 780;
                    final notesPanel = _buildNotesAndDocsPanel(
                      p: p,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      titleColor: titleColor,
                      subTextColor: subTextColor,
                    );
                    final totalsPanel = _buildTotalsPanel(
                      p: p,
                      currency: currency,
                      itemsSubtotal: itemsSubtotal,
                      hasAnyExtras: hasAnyExtras,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      titleColor: titleColor,
                      subTextColor: subTextColor,
                    );

                    if (!sideBySide) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          totalsPanel,
                          const SizedBox(height: 14),
                          notesPanel,
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 6, child: notesPanel),
                        const SizedBox(width: 16),
                        Expanded(flex: 5, child: totalsPanel),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  DataRow _buildItemRow({
    required int idx,
    required Map<String, dynamic> item,
    required String currency,
    required bool isThermal,
    required Color titleColor,
    required Color subTextColor,
  }) {
    final name = (item['product_name'] ?? 'Product').toString();
    final sku = (item['sku'] ?? '').toString().trim();
    final unitName = (item['unit_name'] ?? '').toString().trim();
    final unitMult = (item['unit_multiplier'] as num?)?.toDouble() ?? 1.0;
    final qty = (item['quantity'] as num?)?.toDouble() ?? 1.0;
    final bonusQty = (item['bonus_quantity'] as num?)?.toDouble() ?? 0.0;
    final recvQty = (item['received_quantity'] as num?)?.toDouble();

    final grossCost = (item['unit_cost_before_discount'] as num?)?.toDouble() ??
        (item['purchase_price'] as num?)?.toDouble() ??
        0.0;
    final discPct = (item['discount_percent'] as num?)?.toDouble() ?? 0.0;
    final netCost = (item['purchase_price'] as num?)?.toDouble() ?? 0.0;
    final marginPct = (item['profit_margin'] as num?)?.toDouble();
    final sellPrice = (item['selling_price'] as num?)?.toDouble();
    final sub = (item['subtotal'] as num?)?.toDouble() ?? 0.0;

    final batch =
        (item['batch_number'] ?? item['lot_number'])?.toString().trim() ?? '';
    final mfg = (item['manufacturing_date'] ?? '').toString().trim();
    final exp =
        (item['expiry_date'] ?? item['exp_date'])?.toString().trim() ?? '';
    final warrantyMonths = (item['warranty_months'] as num?)?.toInt();
    final serials = (item['serials'] is List)
        ? (item['serials'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final startSerial = (item['start_serial'] ?? '').toString().trim();
    final endSerial = (item['end_serial'] ?? '').toString().trim();

    final metaParts = <String>[];
    if (sku.isNotEmpty) metaParts.add('SKU: $sku');
    if (batch.isNotEmpty) metaParts.add('Batch: $batch');
    if (mfg.isNotEmpty) metaParts.add('Mfg: $mfg');
    if (exp.isNotEmpty) metaParts.add('Exp: $exp');
    if (warrantyMonths != null && warrantyMonths > 0) {
      metaParts.add('Warranty: ${warrantyMonths}m');
    }
    if (serials.isNotEmpty) {
      metaParts.add(
          'Serials (${serials.length}): ${serials.take(3).join(", ")}${serials.length > 3 ? "..." : ""}');
    } else if (startSerial.isNotEmpty && endSerial.isNotEmpty) {
      metaParts.add('Serial Range: $startSerial - $endSerial');
    }

    final safeMult = unitMult > 0 ? unitMult : 1.0;
    final totalBaseUnits = (qty + bonusQty) * safeMult;
    final perBaseUnitCost = netCost / safeMult;

    final qtyLabel = StringBuffer(qty.toStringAsFixed(qty % 1 == 0 ? 0 : 2));
    if (unitName.isNotEmpty) {
      qtyLabel.write(' $unitName');
      if (safeMult > 1) {
        qtyLabel.write(
            ' (×${safeMult.toStringAsFixed(safeMult % 1 == 0 ? 0 : 2)})');
      }
    }

    return DataRow(
      cells: [
        DataCell(Text('${idx + 1}', style: TextStyle(color: subTextColor))),
        DataCell(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: titleColor,
                  ),
                ),
                if (metaParts.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    metaParts.join('  •  '),
                    style: TextStyle(fontSize: 11, color: subTextColor),
                  ),
                ],
              ],
            ),
          ),
        ),
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                qtyLabel.toString(),
                style:
                    TextStyle(fontWeight: FontWeight.w600, color: titleColor),
              ),
              if (safeMult > 1)
                Text(
                  '= ${totalBaseUnits.toStringAsFixed(totalBaseUnits % 1 == 0 ? 0 : 2)} base units total',
                  style: const TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFF4F46E5),
                      fontWeight: FontWeight.w700),
                ),
              if (bonusQty > 0)
                Text(
                  '+${bonusQty.toStringAsFixed(0)} bonus',
                  style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF16A34A),
                      fontWeight: FontWeight.w600),
                ),
              if (recvQty != null)
                Text(
                  'Recv: ${recvQty.toStringAsFixed(recvQty % 1 == 0 ? 0 : 2)}',
                  style: TextStyle(fontSize: 10, color: subTextColor),
                ),
            ],
          ),
        ),
        if (!isThermal) ...[
          DataCell(Text(
            CurrencyFormatter.exact(grossCost, currency: currency),
            style: TextStyle(color: titleColor),
          )),
          DataCell(Text(
            discPct > 0 ? '${discPct.toStringAsFixed(1)}%' : '0%',
            style: TextStyle(
                color: discPct > 0 ? const Color(0xFFDC2626) : subTextColor),
          )),
        ],
        DataCell(
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                CurrencyFormatter.exact(netCost, currency: currency),
                style:
                    TextStyle(fontWeight: FontWeight.w600, color: titleColor),
              ),
              if (safeMult > 1)
                Text(
                  '${CurrencyFormatter.exact(perBaseUnitCost, currency: currency)} / base unit',
                  style: const TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFF059669),
                      fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ),
        if (!isThermal) ...[
          DataCell(Text(
            marginPct != null ? '${marginPct.toStringAsFixed(1)}%' : '—',
            style: TextStyle(color: subTextColor),
          )),
          DataCell(
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  sellPrice != null && sellPrice > 0
                      ? CurrencyFormatter.exact(sellPrice, currency: currency)
                      : '—',
                  style: TextStyle(color: titleColor),
                ),
                if (sellPrice != null && sellPrice > 0 && safeMult > 1)
                  Text(
                    '/ base unit',
                    style: TextStyle(fontSize: 10, color: subTextColor),
                  ),
              ],
            ),
          ),
        ],
        DataCell(Text(
          CurrencyFormatter.exact(sub, currency: currency),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: titleColor,
          ),
        )),
      ],
    );
  }

  Widget _buildNotesAndDocsPanel({
    required Purchase p,
    required Color cardColor,
    required Color borderColor,
    required Color titleColor,
    required Color subTextColor,
  }) {
    final hasDoc = p.documentPath.trim().isNotEmpty;
    final docFile = hasDoc ? File(p.documentPath) : null;
    final docExists = docFile != null && docFile.existsSync();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PosLocalization.tr('SHIPPING, NOTES & SIGNATURES'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: subTextColor,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 12),
          if (p.shippingDetails.isNotEmpty) ...[
            _labeledBlock(
              PosLocalization.tr('Shipping Details'),
              p.shippingDetails,
              titleColor,
              subTextColor,
            ),
            const SizedBox(height: 10),
          ],
          _labeledBlock(
            PosLocalization.tr('Remarks / Purchase Note'),
            p.note.isNotEmpty
                ? p.note
                : PosLocalization.tr('No remarks recorded.'),
            titleColor,
            subTextColor,
          ),
          if (hasDoc) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.attach_file_rounded,
                    size: 16, color: Color(0xFF004EEB)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    p.documentPath.split(RegExp(r'[/\\]')).last,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: titleColor),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (docExists)
                  TextButton.icon(
                    onPressed: () => PdfExportService.openPdfFile(docFile),
                    icon: const Icon(Icons.open_in_new_rounded, size: 14),
                    label: Text(PosLocalization.tr('Open')),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 24),
                  SizedBox(
                    width: 170,
                    child: Divider(color: subTextColor, thickness: 1),
                  ),
                  Text(
                    PosLocalization.tr('Receiving Store Officer'),
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: subTextColor),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const SizedBox(height: 24),
                  SizedBox(
                    width: 170,
                    child: Divider(color: subTextColor, thickness: 1),
                  ),
                  Text(
                    PosLocalization.tr('Supplier Delivery Signature'),
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: subTextColor),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTotalsPanel({
    required Purchase p,
    required String currency,
    required double itemsSubtotal,
    required bool hasAnyExtras,
    required Color cardColor,
    required Color borderColor,
    required Color titleColor,
    required Color subTextColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PosLocalization.tr('FINANCIAL SUMMARY'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: subTextColor,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 14),
          if (hasAnyExtras && itemsSubtotal > 0) ...[
            _sumRow(
              PosLocalization.tr('Items Subtotal:'),
              CurrencyFormatter.exact(itemsSubtotal, currency: currency),
              subTextColor: subTextColor,
              titleColor: titleColor,
            ),
            const Divider(height: 16),
          ],
          if (p.discountAmount > 0) ...[
            _sumRow(
              '${PosLocalization.tr('Order Discount')} (${p.discountType}):',
              '-${CurrencyFormatter.exact(p.discountAmount, currency: currency)}',
              color: const Color(0xFFDC2626),
              subTextColor: subTextColor,
              titleColor: titleColor,
            ),
            const Divider(height: 16),
          ],
          if (p.taxAmount > 0) ...[
            _sumRow(
              p.taxRate > 0
                  ? '${PosLocalization.tr('Purchase Tax')} (${p.taxRate.toStringAsFixed(1)}%):'
                  : PosLocalization.tr('Purchase Tax (+):'),
              '+${CurrencyFormatter.exact(p.taxAmount, currency: currency)}',
              color: const Color(0xFFD97706),
              subTextColor: subTextColor,
              titleColor: titleColor,
            ),
            const Divider(height: 16),
          ],
          if (p.shippingCharges > 0) ...[
            _sumRow(
              PosLocalization.tr('Shipping / Freight (+):'),
              '+${CurrencyFormatter.exact(p.shippingCharges, currency: currency)}',
              color: const Color(0xFF2563EB),
              subTextColor: subTextColor,
              titleColor: titleColor,
            ),
            const Divider(height: 16),
          ],
          if (p.additionalExpenses > 0) ...[
            _sumRow(
              PosLocalization.tr('Additional Expenses (+):'),
              '+${CurrencyFormatter.exact(p.additionalExpenses, currency: currency)}',
              color: const Color(0xFF7C3AED),
              subTextColor: subTextColor,
              titleColor: titleColor,
            ),
            const Divider(height: 16),
          ],
          _sumRow(
            PosLocalization.tr('Grand Total Amount:'),
            CurrencyFormatter.exact(p.totalAmount, currency: currency),
            isBold: true,
            fontSize: 16,
            subTextColor: subTextColor,
            titleColor: titleColor,
          ),
          const Divider(height: 18),
          _sumRow(
            PosLocalization.tr('Paid to Supplier:'),
            CurrencyFormatter.exact(p.paidAmount, currency: currency),
            color: const Color(0xFF16A34A),
            isBold: true,
            subTextColor: subTextColor,
            titleColor: titleColor,
          ),
          if (p.dueAmount > 0) ...[
            const Divider(height: 18),
            _sumRow(
              PosLocalization.tr('Payable Balance Due:'),
              CurrencyFormatter.exact(p.dueAmount, currency: currency),
              isBold: true,
              color: const Color(0xFFDC2626),
              subTextColor: subTextColor,
              titleColor: titleColor,
            ),
          ],
        ],
      ),
    );
  }

  Widget _badgeBox({
    required String title,
    required String subtitle,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 15,
              color: fg,
            ),
          ),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required String title,
    required IconData icon,
    required Color cardColor,
    required Color borderColor,
    required Color titleColor,
    required Color subTextColor,
    required List<_DetailItem> rows,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: const Color(0xFF004EEB)),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: subTextColor,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (int i = 0; i < rows.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 115,
                  child: Text(
                    rows[i].label,
                    style: TextStyle(fontSize: 12, color: subTextColor),
                  ),
                ),
                Expanded(
                  child: Text(
                    rows[i].value,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight:
                          rows[i].isBold ? FontWeight.w800 : FontWeight.w600,
                      color: rows[i].valueColor ?? titleColor,
                    ),
                  ),
                ),
              ],
            ),
            if (i < rows.length - 1) const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  Widget _labeledBlock(
      String label, String text, Color titleColor, Color subTextColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: subTextColor)),
        const SizedBox(height: 4),
        Text(text, style: TextStyle(fontSize: 13, color: titleColor)),
      ],
    );
  }

  Widget _formatBtn(String title) {
    final active = _paperSize == title;
    return InkWell(
      onTap: () => setState(() => _paperSize = title),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF004EEB) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: active ? Colors.white : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _sumRow(
    String label,
    String val, {
    bool isBold = false,
    double fontSize = 14,
    Color? color,
    required Color subTextColor,
    required Color titleColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
            color: subTextColor,
          ),
        ),
        Text(
          val,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: isBold ? FontWeight.w900 : FontWeight.w700,
            color: color ?? titleColor,
          ),
        ),
      ],
    );
  }
}

class _DetailItem {
  final String label;
  final String value;
  final bool isBold;
  final Color? valueColor;

  _DetailItem(
    this.label,
    this.value, {
    this.isBold = false,
    this.valueColor,
  });
}
