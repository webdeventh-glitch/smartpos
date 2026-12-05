import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/print_service.dart';
import '../../services/thermal_printer_service.dart';
import '../../services/number_to_words_service.dart';
import '../../services/localization_service.dart';
import '../../services/whatsapp_cloud_service.dart';
import '../../utils/currency_formatter.dart';

class ReceiptDialog extends StatefulWidget {
  final Sale sale;
  final BusinessSettings settings;
  final double tenderedAmount;
  final double changeReturn;
  final double? customerPreviousBalance;
  final String? customCustomerPhone;
  final String? customCustomerAddress;

  const ReceiptDialog({
    super.key,
    required this.sale,
    required this.settings,
    required this.tenderedAmount,
    required this.changeReturn,
    this.customerPreviousBalance,
    this.customCustomerPhone,
    this.customCustomerAddress,
  });

  @override
  State<ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends State<ReceiptDialog> {
  late String _paperSize;
  bool _isPrinting = false;

  @override
  void initState() {
    super.initState();
    final name = widget.sale.customerName.toLowerCase().trim();
    final isWalkIn = name.contains('walk-in') ||
        name.contains('walk in') ||
        name == 'cash customer' ||
        name.contains('walkin');
    // If settings explicitly specify default POS format as 'a4', use 'A4 Agency' even for counter sales (essential for Solar & Medicine distributors)
    if (widget.settings.posDefaultPrintFormat == 'a4') {
      _paperSize = 'A4 Agency';
    } else {
      // Retail counter walk-in defaults to 80mm POS slip; Registered account holder defaults to A4 Agency invoice
      _paperSize = isWalkIn ? '80mm POS' : 'A4 Agency';
    }
  }

  String _numberToWords(double amount) {
    final lang = widget.settings.hasEffectiveSecondaryLanguage
        ? widget.settings.secondaryLanguage
        : widget.settings.activePrimaryLanguage;
    return NumberToWordsService.convert(
      amount,
      language: lang,
      currencySymbol: widget.settings.currencySymbol,
      currencyCode: widget.settings.currencyCode,
    );
  }

  String _generateWhatsAppInvoiceText() {
    final currency = widget.settings.currencySymbol;
    final buffer = StringBuffer();
    buffer.writeln('========================================');
    buffer.writeln('*${widget.settings.businessName.toUpperCase()}*');
    buffer.writeln('Branch: ${widget.settings.branchName}');
    if (widget.settings.phone.isNotEmpty) {
      buffer.writeln('Tel: ${widget.settings.phone}');
    }
    buffer.writeln('========================================');
    buffer.writeln('*INVOICE:* ${widget.sale.invoiceNo}');
    buffer.writeln('Date: ${widget.sale.createdAt}');
    buffer.writeln('Customer: ${widget.sale.customerName}');
    if (widget.sale.representativeName.trim().isNotEmpty) {
      buffer.writeln(
          'Salesman / Handover: ${widget.sale.representativeName.trim()}');
    }
    buffer.writeln('Payment: ${widget.sale.paymentMethod.toUpperCase()}');
    buffer.writeln('----------------------------------------');
    buffer.writeln('*ITEMS / PARTICULARS:*');
    if (widget.sale.items != null) {
      for (int i = 0; i < widget.sale.items!.length; i++) {
        final item = widget.sale.items![i];
        final qtyStr =
            item.quantity.toStringAsFixed(item.quantity % 1 == 0 ? 0 : 2);
        final unitStr = (item.unitName != null && item.unitName!.isNotEmpty)
            ? ' ${item.unitName}'
            : '';
        buffer.writeln('${i + 1}. *${item.displayName}*');
        buffer.writeln(
            '    $qtyStr$unitStr x ${CurrencyFormatter.exact((item.unitPrice).toDouble(), currency: currency)} = *${CurrencyFormatter.exact((item.subtotal).toDouble(), currency: currency)}*');
        if (item.resolvedDiscountAmount > 0) {
          buffer.writeln('    Disc: ${item.formatDiscountTag(currency)}');
        }
      }
    }
    buffer.writeln('----------------------------------------');
    buffer.writeln(
        'Subtotal: ${CurrencyFormatter.exact((widget.sale.subtotal).toDouble(), currency: currency)}');
    if (widget.sale.discount > 0) {
      buffer.writeln(
          'Discount: -${CurrencyFormatter.exact((widget.sale.discount).toDouble(), currency: currency)}');
    }
    if (widget.sale.taxAmount > 0) {
      buffer.writeln(
          'Tax: +${CurrencyFormatter.exact((widget.sale.taxAmount).toDouble(), currency: currency)}');
      for (final entry in widget.sale.taxBreakdownMap.entries) {
        buffer.writeln(
            '  • ${entry.key}: +${CurrencyFormatter.exact((entry.value).toDouble(), currency: currency)}');
      }
    }
    buffer.writeln(
        '*TOTAL PAYABLE: ${CurrencyFormatter.exact((widget.sale.totalAmount).toDouble(), currency: currency)}*');
    buffer.writeln(
        'Amount Paid: ${CurrencyFormatter.exact((widget.sale.paidAmount).toDouble(), currency: currency)}');
    if (widget.sale.dueAmount > 0) {
      buffer.writeln(
          '*Balance Due: ${CurrencyFormatter.exact((widget.sale.dueAmount).toDouble(), currency: currency)}*');
    }
    buffer.writeln('========================================');
    buffer.writeln('Thank you for your business.');
    buffer.writeln('========================================');
    return buffer.toString();
  }

  void _showWhatsAppModal() {
    final phoneCtrl = TextEditingController();
    final message = _generateWhatsAppInvoiceText();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: 480,
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF25D366)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const FaIcon(FontAwesomeIcons.whatsapp,
                                  color: Color(0xFF25D366), size: 22),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Send Invoice via WhatsApp',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  Text(
                                    'Invoice #${widget.sale.invoiceNo} • ${widget.sale.customerName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Customer WhatsApp Number *',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    autofocus: true,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    decoration: InputDecoration(
                      hintText: 'e.g. 03001234567 or 923001234567',
                      hintStyle: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8)),
                      prefixIcon: const Icon(Icons.phone_iphone_rounded,
                          size: 18, color: Color(0xFF25D366)),
                      isDense: true,
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Message Preview',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 150,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        message,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF1E293B),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4F46E5),
                          side: const BorderSide(color: Color(0xFF4F46E5)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: Text(
                            PosLocalization.tr('Copy Bill Text',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12)),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: message));
                          AppToast.of(context).showSnackBar(
                            SnackBar(
                              content: Text(PosLocalization.tr(
                                  'WhatsApp bill copied to clipboard!',
                                  settings: widget.settings)),
                              backgroundColor: const Color(0xFF4F46E5),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 16),
                        label: Text(
                            PosLocalization.tr('Send via WhatsApp',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12)),
                        onPressed: () async {
                          var phone =
                              phoneCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
                          if (phone.startsWith('0')) {
                            phone = '92${phone.substring(1)}';
                          } else if (phone.length == 10) {
                            phone = '92$phone';
                          }
                          Clipboard.setData(ClipboardData(text: message));
                          Navigator.pop(ctx);

                          final isDelivered =
                              await WhatsAppCloudService.sendSaleReceipt(
                            sale: widget.sale,
                            settings: widget.settings,
                            customerPhone: phone,
                            customerName: widget.sale.customerName,
                          );

                          if (mounted) {
                            AppToast.of(context).showSnackBar(
                              SnackBar(
                                content: Text(isDelivered
                                    ? 'Receipt dispatched via WhatsApp Cloud API!'
                                    : 'WhatsApp launched & bill copied!'),
                                backgroundColor: const Color(0xFF10B981),
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _generatePlainTextReceipt() {
    final currency = widget.settings.currencySymbol;
    final isPharma = widget.settings.isPharmacy;
    final isRest = widget.settings.isRestaurant;
    final buffer = StringBuffer();
    buffer.writeln(
        '========================================================================');
    buffer.writeln(widget.settings.businessName.toUpperCase());
    String tr(String k) => PosLocalization.tr(k, settings: widget.settings);
    if (isPharma) {
      buffer.writeln(
          '${tr('DISTRIBUTOR & WHOLESALER')} - ${widget.settings.branchName}');
    } else if (isRest) {
      buffer.writeln(
          '${tr('RESTAURANT & CAFE')} - ${widget.settings.branchName}');
    } else {
      buffer.writeln(
          '${tr('RETAIL & POINT OF SALE')} - ${widget.settings.branchName}');
    }
    buffer.writeln(widget.settings.address);
    if (widget.settings.phone.isNotEmpty) {
      buffer.writeln('${tr('CELL NO')}: ${widget.settings.phone}');
    }
    buffer.writeln(
        '------------------------------------------------------------------------');
    buffer.writeln(
        '${tr('INVOICE NO')}:  ${widget.sale.invoiceNo}    ${tr('DATE')}: ${widget.sale.createdAt}');
    buffer.writeln(
        '${tr('CUSTOMER')}:    ${widget.sale.customerName.trim().toLowerCase() == 'walk-in customer' ? tr('Walk-in Customer') : widget.sale.customerName}    ${tr('PAY')}: ${tr(widget.sale.paymentMethod.toUpperCase())}');
    if (widget.sale.representativeName.trim().isNotEmpty) {
      buffer.writeln(
          '${tr('HANDOVER TO')}: ${widget.sale.representativeName.trim()}');
    }
    buffer.writeln(
        '------------------------------------------------------------------------');

    if (isPharma) {
      buffer.writeln(
          'DESCRIPTION           BATCH    EXP-DATE   QTY  BONUS   RATE     DISC%    NET TOTAL');
      buffer.writeln(
          '------------------------------------------------------------------------');
      if (widget.sale.items != null) {
        for (final item in widget.sale.items!) {
          final name = item.displayName.length > 20
              ? item.displayName.substring(0, 20)
              : item.displayName.padRight(20);
          final batch = (item.batchNumber ?? '-').padRight(8);
          final exp = (item.expiryDate ?? '-').padRight(10);
          final qty = item.quantity.toStringAsFixed(0).padLeft(3);
          final bonus = item.bonusQuantity.toStringAsFixed(0).padLeft(5);
          final rate = item.unitPrice.toStringAsFixed(2).padLeft(8);
          final pctDisc = item.discountType == 'percentage'
              ? (item.discountValue > 0
                  ? item.discountValue
                  : item.packDiscount)
              : item.packDiscount;
          final disc = (pctDisc > 0
                  ? '${pctDisc.toStringAsFixed(pctDisc == pctDisc.roundToDouble() ? 0 : 1)}%'
                  : (item.resolvedDiscountAmount > 0
                      ? item.resolvedDiscountAmount.toStringAsFixed(2)
                      : '0.00'))
              .padLeft(7);
          final total = item.subtotal.toStringAsFixed(2).padLeft(10);
          buffer.writeln('$name $batch $exp $qty $bonus $rate $disc $total');
        }
      }
    } else {
      buffer.writeln(
          'ITEM DESCRIPTION                       QTY    UNIT PRICE     DISC       TOTAL');
      buffer.writeln(
          '------------------------------------------------------------------------');
      if (widget.sale.items != null) {
        for (final item in widget.sale.items!) {
          final name = item.displayName.length > 35
              ? item.displayName.substring(0, 35)
              : item.displayName.padRight(35);
          final qty = item.quantity.toStringAsFixed(0).padLeft(5);
          final rate = item.unitPrice.toStringAsFixed(2).padLeft(13);
          final disc = (item.resolvedDiscountAmount > 0
                  ? item.resolvedDiscountAmount.toStringAsFixed(2)
                  : '-')
              .padLeft(9);
          final total = item.subtotal.toStringAsFixed(2).padLeft(11);
          buffer.writeln('$name $qty $rate $disc $total');
        }
      }
    }

    buffer.writeln(
        '------------------------------------------------------------------------');
    buffer.writeln(
        '${tr('SUBTOTAL')}:                 ${CurrencyFormatter.exact((widget.sale.subtotal).toDouble(), currency: currency)}');
    if (widget.sale.discount > 0) {
      buffer.writeln(
          '${isPharma ? '${tr('PACK DISCOUNT')}:' : '${tr('DISCOUNT')}:     '}           -${CurrencyFormatter.exact((widget.sale.discount).toDouble(), currency: currency)}');
    }
    if (widget.sale.taxAmount > 0) {
      buffer.writeln(
          '${isPharma ? '${tr('ADVANCE TAX (SEC 236H)')}:' : '${tr('TAX')}:                   '}  +${CurrencyFormatter.exact((widget.sale.taxAmount).toDouble(), currency: currency)}');
      for (final entry in widget.sale.taxBreakdownMap.entries) {
        buffer.writeln(
            '  ${entry.key.padRight(24)} +${CurrencyFormatter.exact((entry.value).toDouble(), currency: currency)}');
      }
    }
    buffer.writeln(
        '${tr('TOTAL AMOUNT')}:             ${CurrencyFormatter.exact((widget.sale.totalAmount).toDouble(), currency: currency)}');
    buffer.writeln(
        '${tr('PAID AMOUNT')}:              ${CurrencyFormatter.exact((widget.sale.paidAmount).toDouble(), currency: currency)}');
    if (widget.sale.dueAmount > 0) {
      buffer.writeln(
          '${tr('BALANCE DUE')}:              ${CurrencyFormatter.exact((widget.sale.dueAmount).toDouble(), currency: currency)}');
    }
    buffer.writeln(
        '========================================================================');
    if (isPharma) {
      buffer.writeln(
          'FORM 2A (SEE RULES 19 & 30). WARRANTY UNDER SECTION 23(i) OF DRUG ACT, 1976');
      buffer.writeln(
          'Note: Expiry claim must be reported 6 months prior to expiry date with original bill.');
    } else {
      buffer.writeln(
          'Thank you for shopping with us! Please retain this receipt for returns/exchange.');
    }
    buffer.writeln(
        '========================================================================');
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.settings.currencySymbol;
    final screenSize = MediaQuery.sizeOf(context);
    final screenWidth = screenSize.width;
    final screenHeight = screenSize.height;
    final isA4 = _paperSize == 'A4 Agency' || _paperSize == 'A4';
    final is58mm = _paperSize == '58mm Thermal' || _paperSize == '58mm';
    final double dialogWidth = isA4
        ? math.min(screenWidth * 0.95, 980.0)
        : math.min(screenWidth * 0.95, 860.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Center(
        child: Container(
          width: dialogWidth,
          constraints: BoxConstraints(
            maxHeight: math.min(screenHeight * 0.92, 880.0),
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: isDark ? const Color(0xFF334155) : Colors.transparent),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top control bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(16),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.print_outlined,
                        color: Colors.white, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${PosLocalization.tr('Invoice Preview', settings: widget.settings)} ($_paperSize)',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _formatChip('A4 Agency', isA4),
                    const SizedBox(width: 6),
                    _formatChip('80mm POS',
                        _paperSize == '80mm POS' || _paperSize == '80mm'),
                    const SizedBox(width: 6),
                    _formatChip('58mm Thermal', is58mm),
                    const SizedBox(width: 8),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: const Icon(Icons.close,
                          color: Colors.white70, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // Invoice Body with clean background and paper card
              Flexible(
                child: Container(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: isA4 ? 20 : 16,
                      vertical: 16,
                    ),
                    child: Center(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Container(
                          width: isA4 ? 760.0 : (is58mm ? 300.0 : 380.0),
                          padding: EdgeInsets.all(isA4 ? 22 : 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: isA4
                              ? _buildA4AgencyInvoice(currency)
                              : _buildThermalReceipt(currency, is58mm),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Bottom Actions
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF8FAFC),
                  border: Border(
                      top: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0))),
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, actionConstraints) {
                    final isNarrow = actionConstraints.maxWidth < 620;
                    final isUltraNarrow = actionConstraints.maxWidth < 460;

                    final whatsappBtn = ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: EdgeInsets.symmetric(
                            horizontal: isNarrow ? 12 : 16, vertical: 10),
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 15),
                      label: Text(
                        isUltraNarrow ? 'WA' : 'WhatsApp',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      onPressed: _showWhatsAppModal,
                    );

                    final printBtn = ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        padding: EdgeInsets.symmetric(
                            horizontal: isNarrow ? 12 : 16, vertical: 10),
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: _isPrinting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.print_rounded, size: 16),
                      label: Text(
                        _isPrinting
                            ? PosLocalization.tr('Printing...',
                                settings: widget.settings)
                            : (isUltraNarrow
                                ? PosLocalization.tr('Print',
                                    settings: widget.settings)
                                : '${PosLocalization.tr('Print', settings: widget.settings)} ($_paperSize)'),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      onPressed: _isPrinting
                          ? null
                          : () async {
                              final messenger = AppToast.of(context);
                              setState(() => _isPrinting = true);
                              try {
                                final html =
                                    PrintService.generateSaleInvoiceHtml(
                                  sale: widget.sale,
                                  settings: widget.settings,
                                  tenderedAmount: widget.tenderedAmount,
                                  changeReturn: widget.changeReturn,
                                  paperSizeOverride: _paperSize,
                                  customerPreviousBalance:
                                      widget.customerPreviousBalance,
                                );
                                final paperOverride = _paperSize.contains('58')
                                    ? '58mm'
                                    : (_paperSize.contains('80')
                                        ? '80mm'
                                        : 'a4');
                                final res =
                                    await PrintService.printHtmlDocument(
                                  context: context,
                                  settings: widget.settings,
                                  htmlContent: html,
                                  title: 'Invoice_${widget.sale.invoiceNo}',
                                  paperSize: _paperSize,
                                  pdfFallback: () async {
                                    final db =
                                        await DatabaseService.initialize();
                                    final layout =
                                        await db.getDefaultInvoiceLayout();
                                    final prodImages =
                                        await db.getProductImagePathsByIds(
                                      (widget.sale.items ?? const <SaleItem>[])
                                          .map((i) => i.productId)
                                          .whereType<int>(),
                                    );
                                    return PdfExportService.generateSalePdf(
                                      sale: widget.sale,
                                      settings: widget.settings,
                                      layout: layout,
                                      paperSizeOverride: paperOverride,
                                      customerPreviousBalance:
                                          widget.customerPreviousBalance,
                                      productImagePathsById: prodImages,
                                    );
                                  },
                                );
                                if (!context.mounted) return;
                                if (res.printed) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                          'Invoice #${widget.sale.invoiceNo} sent to printer!'),
                                      backgroundColor: const Color(0xFF10B981),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                } else if (res.error != null) {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content:
                                          Text('Print failed: ${res.error}'),
                                      backgroundColor: const Color(0xFFEF4444),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              } finally {
                                if (mounted) {
                                  setState(() => _isPrinting = false);
                                }
                              }
                            },
                    );

                    final completeBtn = ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: Size(isUltraNarrow ? 70 : 110, 42),
                        padding: EdgeInsets.symmetric(
                            horizontal: isNarrow ? 12 : 16, vertical: 10),
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.check_circle_rounded, size: 16),
                      label: Text(
                        isUltraNarrow
                            ? PosLocalization.tr('Done',
                                settings: widget.settings)
                            : (isNarrow
                                ? PosLocalization.tr('Done',
                                    settings: widget.settings)
                                : PosLocalization.tr('Complete (New Sale)',
                                    settings: widget.settings)),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    );

                    final copyBtn = IconButton(
                      icon: Icon(Icons.copy,
                          size: 18,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF475569)),
                      tooltip: PosLocalization.tr('Copy Plaintext Invoice',
                          settings: widget.settings),
                      onPressed: () {
                        Clipboard.setData(
                            ClipboardData(text: _generatePlainTextReceipt()));
                        AppToast.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                                'Invoice copied to clipboard for direct printing!'),
                            backgroundColor: Color(0xFF4F46E5),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                    );

                    final thermalBtn = IconButton(
                      icon: const Icon(Icons.receipt_long_rounded,
                          size: 18, color: Color(0xFF7C3AED)),
                      tooltip: PosLocalization.tr(
                          'Direct ESC/POS Thermal Print',
                          settings: widget.settings),
                      onPressed: () async {
                        final messenger = AppToast.of(context);
                        try {
                          final printed =
                              await ThermalPrinterService.printSaleReceipt(
                            sale: widget.sale,
                            settings: widget.settings,
                            tenderedAmount: widget.tenderedAmount,
                            changeReturn: widget.changeReturn,
                            customerPreviousBalance:
                                widget.customerPreviousBalance,
                          );
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                printed
                                    ? 'Receipt #${widget.sale.invoiceNo} sent to ESC/POS thermal printer!'
                                    : 'No ESC/POS thermal printer configured. Configure one in Settings -> Printing.',
                              ),
                              backgroundColor: printed
                                  ? const Color(0xFF10B981)
                                  : Colors.orange,
                            ),
                          );
                        } catch (e) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text('Thermal print failed: $e'),
                              backgroundColor: const Color(0xFFEF4444),
                            ),
                          );
                        }
                      },
                    );

                    final pdfBtn = IconButton(
                      icon: const Icon(Icons.picture_as_pdf_rounded,
                          size: 18, color: Color(0xFFDC2626)),
                      tooltip: PosLocalization.tr('Export PDF Invoice',
                          settings: widget.settings),
                      onPressed: () async {
                        final messenger = AppToast.of(context);
                        final db = await DatabaseService.initialize();
                        final layout = await db.getDefaultInvoiceLayout();
                        final prodImages = await db.getProductImagePathsByIds(
                          (widget.sale.items ?? const <SaleItem>[])
                              .map((i) => i.productId)
                              .whereType<int>(),
                        );
                        final paperOverride = _paperSize.contains('58')
                            ? '58mm'
                            : (_paperSize.contains('80') ? '80mm' : 'a4');
                        final bytes = await PdfExportService.generateSalePdf(
                          sale: widget.sale,
                          settings: widget.settings,
                          layout: layout,
                          paperSizeOverride: paperOverride,
                          customerPreviousBalance:
                              widget.customerPreviousBalance,
                          productImagePathsById: prodImages,
                        );
                        final file = await PdfExportService.savePdfFile(
                          bytes,
                          'Invoice_${widget.sale.invoiceNo}',
                        );
                        await PdfExportService.openPdfFile(file);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('PDF saved & opened: ${file.path}'),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                      },
                    );

                    final emailBtn = IconButton(
                      icon: const Icon(Icons.email_outlined,
                          size: 18, color: Color(0xFF0284C7)),
                      tooltip: PosLocalization.tr('Email PDF Invoice',
                          settings: widget.settings),
                      onPressed: () async {
                        final messenger = AppToast.of(context);
                        final db = await DatabaseService.initialize();
                        final layout = await db.getDefaultInvoiceLayout();
                        final prodImages = await db.getProductImagePathsByIds(
                          (widget.sale.items ?? const <SaleItem>[])
                              .map((i) => i.productId)
                              .whereType<int>(),
                        );
                        String recipientEmail = '';
                        if (widget.sale.customerId != null) {
                          final cust =
                              await db.getContactById(widget.sale.customerId!);
                          recipientEmail = cust?.email ?? '';
                        }
                        final bytes = await PdfExportService.generateSalePdf(
                          sale: widget.sale,
                          settings: widget.settings,
                          layout: layout,
                          paperSizeOverride: 'a4',
                          customerPreviousBalance:
                              widget.customerPreviousBalance,
                          productImagePathsById: prodImages,
                        );
                        final savedFile =
                            await PdfExportService.emailPdfInvoice(
                          bytes: bytes,
                          baseName: 'Invoice_${widget.sale.invoiceNo}',
                          recipientEmail: recipientEmail,
                          subject:
                              '${widget.settings.businessName} - Invoice #${widget.sale.invoiceNo}',
                          body:
                              'Dear ${widget.sale.customerName},\n\nPlease find attached your invoice #${widget.sale.invoiceNo} for ${CurrencyFormatter.exact((widget.sale.totalAmount).toDouble(), currency: widget.settings.currencySymbol)}.\n\nThank you for your business!\n${widget.settings.businessName}',
                        );
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                                'Email draft opened! PDF saved at: ${savedFile.path}'),
                            backgroundColor: const Color(0xFF0284C7),
                          ),
                        );
                      },
                    );

                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            minWidth: actionConstraints.maxWidth),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                copyBtn,
                                thermalBtn,
                                pdfBtn,
                                emailBtn,
                              ],
                            ),
                            const SizedBox(width: 12),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                whatsappBtn,
                                const SizedBox(width: 8),
                                printBtn,
                                const SizedBox(width: 8),
                                completeBtn,
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _formatChip(String title, bool isSelected) {
    return InkWell(
      onTap: () => setState(() => _paperSize = title),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF4F46E5) : const Color(0xFF334155),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  /// Builds Medication / Solar / Agency A4 Invoice Matching Customer's Bill
  Widget _buildA4AgencyInvoice(String currency) {
    final items = widget.sale.items ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header (Dinar Medicine Agency Style)
        Center(
          child: Column(
            children: [
              Text(
                widget.settings.businessName.toUpperCase(),
                style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                    color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 2),
              Text(
                '${PosLocalization.tr('DISTRIBUTOR AND WHOLESALER', settings: widget.settings)} - ${widget.settings.branchName}',
                style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF334155)),
              ),
              Text(
                widget.settings.address,
                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
              if (widget.settings.phone.isNotEmpty)
                Text(
                  '${PosLocalization.tr('CELL NO', settings: widget.settings)}: ${widget.settings.phone}',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Double Border Box for Invoice & Party Metadata
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.black, width: 1.2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left Column
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _a4MetaField('INVOICE NO:', widget.sale.invoiceNo),
                    _a4MetaField(
                        'PARTY CODE:',
                        widget.sale.customerId != null
                            ? '${widget.sale.customerId}'
                            : PosLocalization.tr('Walk-in',
                                settings: widget.settings)),
                    _a4MetaField(
                        'PARTY NAME:',
                        (widget.customCustomerPhone?.isNotEmpty == true)
                            ? '${widget.sale.customerName.trim().toLowerCase() == 'walk-in customer' ? PosLocalization.tr('Walk-in Customer', settings: widget.settings) : widget.sale.customerName} (${widget.customCustomerPhone})'
                            : (widget.sale.customerName.trim().toLowerCase() ==
                                    'walk-in customer'
                                ? PosLocalization.tr('Walk-in Customer',
                                    settings: widget.settings)
                                : widget.sale.customerName)),
                    if (widget.sale.representativeName.trim().isNotEmpty)
                      _a4MetaField(
                        'HANDOVER / REP:',
                        widget.sale.representativeName.trim(),
                      ),
                    _a4MetaField(
                        'ADDRESS:',
                        (widget.customCustomerAddress?.isNotEmpty == true)
                            ? widget.customCustomerAddress!
                            : (widget.sale.customerId != null
                                ? PosLocalization.tr('Registered Client',
                                    settings: widget.settings)
                                : PosLocalization.tr('Counter Sale / Walk-in',
                                    settings: widget.settings))),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              // Right Column
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _a4MetaField('DATE:',
                        widget.sale.createdAt.split(RegExp(r'[T ]')).first),
                    _a4MetaField(
                        'S/MAN.CODE:',
                        widget.sale.commissionAgentId != null
                            ? '${widget.sale.commissionAgentId}'
                            : (widget.sale.cashRegisterId != null
                                ? 'REG-${widget.sale.cashRegisterId}'
                                : '-')),
                    _a4MetaField(
                        'NAME:',
                        (widget.sale.userName != null &&
                                widget.sale.userName!.trim().isNotEmpty)
                            ? (widget.sale.userName!.trim().toLowerCase() ==
                                    'cashier'
                                ? PosLocalization.tr('Cashier',
                                    settings: widget.settings)
                                : widget.sale.userName!)
                            : (widget.sale.cashierName.trim().isNotEmpty
                                ? (widget.sale.cashierName
                                            .trim()
                                            .toLowerCase() ==
                                        'cashier'
                                    ? PosLocalization.tr('Cashier',
                                        settings: widget.settings)
                                    : widget.sale.cashierName)
                                : PosLocalization.tr('Cashier',
                                    settings: widget.settings))),
                    _a4MetaField(
                        'TIME:',
                        widget.sale.createdAt.contains(' ')
                            ? widget.sale.createdAt.split(' ').last
                            : (widget.sale.createdAt.contains('T')
                                ? widget.sale.createdAt
                                    .split('T')
                                    .last
                                    .split('.')
                                    .first
                                : '-')),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Product Items Table matching Dinar Medicine Agency
        Table(
          border: TableBorder.all(color: Colors.black, width: 1.0),
          columnWidths: const {
            0: FlexColumnWidth(4.5), // DESCRIPTION
            1: FlexColumnWidth(2.0), // BATCH
            2: FlexColumnWidth(2.0), // EXP-DATE
            3: FlexColumnWidth(1.5), // QTY (with unit)
            4: FlexColumnWidth(1.4), // BONUS
            5: FlexColumnWidth(2.2), // RATE+GST
            6: FlexColumnWidth(2.4), // PACK VALUE
            7: FlexColumnWidth(1.8), // PACK DISC
            8: FlexColumnWidth(2.4), // NET TOTAL
          },
          children: [
            // Header Row
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFFF1F5F9)),
              children: [
                _th('DESCRIPTION'),
                _th('BATCH'),
                _th('EXP-DATE'),
                _th('QTY'),
                _th('BONUS'),
                _th((widget.settings.isTaxEnabled &&
                        widget.settings.showTaxBreakdownOnReceipt)
                    ? 'RATE+GST'
                    : 'RATE'),
                _th('PACK VALUE'),
                _th('PACK DISC'),
                _th('NET TOTAL'),
              ],
            ),
            // Item Rows
            ...items.map((it) {
              final packVal = it.unitPrice * it.quantity;
              return TableRow(
                children: [
                  _td(it.displayName, align: TextAlign.start, isBold: true),
                  _td((it.batchNumber?.isNotEmpty == true)
                      ? it.batchNumber!
                      : '-'),
                  _td(
                      (it.expiryDate?.isNotEmpty == true)
                          ? it.expiryDate!
                          : '-',
                      color: (it.expiryDate?.isNotEmpty == true)
                          ? const Color(0xFFD97706)
                          : null),
                  _td(_formatQtyWithUnit(it.quantity, it.unitName)),
                  _td(it.bonusQuantity > 0 ? _formatQty(it.bonusQuantity) : '0',
                      color: const Color(0xFF059669)),
                  _td(it.unitPrice.toStringAsFixed(2)),
                  _td(packVal.toStringAsFixed(2)),
                  _td(
                    it.resolvedDiscountAmount > 0
                        ? (it.discountType == 'percentage' &&
                                it.discountValue > 0
                            ? '${it.resolvedDiscountAmount.toStringAsFixed(2)} (${it.discountValue.toStringAsFixed(it.discountValue == it.discountValue.roundToDouble() ? 0 : 1)}%)'
                            : it.resolvedDiscountAmount.toStringAsFixed(2))
                        : '0.00',
                  ),
                  _td(it.subtotal.toStringAsFixed(2), isBold: true),
                ],
              );
            }),
          ],
        ),

        // Subtotals & Tax Row
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: const BoxDecoration(
            border: Border(
              left: BorderSide(color: Colors.black),
              right: BorderSide(color: Colors.black),
              bottom: BorderSide(color: Colors.black),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: ((widget.settings.isTaxEnabled &&
                            widget.settings.showTaxBreakdownOnReceipt) ||
                        widget.sale.taxAmount > 0)
                    ? Text(
                        widget.sale.taxAmount > 0
                            ? (widget.sale.taxBreakdownMap.isNotEmpty
                                ? '${PosLocalization.tr('Taxes', settings: widget.settings)} (${widget.sale.taxBreakdownMap.entries.map((e) => '${e.key}: ${CurrencyFormatter.exact((e.value).toDouble(), currency: currency)}').join(' + ')}) = ${CurrencyFormatter.exact((widget.sale.taxAmount).toDouble(), currency: currency)}'
                                : (widget.settings.isPharmacy
                                    ? 'Advance Tax Under Section(236H)= ${(widget.sale.taxRate > 0 ? widget.sale.taxRate : widget.settings.defaultTaxRate).toStringAsFixed(2)}%    ${CurrencyFormatter.exact((widget.sale.taxAmount).toDouble(), currency: currency)}'
                                    : '${PosLocalization.tr('Tax Amount', settings: widget.settings)}: ${CurrencyFormatter.exact((widget.sale.taxAmount).toDouble(), currency: currency)}'))
                            : PosLocalization.tr('Tax: Exempt (0.00%)',
                                settings: widget.settings),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 11),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(width: 12),
              if (widget.sale.shipping > 0) ...[
                Text(
                  '${PosLocalization.tr('Shipping', settings: widget.settings)}: +${CurrencyFormatter.exact((widget.sale.shipping).toDouble(), currency: currency)}  |  ',
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                      color: Color(0xFF475569)),
                ),
              ],
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${PosLocalization.tr('TOTAL', settings: widget.settings)}:',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    CurrencyFormatter.exact(
                        (widget.sale.totalAmount).toDouble(),
                        currency: currency),
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: Color(0xFF0F172A)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Numbers of products & Rupees in words
        Row(
          children: [
            Text(
                PosLocalization.trParams('Numbers of Products:  {count}',
                    {'count': '${items.length}'}, settings: widget.settings),
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
            const SizedBox(width: 20),
            Expanded(
              child: Text(
                PosLocalization.trParams('Amount in Words: {words}',
                    {'words': _numberToWords(widget.sale.totalAmount)},
                    settings: widget.settings),
                style: const TextStyle(fontSize: 11),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Customer Khata Ledger Box for Regular Account Customers vs Walk-in Counter Sale Box
        if (widget.sale.customerId != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border.all(color: Colors.black, width: 1.0),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _ledgerItem(
                  PosLocalization.tr('PREVIOUS BALANCE',
                      settings: widget.settings),
                  CurrencyFormatter.exact(
                      ((widget.customerPreviousBalance ?? 0.0)).toDouble(),
                      currency: currency),
                ),
                _ledgerItem(
                  PosLocalization.tr('CURRENT INVOICE',
                      settings: widget.settings),
                  CurrencyFormatter.exact((widget.sale.totalAmount).toDouble(),
                      currency: currency),
                ),
                _ledgerItem(
                  PosLocalization.tr('RECEIVED TODAY',
                      settings: widget.settings),
                  CurrencyFormatter.exact((widget.sale.paidAmount).toDouble(),
                      currency: currency),
                ),
                _ledgerItem(
                  PosLocalization.tr('NET CLOSING KHATA',
                      settings: widget.settings),
                  CurrencyFormatter.exact(
                      (((widget.customerPreviousBalance ?? 0.0) +
                              widget.sale.totalAmount -
                              widget.sale.paidAmount))
                          .toDouble(),
                      currency: currency),
                  isBoldRed: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border.all(color: Colors.black, width: 1.0),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _ledgerItem(
                  PosLocalization.tr('BILL AMOUNT', settings: widget.settings),
                  CurrencyFormatter.exact((widget.sale.totalAmount).toDouble(),
                      currency: currency),
                ),
                _ledgerItem(
                  '${PosLocalization.tr('PAID', settings: widget.settings)} (${widget.sale.paymentMethod.toUpperCase()})',
                  CurrencyFormatter.exact((widget.sale.paidAmount).toDouble(),
                      currency: currency),
                ),
                _ledgerItem(
                  PosLocalization.tr('BALANCE DUE', settings: widget.settings),
                  CurrencyFormatter.exact((widget.sale.dueAmount).toDouble(),
                      currency: currency),
                  isBoldRed: widget.sale.dueAmount > 0,
                ),
                _ledgerItem(
                  PosLocalization.tr('ACCOUNT TYPE', settings: widget.settings),
                  PosLocalization.tr('Counter Walk-in Sale',
                      settings: widget.settings),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        if (widget.settings.isPharmacy) ...[
          // Legal Warranty Section (Form 2A Drug Act 1976)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border.all(color: const Color(0xFFCBD5E1)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'WARRANTY :-',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10),
                ),
                const SizedBox(height: 2),
                Text(
                  'FORM 2A (SEE RULES 19 & 30). WARRANTY UNDER SECTION 23(i) OF DRUG ACT, 1976.\n'
                  'I am being a resident of Pakistan carrying on business at ${widget.settings.address.trim().isNotEmpty ? widget.settings.address.trim() : widget.settings.branchName}. Do hereby give this warranty that the drug contained in this invoice, described as sold by us do not contravene in any way the provision of section 23 of the Drug Act, 1976.\n'
                  'Note: This Warranty does not apply to Unani, Homeopathic, Bio Chemic, System of Medicine, Herbal and General Item.',
                  style: const TextStyle(
                      fontSize: 9, color: Color(0xFF475569), height: 1.3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                  PosLocalization.tr('Checked By _______________________',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600)),
              Directionality(
                textDirection: PosLocalization.textDirection(
                    widget.settings.activePrimaryLanguage),
                child: Text(
                  PosLocalization.tr(
                    'Note: Report expiries with original bill.',
                    settings: widget.settings,
                  ),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: widget.settings.isSecondaryLanguageAllowed &&
                            !widget.settings.enableSecondaryLanguage
                        ? 10
                        : 11,
                    color: const Color(0xFFB91C1C),
                  ),
                ),
              ),
            ],
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border.all(color: const Color(0xFFCBD5E1)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  PosLocalization.tr('TERMS & CONDITIONS :-',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 10),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.settings.receiptReturnPolicy.isNotEmpty
                      ? PosLocalization.tr(widget.settings.receiptReturnPolicy,
                          settings: widget.settings)
                      : '${PosLocalization.tr('1. Goods once sold can be exchanged within 7 days upon presentation of original bill.', settings: widget.settings)}\n'
                          '${PosLocalization.tr('2. Altered, damaged, or clearance sale items are non-refundable.', settings: widget.settings)}\n'
                          '${PosLocalization.trParams('3. Thank you for choosing {business}!', {
                                'business': widget.settings.businessName
                              }, settings: widget.settings)}',
                  style: const TextStyle(
                      fontSize: 9, color: Color(0xFF475569), height: 1.3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '${PosLocalization.tr('Authorized Signature', settings: widget.settings)}: _______________________',
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                  PosLocalization.tr('Customer Receipt Copy',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                      color: Color(0xFF4F46E5))),
            ],
          ),
        ],
      ],
    );
  }

  Widget _ledgerItem(String label, String value, {bool isBoldRed = false}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF475569)),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color:
                  isBoldRed ? const Color(0xFFDC2626) : const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _a4MetaField(String label, String value) {
    final cleanKey = label.replaceAll(':', '').trim();
    final translatedLabel =
        '${PosLocalization.tr(cleanKey, settings: widget.settings)}:';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          SizedBox(
            width: 102,
            child: Text(translatedLabel,
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                    color: Color(0xFF334155))),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                    color: Color(0xFF0F172A))),
          ),
        ],
      ),
    );
  }

  Widget _th(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Text(
        PosLocalization.tr(text, settings: widget.settings),
        textAlign: TextAlign.center,
        style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 9.5,
            color: Color(0xFF0F172A)),
      ),
    );
  }

  Widget _td(String text,
      {TextAlign align = TextAlign.center, bool isBold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      child: Text(
        text,
        textAlign: align,
        style: TextStyle(
          fontSize: 10,
          fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
          color: color ?? const Color(0xFF1E293B),
        ),
      ),
    );
  }

  /// Builds Thermal Receipt (80mm / 58mm)
  Widget _buildThermalReceipt(String currency, bool is58mm) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          widget.settings.businessName.toUpperCase(),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: is58mm ? 16 : 18,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
            color: const Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          widget.settings.branchName,
          style: TextStyle(
              fontSize: is58mm ? 11 : 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF475569)),
        ),
        Text(
          widget.settings.address,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: is58mm ? 10 : 11, color: const Color(0xFF64748B)),
        ),
        if (widget.settings.phone.isNotEmpty)
          Text(
              '${PosLocalization.tr('Tel', settings: widget.settings)}: ${widget.settings.phone}',
              style: TextStyle(
                  fontSize: is58mm ? 10 : 11, color: const Color(0xFF64748B))),
        const SizedBox(height: 12),
        _dottedDivider(),
        const SizedBox(height: 10),

        _metaRow('INVOICE NO:', widget.sale.invoiceNo),
        _metaRow('DATE & TIME:', widget.sale.createdAt),
        _metaRow(
            'CUSTOMER:',
            widget.sale.customerName.trim().toLowerCase() == 'walk-in customer'
                ? PosLocalization.tr('Walk-in Customer',
                    settings: widget.settings)
                : widget.sale.customerName),
        if (widget.sale.representativeName.trim().isNotEmpty)
          _metaRow('HANDOVER / REP:', widget.sale.representativeName.trim()),
        _metaRow(
            'PAY METHOD:',
            PosLocalization.tr(widget.sale.paymentMethod.toUpperCase(),
                settings: widget.settings)),
        const SizedBox(height: 10),
        _dottedDivider(),
        const SizedBox(height: 8),

        // Items List
        if (widget.sale.items != null)
          ...widget.sale.items!.map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.displayName,
                          style: TextStyle(
                              fontSize: is58mm ? 11 : 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF0F172A)),
                        ),
                      ),
                      Text(
                        CurrencyFormatter.exact((item.subtotal).toDouble(),
                            currency: currency),
                        style: TextStyle(
                            fontSize: is58mm ? 11 : 12,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${_formatQtyWithUnit(item.quantity, item.unitName)} x ${CurrencyFormatter.exact((item.unitPrice).toDouble(), currency: currency)}${item.bonusQuantity > 0 ? " (+${_formatQty(item.bonusQuantity)} ${PosLocalization.tr('Free', settings: widget.settings)})" : ""}',
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF64748B)),
                      ),
                      if (item.batchNumber != null &&
                          item.batchNumber!.isNotEmpty)
                        Text(
                          'B:${item.batchNumber} Exp:${item.expiryDate ?? "-"}',
                          style: const TextStyle(
                              fontSize: 9,
                              color: Color(0xFFD97706),
                              fontWeight: FontWeight.bold),
                        ),
                    ],
                  ),
                  if (item.resolvedDiscountAmount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        '${PosLocalization.tr('Item Disc', settings: widget.settings)}: ${item.formatDiscountTag(currency)}',
                        style: const TextStyle(
                            fontSize: 9.5,
                            color: Color(0xFFDC2626),
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
          ),

        const SizedBox(height: 10),
        _dottedDivider(),
        const SizedBox(height: 8),

        _calcRow(
            'Subtotal',
            CurrencyFormatter.exact((widget.sale.subtotal).toDouble(),
                currency: currency)),
        if (widget.sale.discount > 0)
          _calcRow(widget.settings.isPharmacy ? 'Pack Discount' : 'Discount',
              '-${CurrencyFormatter.exact((widget.sale.discount).toDouble(), currency: currency)}'),
        if (widget.sale.shipping > 0)
          _calcRow('Shipping / Delivery',
              '+${CurrencyFormatter.exact((widget.sale.shipping).toDouble(), currency: currency)}'),
        if (widget.sale.taxAmount > 0) ...[
          if (widget.sale.taxBreakdownMap.isNotEmpty) ...[
            for (final entry in widget.sale.taxBreakdownMap.entries)
              _calcRow(entry.key,
                  '+${CurrencyFormatter.exact((entry.value).toDouble(), currency: currency)}'),
          ],
          _calcRow(
              widget.settings.isPharmacy ? 'Advance Tax (236H)' : 'Total Tax',
              '+${CurrencyFormatter.exact((widget.sale.taxAmount).toDouble(), currency: currency)}'),
        ],

        const SizedBox(height: 6),
        _dottedDivider(),
        const SizedBox(height: 6),

        _calcRow(
            'TOTAL PAYABLE',
            CurrencyFormatter.exact((widget.sale.totalAmount).toDouble(),
                currency: currency),
            isBold: true),
        _calcRow(
            'Amount Paid',
            CurrencyFormatter.exact((widget.sale.paidAmount).toDouble(),
                currency: currency)),
        if (widget.sale.dueAmount > 0)
          _calcRow(
              'Balance Due',
              CurrencyFormatter.exact((widget.sale.dueAmount).toDouble(),
                  currency: currency),
              isBold: true),

        if (widget.settings.isPharmacy) ...[
          const SizedBox(height: 14),
          Text(
            PosLocalization.tr('Note: Report expiries with original bill.',
                settings: widget.settings),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Color(0xFFB91C1C)),
          ),
        ] else ...[
          const SizedBox(height: 12),
          Text(
            PosLocalization.tr(
              'Thank you for shopping with us! Please retain this receipt for returns/exchange.',
              settings: widget.settings,
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569)),
          ),
        ],
      ],
    );
  }

  Widget _metaRow(String label, String value) {
    final cleanKey = label.replaceAll(':', '').trim();
    final translatedLabel =
        '${PosLocalization.tr(cleanKey, settings: widget.settings)}:';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(translatedLabel,
              style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF64748B))),
          Text(value,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1E293B))),
        ],
      ),
    );
  }

  String _formatQty(double qty) {
    if ((qty - qty.roundToDouble()).abs() < 0.0001) {
      return qty.round().toString();
    }
    return qty.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _formatQtyWithUnit(double qty, String? unitName) {
    final q = _formatQty(qty);
    final u = unitName?.trim() ?? '';
    return u.isNotEmpty ? '$q $u' : q;
  }

  Widget _calcRow(String label, String value, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            PosLocalization.tr(label, settings: widget.settings),
            style: TextStyle(
              fontSize: 11,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: isBold ? const Color(0xFF0F172A) : const Color(0xFF475569),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: isBold ? const Color(0xFF0F172A) : const Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dottedDivider() {
    return Row(
      children: List.generate(
        35,
        (index) => Expanded(
          child: Container(
            color:
                index % 2 == 0 ? Colors.transparent : const Color(0xFFCBD5E1),
            height: 1.2,
          ),
        ),
      ),
    );
  }
}
