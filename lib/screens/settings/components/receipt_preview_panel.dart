import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/models.dart';
import '../../../services/localization_service.dart';
import '../../../services/number_to_words_service.dart';
import '../../../services/urdu_font_service.dart';

/// Selectable paper-size card used in Bill Customization settings.
class SettingsPaperSizeOption extends StatelessWidget {
  final String label;
  final String desc;
  final IconData icon;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const SettingsPaperSizeOption({
    super.key,
    required this.label,
    required this.desc,
    required this.icon,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected
        ? const Color(0xFF0038B8)
        : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0));
    final bg = isSelected
        ? (isDark
            ? const Color(0xFF1E3A8A).withValues(alpha: 0.3)
            : const Color(0xFFEFF6FF))
        : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC));

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: isSelected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: isSelected ? const Color(0xFF0038B8) : Colors.grey,
                  ),
                  const Spacer(),
                  if (isSelected)
                    const Icon(Icons.check_circle_rounded,
                        size: 18, color: Color(0xFF0038B8))
                  else
                    const Icon(Icons.radio_button_unchecked,
                        size: 18, color: Colors.grey),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isSelected
                      ? (isDark ? Colors.white : const Color(0xFF0038B8))
                      : (isDark ? Colors.white70 : const Color(0xFF334155)),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 10,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable labeled switch row for receipt/invoice configuration.
class SettingsToggleRow extends StatelessWidget {
  final String title;
  final String desc;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool isDark;

