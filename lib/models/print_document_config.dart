import 'dart:convert';
import 'business_settings.dart';

/// Supported printable document types across Smart POS.
enum PrintableDocType {
  sale('sale', 'Sales Invoice / Thermal Receipt', 'TAX INVOICE'),
  quotation('quotation', 'Price Quotation / Estimate', 'PRICE QUOTATION'),
  purchase('purchase', 'Purchase Voucher / PO', 'PURCHASE VOUCHER'),
  ledger(
      'ledger', 'Party Khata / Ledger Statement', 'ACCOUNT LEDGER STATEMENT'),
  paymentReceipt(
      'payment_receipt', 'Payment / Collection Receipt', 'PAYMENT RECEIPT'),
  returnNote('return_note', 'Sales / Purchase Return Note', 'RETURN NOTE');

  final String id;
  final String label;
  final String defaultHeading;

  const PrintableDocType(this.id, this.label, this.defaultHeading);

  static PrintableDocType fromId(String id) {
    for (final v in values) {
      if (v.id == id) return v;
    }
    return PrintableDocType.sale;
  }
}

/// Complete per-document & global customization configuration stored inside
/// `BusinessSettings.printConfigJson` so invoices, quotations, purchase vouchers,
/// khata statements, payment receipts, and return notes share a unified print studio.
class PrintDocumentConfig {
  final double baseFontSize; // 8.0 .. 14.0
  final double marginMm; // 4.0 .. 18.0
  final String accentColorHex; // e.g. '#0F172A'
  final String headerAlignment; // 'center', 'left', 'right'
  final String logoSize; // 'small', 'medium', 'large'
  final bool showStoreEmail;
  final bool showStorePhone;
  final bool showStoreAddress;
  final bool showTaxNumber;
  final bool showPartyPhone;
  final bool showPartyAddress;
  final bool showRepresentativeName;
  final bool showPaymentDetails;
  final bool showDiscountColumn;
  final bool showTaxColumn;
  final bool showSignatureLine;
  final String signatureLabel;
  final bool showBilingualOnPrint;
  final Map<String, String> headingsByType;
  final Map<String, String> footersByType;
  final Map<String, String> paperSizeByType;

  const PrintDocumentConfig({
    this.baseFontSize = 10.0,
    this.marginMm = 8.0,
    this.accentColorHex = '#0F172A',
    this.headerAlignment = 'center',
    this.logoSize = 'medium',
    this.showStoreEmail = true,
    this.showStorePhone = true,
    this.showStoreAddress = true,
    this.showTaxNumber = true,
    this.showPartyPhone = true,
    this.showPartyAddress = true,
    this.showRepresentativeName = true,
    this.showPaymentDetails = true,
    this.showDiscountColumn = true,
    this.showTaxColumn = true,
    this.showSignatureLine = true,
    this.signatureLabel = 'Authorized Signature',
    this.showBilingualOnPrint = true,
    this.headingsByType = const {},
    this.footersByType = const {},
    this.paperSizeByType = const {},
  });

  String headingFor(PrintableDocType type, BusinessSettings settings) {
    final custom = headingsByType[type.id]?.trim() ?? '';
    final resolved = custom.isNotEmpty
        ? custom
        : (type == PrintableDocType.sale &&
                settings.invoiceHeading.trim().isNotEmpty)
            ? settings.invoiceHeading.trim()
            : type.defaultHeading;
    if (type == PrintableDocType.sale) {
      return settings.resolveInvoiceHeading(resolved);
    }
    return resolved;
  }

  String footerFor(PrintableDocType type, BusinessSettings settings) {
    final custom = footersByType[type.id]?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    if (settings.receiptFooter.trim().isNotEmpty) {
      return settings.receiptFooter.trim();
    }
    return 'Thank you for your business!';
  }

  String paperSizeFor(PrintableDocType type, BusinessSettings settings) {
    final custom = paperSizeByType[type.id]?.trim() ?? '';
    if (custom.isNotEmpty) return custom;
    if (type == PrintableDocType.sale) return settings.receiptPaperSize;
    if (type == PrintableDocType.paymentReceipt) return '80mm';
    return 'a4';
  }

  double get logoHeightPx {
    switch (logoSize) {
      case 'small':
        return 34.0;
      case 'large':
        return 66.0;
      case 'medium':
      default:
        return 48.0;
    }
  }