  const SettingsToggleRow({
    super.key,
    required this.title,
    required this.desc,
    required this.value,
    required this.onChanged,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(
                  desc,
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
          Switch(
            value: value,
            activeThumbColor: const Color(0xFF0038B8),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Live thermal / A4 receipt preview panel used in Settings -> Bill Customization.
class ReceiptPreviewPanel extends StatelessWidget {
  final bool isDark;
  final String paperSize;
  final BusinessSettings settings;
  final String tagline;
  final String note;
  final String returnPolicy;
  final String invoiceHeading;
  final String primaryLanguage;
  final String currencyText;
  final bool showLogoOnReceipt;
  final bool showCashierNameOnReceipt;
  final bool showTaxBreakdownOnReceipt;
  final bool showCustomerBalanceOnReceipt;
  final bool showBarcodeOnReceipt;
  final bool showQrOnReceipt;
  final bool showBatchOnInvoice;
  final bool showExpiryOnInvoice;
  final bool showTotalInWords;
  final bool showWarrantyOnInvoice;
  final PrintableDocType docType;
  final PrintDocumentConfig? printConfig;
  final String? customDocHeading;
  final String? customDocFooter;

  const ReceiptPreviewPanel({
    super.key,
    required this.isDark,
    required this.paperSize,
    required this.settings,
    required this.tagline,
    required this.note,
    required this.returnPolicy,
    required this.invoiceHeading,
    required this.primaryLanguage,
    required this.currencyText,
    required this.showLogoOnReceipt,
    required this.showCashierNameOnReceipt,
    required this.showTaxBreakdownOnReceipt,
    required this.showCustomerBalanceOnReceipt,
    required this.showBarcodeOnReceipt,
    required this.showQrOnReceipt,
    required this.showBatchOnInvoice,
    required this.showExpiryOnInvoice,
    required this.showTotalInWords,
    required this.showWarrantyOnInvoice,
    this.docType = PrintableDocType.sale,
    this.printConfig,
    this.customDocHeading,
    this.customDocFooter,
  });

  Color _parseAccentColor() {
    final hex =
        (printConfig?.accentColorHex ?? '#0F172A').replaceFirst('#', '');
    final parsed = int.tryParse(hex, radix: 16);
    if (parsed == null) return const Color(0xFF0038B8);
    return Color(0xFF000000 | parsed);
  }

  @override
  Widget build(BuildContext context) {
    final currency = settings.currencySymbol;
    final bizName = settings.businessName.isNotEmpty
        ? settings.businessName
        : 'Smart POS Enterprise';
    final phone =
        settings.phone.isNotEmpty ? settings.phone : '+92 300 1234567';
    final address = settings.address.isNotEmpty
        ? settings.address
        : 'Commercial Plaza, Karachi';
    final accentColor = _parseAccentColor();
    final cfg = printConfig ?? settings.printConfig;
    final activeHeading =
        (customDocHeading != null && customDocHeading!.trim().isNotEmpty)
            ? customDocHeading!.trim()
            : cfg.headingFor(docType, settings);
    final activeFooter =
        (customDocFooter != null && customDocFooter!.trim().isNotEmpty)
            ? customDocFooter!.trim()
            : cfg.footerFor(docType, settings);
    final isLargePage = paperSize == 'a4' || paperSize == 'a5';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.remove_red_eye_rounded, size: 18, color: accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  PosLocalization.tr(docType.label, settings: settings),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  paperSize == 'a4' ? 'A4 DETAILED' : paperSize.toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 10.5,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: accentColor.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    activeHeading,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: accentColor,
                    ),
                  ),
                ),
                Text(
                  '${cfg.baseFontSize.toStringAsFixed(0)}pt • ${cfg.marginMm.toStringAsFixed(0)}mm • ${cfg.headerAlignment.toUpperCase()}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x15000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontFamilyFallback:
                    UrduFontService.resolvedFallbackFamilies(settings),
              ),
              child: isLargePage
                  ? _buildA4PaperContent(
                      bizName, tagline, phone, address, currency)
                  : _buildThermalPaperContent(
                      bizName, phone, address, currency),
            ),
          ),
          if (activeFooter.isNotEmpty || cfg.showSignatureLine) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      activeFooter,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5),
                    ),
                  ),
                  if (cfg.showSignatureLine)
                    Text(
                      cfg.signatureLabel,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildThermalPaperContent(
    String bizName,
    String phone,
    String address,
    String currency,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showLogoOnReceipt) ...[
          const Icon(Icons.point_of_sale_rounded,
              color: Colors.black87, size: 28),
          const SizedBox(height: 4),
          Text(
            bizName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w900,
              fontSize: 15,
              color: Colors.black,
            ),
          ),
          if (tagline.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              tagline,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                color: Colors.black87,
              ),
            ),
          ],
        ],
        const SizedBox(height: 4),
        Text(
          address,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            color: Colors.black54,
          ),
        ),
        Text(
          'Tel: $phone',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            color: Colors.black54,
          ),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '*** $note ***',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontStyle: FontStyle.italic,
              fontSize: 10,
              color: Colors.black87,
            ),
          ),
        ],
        const SizedBox(height: 8),
        const Text(
          '--------------------------------------------',
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Inv: POS-INV-8821',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
            Text(
              DateFormat('dd/MM/yy HH:mm').format(DateTime.now()),
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 10, color: Colors.black),
            ),
          ],
        ),
        if (showCashierNameOnReceipt)
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Cashier: Admin Counter #1',
              style: TextStyle(
                  fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
            ),
          ),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Cust: Muhammad Tariq',
            style: TextStyle(
                fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '--------------------------------------------',
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
        ),
        const SizedBox(height: 4),
        const Row(
          children: [
            Expanded(
              flex: 5,
              child: Text(
                'Item',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                'Qty',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                'Total',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          '--------------------------------------------',
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
        ),
        const SizedBox(height: 4),
        _previewItemRow('Panadol Extra 500mg (20s)', '2', '$currency 700.00'),
        _previewItemRow('Brufen Syrup 120ml', '1', '$currency 280.00'),
        _previewItemRow('Face Masks 3-Ply 50s', '1', '$currency 870.00'),
        const SizedBox(height: 6),
        const Text(
          '--------------------------------------------',
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
        ),
        _previewTotalRow('Subtotal:', '$currency 1,850.00'),
        _previewTotalRow('Discount:', '-$currency 50.00'),
        if (settings.enableTax && showTaxBreakdownOnReceipt)
          _previewTotalRow('Tax (GST 5%):', '$currency 92.50'),
        const Text(
          '============================================',
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 10, color: Colors.black),
        ),
        _previewTotalRow('NET PAYABLE:', '$currency 1,850.00',
            isBold: true, fontSize: 12),
        const Text(
          '============================================',
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 10, color: Colors.black),
        ),
        _previewTotalRow('Cash Paid:', '$currency 2,000.00'),
        _previewTotalRow('Change Return:', '$currency 150.00'),
        if (showCustomerBalanceOnReceipt) ...[
          const SizedBox(height: 4),
          const Text(
            '--------------------------------------------',
            style: TextStyle(
                fontFamily: 'monospace', fontSize: 10, color: Colors.black54),
          ),
          _previewTotalRow('Prev Customer Balance:', '$currency 1,450.00'),
          _previewTotalRow('TOTAL CURRENT DUE:', '$currency 1,450.00',
              isBold: true),
        ],
        const SizedBox(height: 10),
        if (showBarcodeOnReceipt) ...[
          Container(
            height: 28,
            color: Colors.black12,
            alignment: Alignment.center,
            child: const Text(
              '||||| | |||| ||| |||| | ||||||',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 14,
                letterSpacing: 2,
                color: Colors.black,
              ),
            ),
          ),
          const Text(
            '*POS-INV-8821*',
            style: TextStyle(
                fontFamily: 'monospace', fontSize: 9, color: Colors.black54),
          ),
          const SizedBox(height: 8),
        ],
        if (showQrOnReceipt) ...[
          Container(
            width: 48,
            height: 48,
            decoration:
                BoxDecoration(border: Border.all(color: Colors.black87)),
            child: const Icon(Icons.qr_code_2_rounded,
                size: 40, color: Colors.black),
          ),
          const SizedBox(height: 2),
          const Text(
            'Scan to verify digital invoice',
            style: TextStyle(
                fontFamily: 'monospace', fontSize: 8, color: Colors.black54),
          ),
          const SizedBox(height: 8),
        ],
        if (returnPolicy.isNotEmpty) ...[
          Text(
            returnPolicy,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontFamily: 'monospace', fontSize: 9, color: Colors.black87),
          ),
          const SizedBox(height: 6),
        ],
        const Text(
          'Powered by Smart POS Enterprise',
          textAlign: TextAlign.center,
          style: TextStyle(
              fontFamily: 'monospace', fontSize: 8, color: Colors.black45),
        ),
      ],
    );
  }

  Widget _buildA4PaperContent(
    String bizName,
    String tagline,
    String phone,
    String address,
    String currency,
  ) {
    final heading =
        settings.resolveInvoiceHeading(invoiceHeading).toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          bizName,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w900,
            fontSize: 13,
            color: Colors.black,
          ),
        ),
        Text(
          '$heading • WHOLESALE & DISTRIBUTION',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            fontSize: 9,
            color: Color(0xFF334155),
          ),
        ),
        Text(
          '$address • $phone',
          textAlign: TextAlign.center,
          style: const TextStyle(
              fontFamily: 'monospace', fontSize: 8, color: Colors.black54),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.black87),
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'PARTY: M. Tariq (Regular Customer)',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 8,
                      color: Colors.black,
                    ),
                  ),
                  Text(
                    'INV: POS-INV-8821',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 8,
                      color: Colors.black,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'CITY: Commercial Area, Karachi',
                    style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 7.5,
                        color: Colors.black87),
                  ),
                  Text(
                    'DATE: 08-Nov-2026 11:38 AM',
                    style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 7.5,
                        color: Colors.black87),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          color: const Color(0xFFF1F5F9),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              const Expanded(
                flex: 4,
                child: Text(
                  'DESCRIPTION',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 8,
                    color: Colors.black,
                  ),
                ),
              ),
              if (showBatchOnInvoice)
                const Expanded(
                  flex: 2,
                  child: Text(
                    'BATCH',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 8,
                      color: Colors.black,
                    ),
                  ),
                ),
              if (showExpiryOnInvoice)
                const Expanded(
                  flex: 2,
                  child: Text(
                    'EXPIRY',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 8,
                      color: Colors.black,
                    ),
                  ),
                ),
              const Expanded(
                flex: 1,
                child: Text(
                  'QTY',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 8,
                    color: Colors.black,
                  ),
                ),
              ),
              const Expanded(
                flex: 2,
                child: Text(
                  'TOTAL',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 8,
                    color: Colors.black,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Colors.black54),
        _buildA4ItemRow('Panadol Extra 500mg (20s)', 'BN-9921', '12/27', '2',
            '$currency 700.00'),
        _buildA4ItemRow(
            'Brufen Syrup 120ml', 'BN-4412', '08/26', '1', '$currency 280.00'),
        _buildA4ItemRow('Face Masks 3-Ply 50s', 'MSK-2026', '05/29', '1',
            '$currency 870.00'),
        const Divider(height: 1, color: Colors.black54),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'NET INVOICE TOTAL:',
              style: TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w900,
                fontSize: 9,
                color: Colors.black,
              ),
            ),
            Text(
              '$currency 1,850.00',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w900,
                fontSize: 9.5,
                color: Colors.black,
              ),
            ),
          ],
        ),
        if (showTotalInWords) ...[
          const SizedBox(height: 2),
          Text(
            'Words: ${NumberToWordsService.convert(1850.0, language: primaryLanguage, currencySymbol: currencyText)}',
            style: const TextStyle(
              fontFamily: 'monospace',
              fontStyle: FontStyle.italic,
              fontSize: 7.5,
              color: Colors.black87,
            ),
          ),
        ],
        if (showCustomerBalanceOnReceipt) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              border: Border.all(color: Colors.black45),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Prev Bal: $currency 1,450.00',
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 7.5,
                      color: Colors.black),
                ),
                Text(
                  'Paid: $currency 1,850.00',
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 7.5,
                      color: Colors.black),
                ),
                Text(
                  'Total Due: $currency 1,450.00',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                    fontSize: 7.5,
                    color: Colors.red,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (showWarrantyOnInvoice) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade400),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'WARRANTY: Form 2A under Section 23(i) of Drug Act 1976. Goods do not contravene provisions.',
              style: TextStyle(
                  fontFamily: 'monospace', fontSize: 7, color: Colors.black54),
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          PosLocalization.tr(
            'Note: Report expiries with original bill.',
            settings: settings,
          ),
          textAlign: TextAlign.right,
          style: const TextStyle(
              fontSize: 8, color: Colors.red, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildA4ItemRow(
    String desc,
    String batch,
    String exp,
    String qty,
    String total,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              desc,
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 8, color: Colors.black87),
            ),
          ),
          if (showBatchOnInvoice)
            Expanded(
              flex: 2,
              child: Text(
                batch,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 8,
                    color: Colors.black87),
              ),
            ),
          if (showExpiryOnInvoice)
            Expanded(
              flex: 2,
              child: Text(
                exp,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                  fontSize: 8,
                  color: Color(0xFFD97706),
                ),
              ),
            ),
          Expanded(
            flex: 1,
            child: Text(
              qty,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'monospace', fontSize: 8, color: Colors.black87),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              total,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
                fontSize: 8,
                color: Colors.black,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewItemRow(String name, String qty, String total) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              name,
              style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  color: Colors.black87),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              qty,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.5,
                  color: Colors.black87),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              total,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewTotalRow(
    String label,
    String value, {
    bool isBold = false,
    double fontSize = 10,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: Colors.black,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: fontSize,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: Colors.black,
            ),
          ),
        ],
      ),
    );
  }
}