  PrintDocumentConfig copyWith({
    double? baseFontSize,
    double? marginMm,
    String? accentColorHex,
    String? headerAlignment,
    String? logoSize,
    bool? showStoreEmail,
    bool? showStorePhone,
    bool? showStoreAddress,
    bool? showTaxNumber,
    bool? showPartyPhone,
    bool? showPartyAddress,
    bool? showRepresentativeName,
    bool? showPaymentDetails,
    bool? showDiscountColumn,
    bool? showTaxColumn,
    bool? showSignatureLine,
    String? signatureLabel,
    bool? showBilingualOnPrint,
    Map<String, String>? headingsByType,
    Map<String, String>? footersByType,
    Map<String, String>? paperSizeByType,
  }) {
    return PrintDocumentConfig(
      baseFontSize: baseFontSize ?? this.baseFontSize,
      marginMm: marginMm ?? this.marginMm,
      accentColorHex: accentColorHex ?? this.accentColorHex,
      headerAlignment: headerAlignment ?? this.headerAlignment,
      logoSize: logoSize ?? this.logoSize,
      showStoreEmail: showStoreEmail ?? this.showStoreEmail,
      showStorePhone: showStorePhone ?? this.showStorePhone,
      showStoreAddress: showStoreAddress ?? this.showStoreAddress,
      showTaxNumber: showTaxNumber ?? this.showTaxNumber,
      showPartyPhone: showPartyPhone ?? this.showPartyPhone,
      showPartyAddress: showPartyAddress ?? this.showPartyAddress,
      showRepresentativeName:
          showRepresentativeName ?? this.showRepresentativeName,
      showPaymentDetails: showPaymentDetails ?? this.showPaymentDetails,
      showDiscountColumn: showDiscountColumn ?? this.showDiscountColumn,
      showTaxColumn: showTaxColumn ?? this.showTaxColumn,
      showSignatureLine: showSignatureLine ?? this.showSignatureLine,
      signatureLabel: signatureLabel ?? this.signatureLabel,
      showBilingualOnPrint: showBilingualOnPrint ?? this.showBilingualOnPrint,
      headingsByType: headingsByType ?? this.headingsByType,
      footersByType: footersByType ?? this.footersByType,
      paperSizeByType: paperSizeByType ?? this.paperSizeByType,
    );
  }

  Map<String, dynamic> toMap() => {
        'baseFontSize': baseFontSize,
        'marginMm': marginMm,
        'accentColorHex': accentColorHex,
        'headerAlignment': headerAlignment,
        'logoSize': logoSize,
        'showStoreEmail': showStoreEmail,
        'showStorePhone': showStorePhone,
        'showStoreAddress': showStoreAddress,
        'showTaxNumber': showTaxNumber,
        'showPartyPhone': showPartyPhone,
        'showPartyAddress': showPartyAddress,
        'showRepresentativeName': showRepresentativeName,
        'showPaymentDetails': showPaymentDetails,
        'showDiscountColumn': showDiscountColumn,
        'showTaxColumn': showTaxColumn,
        'showSignatureLine': showSignatureLine,
        'signatureLabel': signatureLabel,
        'showBilingualOnPrint': showBilingualOnPrint,
        'headingsByType': headingsByType,
        'footersByType': footersByType,
        'paperSizeByType': paperSizeByType,
      };

  String toJson() => jsonEncode(toMap());

  factory PrintDocumentConfig.fromJson(String raw) {
    if (raw.trim().isEmpty) return const PrintDocumentConfig();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      Map<String, String> strMap(dynamic rawMap) {
        if (rawMap is! Map) return const {};
        return rawMap.map(
          (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
        );
      }

      return PrintDocumentConfig(
        baseFontSize: (map['baseFontSize'] as num?)?.toDouble() ?? 10.0,
        marginMm: (map['marginMm'] as num?)?.toDouble() ?? 8.0,
        accentColorHex: map['accentColorHex'] as String? ?? '#0F172A',
        headerAlignment: map['headerAlignment'] as String? ?? 'center',
        logoSize: map['logoSize'] as String? ?? 'medium',
        showStoreEmail: map['showStoreEmail'] as bool? ?? true,
        showStorePhone: map['showStorePhone'] as bool? ?? true,
        showStoreAddress: map['showStoreAddress'] as bool? ?? true,
        showTaxNumber: map['showTaxNumber'] as bool? ?? true,
        showPartyPhone: map['showPartyPhone'] as bool? ?? true,
        showPartyAddress: map['showPartyAddress'] as bool? ?? true,
        showRepresentativeName: map['showRepresentativeName'] as bool? ?? true,
        showPaymentDetails: map['showPaymentDetails'] as bool? ?? true,
        showDiscountColumn: map['showDiscountColumn'] as bool? ?? true,
        showTaxColumn: map['showTaxColumn'] as bool? ?? true,
        showSignatureLine: map['showSignatureLine'] as bool? ?? true,
        signatureLabel:
            map['signatureLabel'] as String? ?? 'Authorized Signature',
        showBilingualOnPrint: map['showBilingualOnPrint'] as bool? ?? true,
        headingsByType: strMap(map['headingsByType']),
        footersByType: strMap(map['footersByType']),
        paperSizeByType: strMap(map['paperSizeByType']),
      );
    } catch (_) {
      return const PrintDocumentConfig();
    }
  }
}
