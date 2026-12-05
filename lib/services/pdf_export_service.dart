import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/models.dart';
import 'app_logger.dart';
import 'fiscal_einvoice_service.dart';
import 'localization_service.dart';
import 'number_to_words_service.dart';
import 'urdu_font_service.dart';
import '../utils/currency_formatter.dart';

/// Generates vector PDF documents for Sales, Quotations, Purchases, and Reports,
/// respecting customizable [InvoiceLayout] templates, plus file export & email handoff.
class PdfExportService {
  PdfExportService._();

  static pw.Font? _cachedRegularFont;
  static pw.Font? _cachedBoldFont;
  static String? _cachedFontKey;
  static bool _fontLoadAttempted = false;

  static final RegExp _rtlScriptRegex = RegExp(
    r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
  );

  /// Returns `true` when [text] contains Arabic, Urdu, Persian, or Pashto characters.
  static bool containsRtlScript(String text) => _rtlScriptRegex.hasMatch(text);

  /// Preloads bundled Unicode/Arabic/Urdu fonts via Flutter's [rootBundle]
  /// so Release builds never depend on relative `File('assets/...')` lookups.
  static Future<void> preloadBundledFonts() async {
    if (_cachedRegularFont != null) return;
    try {
      final regData =
          await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf');
      _cachedRegularFont = pw.Font.ttf(regData);
    } catch (_) {
      // Optional bundled asset not present; _resolveUnicodeTheme falls back to system fonts.
    }
    try {
      final boldData =
          await rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf');
      _cachedBoldFont = pw.Font.ttf(boldData);
    } catch (_) {}
  }

  static pw.ThemeData? resolveUnicodeTheme([BusinessSettings? settings]) =>
      _resolveUnicodeTheme(settings);

  static pw.ThemeData? _resolveUnicodeTheme([BusinessSettings? settings]) {
    final desiredKey =
        (settings ?? PosLocalization.currentSettings)?.urduFontFamily ??
            UrduFontService.fontSystem;
    if (!_fontLoadAttempted || _cachedFontKey != desiredKey) {
      _fontLoadAttempted = true;
      _cachedFontKey = desiredKey;
      _cachedRegularFont = null;
      _cachedBoldFont = null;

      final selectedReg =
          UrduFontService.resolveFontFileOnDisk(desiredKey, bold: false);
      final selectedBold =
          UrduFontService.resolveFontFileOnDisk(desiredKey, bold: true);
      if (selectedReg != null) {
        try {
          _cachedRegularFont =
              pw.Font.ttf(ByteData.sublistView(selectedReg.readAsBytesSync()));
        } catch (_) {}
      }
      if (selectedBold != null) {
        try {
          _cachedBoldFont =
              pw.Font.ttf(ByteData.sublistView(selectedBold.readAsBytesSync()));
        } catch (_) {}
      }

      final winDir = Platform.environment['WINDIR'] ?? r'C:\Windows';
      final regularCandidates = <String>[
        'assets/fonts/NotoNaskhArabic-Regular.ttf',
        '$winDir\\Fonts\\NotoNaskhArabic-Regular.ttf',
        '$winDir\\Fonts\\tahoma.ttf',
        '$winDir\\Fonts\\arial.ttf',
        '$winDir\\Fonts\\segoeui.ttf',
      ];
      final boldCandidates = <String>[
        'assets/fonts/NotoNaskhArabic-Bold.ttf',
        '$winDir\\Fonts\\NotoNaskhArabic-Bold.ttf',
        '$winDir\\Fonts\\tahomabd.ttf',
        '$winDir\\Fonts\\arialbd.ttf',
        '$winDir\\Fonts\\segoeuib.ttf',
      ];
      if (_cachedRegularFont == null) {
        for (final path in regularCandidates) {
          try {
            final f = File(path);
            if (f.existsSync()) {
              final bytes = f.readAsBytesSync();
              _cachedRegularFont = pw.Font.ttf(ByteData.sublistView(bytes));
              break;
            }
          } catch (_) {}
        }
      }
      if (_cachedBoldFont == null) {
        for (final path in boldCandidates) {
          try {
            final f = File(path);
            if (f.existsSync()) {
              final bytes = f.readAsBytesSync();
              _cachedBoldFont = pw.Font.ttf(ByteData.sublistView(bytes));
              break;
            }
          } catch (_) {}
        }
      }
    }
    if (_cachedRegularFont == null) return null;
    return pw.ThemeData.withFont(
      base: _cachedRegularFont!,
      bold: _cachedBoldFont ?? _cachedRegularFont!,
      italic: _cachedRegularFont!,
      boldItalic: _cachedBoldFont ?? _cachedRegularFont!,
    );
  }

  static String _safeText(String input) {
    if (input.isEmpty) return input;
    final hasUnicodeFont = _resolveUnicodeTheme() != null;
    final mapped = input
        .replaceAll('₨', 'Rs.')
        .replaceAll('₹', 'Rs.')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('‒', '-')
        .replaceAll('―', '-')
        .replaceAll('•', '-')
        .replaceAll('◦', '-')
        .replaceAll('‣', '-')
        .replaceAll('⁃', '-')
        .replaceAll('■', '-')
        .replaceAll('□', '-')
        .replaceAll('▪', '-')
        .replaceAll('▫', '-')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('«', '"')
        .replaceAll('»', '"')
        .replaceAll('„', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('‚', "'")
        .replaceAll('‛', "'")
        .replaceAll('…', '...')
        .replaceAll('™', '(TM)')
        .replaceAll('©', '(C)')
        .replaceAll('®', '(R)')
        .replaceAll('°', ' deg')
        .replaceAll('×', 'x')
        .replaceAll('÷', '/')
        .replaceAll('±', '+/-')
        .replaceAll('¼', '1/4')
        .replaceAll('½', '1/2')
        .replaceAll('¾', '3/4')
        .replaceAll('№', 'No.')
        .replaceAll('\u00A0', ' ');

    if (hasUnicodeFont) {
      final buf = StringBuffer();
      for (final code in mapped.runes) {
        if (code >= 32 || code == 10 || code == 13 || code == 9) {
          buf.writeCharCode(code);
        }
      }
      return buf.toString();
    }

    final fallbackMapped = mapped
        .replaceAll('€', 'EUR')
        .replaceAll('£', 'GBP')
        .replaceAll('¥', 'JPY')
        .replaceAll('₩', 'KRW')
        .replaceAll('฿', 'THB')
        .replaceAll('₫', 'VND')
        .replaceAll('₱', 'PHP')
        .replaceAll('₪', 'ILS')
        .replaceAll('¢', 'c');

    final buf = StringBuffer();
    for (final code in fallbackMapped.runes) {
      if (code >= 32 && code <= 126) {
        buf.writeCharCode(code);
      } else if (code == 10 || code == 13 || code == 9) {
        buf.writeCharCode(code);
      } else {
        final replacement = _transliterateRune(code);
        if (replacement != null) {
          buf.write(replacement);
        } else {
          buf.write(' ');
        }
      }
    }
    return buf.toString();
  }

  static String? _transliterateRune(int code) {
    switch (code) {
      case 0x00E0:
      case 0x00E1:
      case 0x00E2:
      case 0x00E3:
      case 0x00E4:
      case 0x00E5:
      case 0x0101:
        return 'a';
      case 0x00C0:
      case 0x00C1:
      case 0x00C2:
      case 0x00C3:
      case 0x00C4:
      case 0x00C5:
      case 0x0100:
        return 'A';
      case 0x00E8:
      case 0x00E9:
      case 0x00EA:
      case 0x00EB:
      case 0x0113:
        return 'e';
      case 0x00C8:
      case 0x00C9:
      case 0x00CA:
      case 0x00CB:
      case 0x0112:
        return 'E';
      case 0x00EC:
      case 0x00ED:
      case 0x00EE:
      case 0x00EF:
      case 0x012B:
        return 'i';
      case 0x00CC:
      case 0x00CD:
      case 0x00CE:
      case 0x00CF:
      case 0x012A:
        return 'I';
      case 0x00F2:
      case 0x00F3:
      case 0x00F4:
      case 0x00F5:
      case 0x00F6:
      case 0x00F8:
      case 0x014D:
        return 'o';
      case 0x00D2:
      case 0x00D3:
      case 0x00D4:
      case 0x00D5:
      case 0x00D6:
      case 0x00D8:
      case 0x014C:
        return 'O';
      case 0x00F9:
      case 0x00FA:
      case 0x00FB:
      case 0x00FC:
      case 0x016B:
        return 'u';
      case 0x00D9:
      case 0x00DA:
      case 0x00DB:
      case 0x00DC:
      case 0x016A:
        return 'U';
      case 0x00E7:
        return 'c';
      case 0x00C7:
        return 'C';
      case 0x00F1:
        return 'n';
      case 0x00D1:
        return 'N';
      case 0x00FD:
      case 0x00FF:
        return 'y';
      case 0x00DD:
        return 'Y';
      case 0x00DF:
        return 'ss';
      case 0x00E6:
        return 'ae';
      case 0x00C6:
        return 'AE';
      case 0x0153:
        return 'oe';
      case 0x0152:
        return 'OE';
      default:
        return null;
    }
  }

  static PdfColor _parseHexColor(String hex,
      {PdfColor fallback = PdfColors.blueGrey900}) {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6 || clean.length == 8) {
      try {
        final full = clean.length == 6 ? 'FF$clean' : clean;
        return PdfColor.fromInt(int.parse(full, radix: 16));
      } catch (e, st) {
        AppLogger.warning(
            'PdfExportService', 'Invalid hex color "$hex"', e, st);
      }
    }
    return fallback;
  }

  static PdfPageFormat _resolvePageFormat({
    required String paperSize,
    required String orientation,
  }) {
    final size = paperSize.toLowerCase();
    if (size == '58mm' || size == '58mm thermal') return PdfPageFormat.roll57;
    if (size == '80mm' || size == '80mm pos') return PdfPageFormat.roll80;
    if (orientation.toLowerCase() == 'landscape') {
      return PdfPageFormat.a4.landscape;
    }
    return PdfPageFormat.a4;
  }

  static pw.MemoryImage? _tryLoadImage(String path) {
    final clean = path.trim();
    if (clean.isEmpty) return null;
    try {
      final f = File(clean);
      if (!f.existsSync()) return null;
      final lower = clean.toLowerCase();
      if (!(lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg'))) {
        return null;
      }
      final data = f.readAsBytesSync();
      if (data.isEmpty) return null;
      return pw.MemoryImage(data);
    } catch (e, st) {
      AppLogger.warning(
          'PdfExportService', 'Failed reading image "$clean"', e, st);
      return null;
    }
  }

  /// Generates a Sales Invoice or Quotation PDF following [layout] & [settings].
  static Future<Uint8List> generateSalePdf({
    required Sale sale,
    required BusinessSettings settings,
    InvoiceLayout? layout,
    String? paperSizeOverride,
    double? customerPreviousBalance,
    Map<int, String>? productImagePathsById,
  }) async {
    final activeLayout = layout ?? InvoiceLayout.fromBusinessSettings(settings);
    final paperSize = paperSizeOverride ?? activeLayout.paperSize;
    final pageFormat = _resolvePageFormat(
      paperSize: paperSize,
      orientation: activeLayout.paperOrientation,
    );
    final isThermalRoll = paperSize.toLowerCase().contains('58mm') ||
        paperSize.toLowerCase().contains('80mm');
    final accent = _parseHexColor(activeLayout.highlightColor);
    final rawCur = _safeText(
        settings.currencySymbol.isNotEmpty ? settings.currencySymbol : 'Rs.');
    final cur = rawCur.trim().isNotEmpty ? rawCur.trim() : 'Rs.';
    final baseFont = activeLayout.fontSize.clamp(7.5, 14.0).toDouble();
    final logoImg =
        activeLayout.showLogo ? _tryLoadImage(settings.logoPath) : null;

    final theme = _resolveUnicodeTheme(settings);
    final doc = pw.Document(theme: theme);
    String tr(String key) =>
        _safeText(PosLocalization.tr(key, settings: settings));
    final isRtlDoc = containsRtlScript(settings.businessName) ||
        containsRtlScript(sale.customerName) ||
        (sale.items?.any((it) => containsRtlScript(it.displayName)) ?? false) ||
        const {'ar', 'ur', 'fa', 'ps'}
            .contains(settings.activePrimaryLanguage.toLowerCase());

    final compHeader =
        FiscalEInvoiceService.getComplianceReceiptHeader(settings);
    final headingText = sale.isQuotation
        ? tr('QUOTATION / ESTIMATE')
        : (compHeader != null
            ? _safeText(compHeader)
            : _safeText(
                settings.resolveInvoiceHeading(activeLayout.invoiceHeading),
              ));

    pw.Widget buildHeader() {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Expanded(
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (logoImg != null) ...[
                      pw.Container(
                        width: isThermalRoll ? 34 : 52,
                        height: isThermalRoll ? 34 : 52,
                        child: pw.Image(logoImg, fit: pw.BoxFit.contain),
                      ),
                      pw.SizedBox(width: 10),
                    ],
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          if (activeLayout.showBusinessName)
                            pw.Text(
                              _safeText(settings.businessName.toUpperCase()),
                              style: pw.TextStyle(
                                fontSize:
                                    isThermalRoll ? baseFont + 2 : baseFont + 6,
                                fontWeight: pw.FontWeight.bold,
                                color: accent,
                              ),
                            ),
                          if (settings.branchName.isNotEmpty)
                            pw.Text(
                              _safeText(settings.branchName),
                              style: pw.TextStyle(
                                  fontSize: baseFont,
                                  fontWeight: pw.FontWeight.bold),
                            ),
                          if (activeLayout.showAddress &&
                              settings.address.isNotEmpty)
                            pw.Text(_safeText(settings.address),
                                style: pw.TextStyle(fontSize: baseFont - 1)),
                          if (activeLayout.showPhone &&
                              settings.phone.isNotEmpty)
                            pw.Text(
                                _safeText('${tr('Tel')}: ${settings.phone}'),
                                style: pw.TextStyle(fontSize: baseFont - 1)),
                          if (activeLayout.showEmail &&
                              settings.email.isNotEmpty)
                            pw.Text(
                                _safeText('${tr('Email')}: ${settings.email}'),
                                style: pw.TextStyle(fontSize: baseFont - 1)),
                          if (settings.enableTax &&
                              activeLayout.showTaxNumber &&
                              settings.taxNumber.isNotEmpty)
                            pw.Text(
                                _safeText(
                                    '${tr('NTN / Tax ID')}: ${settings.taxNumber}'),
                                style: pw.TextStyle(fontSize: baseFont - 1)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: accent,
                  borderRadius:
                      const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Text(
                  headingText,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontWeight: pw.FontWeight.bold,
                    fontSize: isThermalRoll ? baseFont : baseFont + 2,
                  ),
                ),
              ),
            ],
          ),
          if (activeLayout.headerText.trim().isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              _safeText(tr(activeLayout.headerText)),
              style: pw.TextStyle(fontSize: baseFont - 0.5),
            ),
          ],
          pw.SizedBox(height: 8),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              border: pw.Border.all(color: PdfColors.grey300),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      _safeText('${tr('Invoice #')}: ${sale.invoiceNo}'),
                      style: pw.TextStyle(
                          fontSize: baseFont, fontWeight: pw.FontWeight.bold),
                    ),
                    pw.Text(
                      _safeText(
                          '${tr('Customer')}: ${sale.customerName.trim().toLowerCase() == 'walk-in customer' ? tr('Walk-in Customer') : sale.customerName}'),
                      style: pw.TextStyle(fontSize: baseFont - 0.5),
                    ),
                    if (sale.representativeName.trim().isNotEmpty)
                      pw.Text(
                        _safeText(
                            '${tr('Salesman / Handover')}: ${sale.representativeName.trim()}'),
                        style: pw.TextStyle(fontSize: baseFont - 0.5),
                      ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      _safeText('${tr('Date')}: ${sale.createdAt}'),
                      style: pw.TextStyle(fontSize: baseFont - 0.5),
                    ),
                    pw.Text(
                      _safeText(
                          '${tr('Status')}: ${tr(sale.saleStatus.toUpperCase())} | ${tr(sale.paymentMethod.toUpperCase())}'),
                      style: pw.TextStyle(fontSize: baseFont - 0.5),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    final items = sale.items ?? const <SaleItem>[];

    pw.Widget buildItemsTable() {
      final showSku = !isThermalRoll && activeLayout.showSku;
      final showBatch = !isThermalRoll && activeLayout.showBatch;
      final showExpiry = !isThermalRoll && activeLayout.showExpiry;
      final showImg = !isThermalRoll && activeLayout.showImage;

      final headers = <String>[
        if (showImg) tr('Img'),
        tr('Item Description'),
        if (showSku) tr('SKU'),
        if (showBatch) tr('Batch'),
        if (showExpiry) tr('Expiry'),
        tr('Qty'),
        tr('Rate'),
        tr('Disc'),
        tr('Total'),
      ];

      final tableRows = <pw.TableRow>[
        pw.TableRow(
          decoration: pw.BoxDecoration(color: accent),
          children: headers
              .map(
                (h) => pw.Padding(
                  padding:
                      const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                  child: pw.Text(
                    h,
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontWeight: pw.FontWeight.bold,
                      fontSize: baseFont - 0.5,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ];

      for (int idx = 0; idx < items.length; idx++) {
        final it = items[idx];
        final qtyStr = it.quantity % 1 == 0
            ? it.quantity.toInt().toString()
            : it.quantity.toStringAsFixed(2);
        final img = showImg && productImagePathsById != null
            ? _tryLoadImage(productImagePathsById[it.productId] ?? '')
            : null;

        pw.Widget cell(String text,
                {pw.TextAlign align = pw.TextAlign.left, bool bold = false}) =>
            pw.Padding(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
              child: pw.Text(
                _safeText(text),
                textAlign: align,
                style: pw.TextStyle(
                  fontSize: baseFont - 0.8,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                ),
              ),
            );

        tableRows.add(
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: idx.isOdd ? PdfColors.grey50 : PdfColors.white,
            ),
            children: [
              if (showImg)
                pw.Padding(
                  padding: const pw.EdgeInsets.all(3),
                  child: img != null
                      ? pw.Image(img,
                          width: 20, height: 20, fit: pw.BoxFit.cover)
                      : pw.Text('-',
                          style: pw.TextStyle(fontSize: baseFont - 1)),
                ),
              cell(
                it.displayName + (activeLayout.showBrand ? '' : ''),
                bold: true,
              ),
              if (showSku) cell(it.sku.isEmpty ? '-' : it.sku),
              if (showBatch) cell(it.batchNumber ?? '-'),
              if (showExpiry) cell(it.expiryDate ?? '-'),
              cell(qtyStr, align: pw.TextAlign.right),
              cell(it.unitPrice.toStringAsFixed(2), align: pw.TextAlign.right),
              cell(
                it.resolvedDiscountAmount > 0
                    ? it.formatDiscountTag(cur)
                    : '0.00',
                align: pw.TextAlign.right,
              ),
              cell(it.subtotal.toStringAsFixed(2),
                  align: pw.TextAlign.right, bold: true),
            ],
          ),
        );
      }

      return pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
        children: tableRows,
      );
    }

    pw.Widget buildSummaryAndFooter() {
      final words = activeLayout.showTotalInWords
          ? NumberToWordsService.convert(
              sale.totalAmount,
              language: 'en',
              currencySymbol: cur,
              currencyCode: settings.currencyCode,
            )
          : '';

      pw.Widget totalLine(String label, String val, {bool bold = false}) =>
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  _safeText(label),
                  style: pw.TextStyle(
                    fontSize: baseFont,
                    fontWeight:
                        bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  ),
                ),
                pw.Text(
                  _safeText(val),
                  style: pw.TextStyle(
                    fontSize: baseFont,
                    fontWeight:
                        bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  ),
                ),
              ],
            ),
          );

      final totalsBox = pw.Container(
        width: isThermalRoll ? double.infinity : 210,
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: PdfColors.grey50,
          border: pw.Border.all(color: PdfColors.grey300),
        ),
        child: pw.Column(
          children: [
            totalLine(
                tr(activeLayout.subTotalLabel),
                CurrencyFormatter.exact((sale.subtotal).toDouble(),
                    currency: cur)),
            if (sale.discount > 0)
              totalLine(tr(activeLayout.discountLabel),
                  '-${CurrencyFormatter.exact((sale.discount).toDouble(), currency: cur)}'),
            if (settings.enableTax && sale.taxAmount > 0) ...[
              if (sale.taxBreakdownMap.isNotEmpty)
                for (final entry in sale.taxBreakdownMap.entries)
                  totalLine(entry.key,
                      '+${CurrencyFormatter.exact((entry.value).toDouble(), currency: cur)}')
              else
                totalLine(tr(activeLayout.taxLabel),
                    '+${CurrencyFormatter.exact((sale.taxAmount).toDouble(), currency: cur)}'),
            ],
            if (sale.shipping > 0)
              totalLine(tr('Shipping / Delivery'),
                  '+${CurrencyFormatter.exact((sale.shipping).toDouble(), currency: cur)}'),
            pw.Divider(),
            totalLine(
              tr(activeLayout.totalLabel),
              CurrencyFormatter.exact((sale.totalAmount).toDouble(),
                  currency: cur),
              bold: true,
            ),
            totalLine(
                tr('Paid'),
                CurrencyFormatter.exact((sale.paidAmount).toDouble(),
                    currency: cur)),
            if (sale.dueAmount > 0)
              totalLine(
                  tr('Balance Due'),
                  CurrencyFormatter.exact((sale.dueAmount).toDouble(),
                      currency: cur),
                  bold: true),
          ],
        ),
      );

      final notesAndQrColumn = pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (words.isNotEmpty)
            pw.Text(
              _safeText('${tr('In Words')}: $words'),
              style: pw.TextStyle(fontSize: baseFont - 1),
            ),
          if (activeLayout.showCustomerBalance &&
              customerPreviousBalance != null &&
              customerPreviousBalance > 0) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              _safeText(
                '${tr('Previous Khata Balance')}: ${CurrencyFormatter.exact((customerPreviousBalance).toDouble(), currency: cur)}',
              ),
              style: pw.TextStyle(
                  fontSize: baseFont - 0.5, fontWeight: pw.FontWeight.bold),
            ),
          ],
          if (activeLayout.showQrCode) ...[
            pw.SizedBox(height: 8),
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: FiscalEInvoiceService.getQrPayloadForSale(
                sale: sale,
                settings: settings,
              ),
              width: isThermalRoll ? 48 : 58,
              height: isThermalRoll ? 48 : 58,
            ),
          ],
        ],
      );

      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.SizedBox(height: 10),
          if (isThermalRoll) ...[
            totalsBox,
            pw.SizedBox(height: 8),
            notesAndQrColumn,
          ] else
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(child: notesAndQrColumn),
                pw.SizedBox(width: 16),
                totalsBox,
              ],
            ),
          if (activeLayout.showBarcode && sale.invoiceNo.trim().isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Center(
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.code128(),
                data: _safeText(sale.invoiceNo),
                width: isThermalRoll ? 130 : 180,
                height: 32,
                drawText: true,
                textStyle: _cachedRegularFont != null
                    ? pw.TextStyle(font: _cachedRegularFont, fontSize: 8)
                    : null,
              ),
            ),
          ],
          if (activeLayout.termsText.trim().isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              _safeText(
                  '${tr('Terms & Conditions')}: ${tr(activeLayout.termsText)}'),
              style: pw.TextStyle(
                  fontSize: baseFont - 1.2, color: PdfColors.grey700),
            ),
          ],
          if (activeLayout.showSignature && !isThermalRoll) ...[
            pw.SizedBox(height: 22),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.Column(
                  children: [
                    pw.Container(
                        width: 140, height: 0.8, color: PdfColors.grey600),
                    pw.SizedBox(height: 3),
                    pw.Text(
                      _safeText(tr(activeLayout.signatureLabel)),
                      style: pw.TextStyle(fontSize: baseFont - 1),
                    ),
                  ],
                ),
              ],
            ),
          ],
          if (activeLayout.footerText.trim().isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Center(
              child: pw.Text(
                _safeText(activeLayout.footerText),
                style: pw.TextStyle(
                    fontSize: baseFont - 0.5, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ],
        ],
      );
    }

    if (isThermalRoll) {
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          textDirection: isRtlDoc ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              buildHeader(),
              pw.SizedBox(height: 8),
              buildItemsTable(),
              buildSummaryAndFooter(),
            ],
          ),
        ),
      );
    } else {
      doc.addPage(
        pw.MultiPage(
          pageFormat: pageFormat,
          textDirection: isRtlDoc ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          build: (_) => [
            buildHeader(),
            pw.SizedBox(height: 12),
            buildItemsTable(),
            buildSummaryAndFooter(),
          ],
        ),
      );
    }

    return doc.save();
  }

  /// Generates a Quotation PDF wrapper around [generateSalePdf].
  static Future<Uint8List> generateQuotationPdf({
    required Sale quotation,
    required BusinessSettings settings,
    InvoiceLayout? layout,
  }) =>
      generateSalePdf(
        sale: quotation,
        settings: settings,
        layout: layout,
        paperSizeOverride: 'a4',
      );

  /// Generates an A4 Purchase Order / Goods Receipt PDF.
  static Future<Uint8List> generatePurchasePdf({
    required Purchase purchase,
    required BusinessSettings settings,
  }) async {
    final theme = _resolveUnicodeTheme(settings);
    final doc = pw.Document(theme: theme);
    String tr(String key) =>
        _safeText(PosLocalization.tr(key, settings: settings));
    final items = purchase.getItems();
    final isRtlDoc = containsRtlScript(settings.businessName) ||
        containsRtlScript(purchase.supplierName) ||
        items.any(
            (it) => containsRtlScript((it['product_name'] ?? '').toString())) ||
        const {'ar', 'ur', 'fa', 'ps'}
            .contains(settings.activePrimaryLanguage.toLowerCase());
    final rawCur = _safeText(
        settings.currencySymbol.isNotEmpty ? settings.currencySymbol : 'Rs.');
    final cur = rawCur.trim().isNotEmpty ? rawCur.trim() : 'Rs.';
    final logoImg = _tryLoadImage(settings.logoPath);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: isRtlDoc ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        build: (_) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Row(
                children: [
                  if (logoImg != null) ...[
                    pw.Image(logoImg, width: 48, height: 48),
                    pw.SizedBox(width: 10),
                  ],
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        _safeText(settings.businessName.toUpperCase()),
                        style: const pw.TextStyle(
                            fontSize: 16, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text(
                          _safeText(
                              '${tr('Branch')}: ${purchase.locationName}'),
                          style: const pw.TextStyle(fontSize: 10)),
                      if (settings.phone.isNotEmpty)
                        pw.Text(_safeText('${tr('Tel')}: ${settings.phone}'),
                            style: const pw.TextStyle(fontSize: 9)),
                    ],
                  ),
                ],
              ),
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                color: PdfColors.indigo900,
                child: pw.Text(
                  tr('PURCHASE VOUCHER / GRN'),
                  style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 11),
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey100,
              border: pw.Border.all(color: PdfColors.grey300),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                        _safeText('${tr('PO / Ref No')}: ${purchase.refNo}'),
                        style: const pw.TextStyle(
                            fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    pw.Text(
                        _safeText(
                            '${tr('Supplier')}: ${purchase.supplierName}'),
                        style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(_safeText('${tr('Date')}: ${purchase.createdAt}'),
                        style: const pw.TextStyle(fontSize: 10)),
                    pw.Text(
                        _safeText(
                            '${tr('Status')}: ${tr(purchase.status.toUpperCase())} | ${tr('Pay')}: ${tr(purchase.paymentStatus.toUpperCase())}'),
                        style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: [
              tr('Product'),
              tr('Qty'),
              tr('Unit Cost'),
              tr('Subtotal'),
            ],
            headerStyle: const pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 10),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColors.indigo900),
            cellStyle: const pw.TextStyle(fontSize: 9.5),
            data: items.map((it) {
              final qty = (it['quantity'] as num?)?.toDouble() ?? 1.0;
              final cost = (it['purchase_price'] as num?)?.toDouble() ??
                  (it['unit_cost'] as num?)?.toDouble() ??
                  0.0;
              final sub = (it['subtotal'] as num?)?.toDouble() ?? (qty * cost);
              return [
                _safeText((it['product_name'] ?? 'Product').toString()),
                qty % 1 == 0 ? qty.toInt().toString() : qty.toStringAsFixed(2),
                CurrencyFormatter.exact((cost).toDouble(), currency: cur),
                CurrencyFormatter.exact((sub).toDouble(), currency: cur),
              ];
            }).toList(),
          ),
          pw.SizedBox(height: 14),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Container(
              width: 220,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300)),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('${tr('Total Purchase')}:',
                          style: const pw.TextStyle(
                              fontWeight: pw.FontWeight.bold, fontSize: 10)),
                      pw.Text(
                          CurrencyFormatter.exact(
                              (purchase.totalAmount).toDouble(),
                              currency: cur),
                          style: const pw.TextStyle(
                              fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    ],
                  ),
                  pw.SizedBox(height: 3),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('${tr('Paid Amount')}:',
                          style: const pw.TextStyle(fontSize: 10)),
                      pw.Text(
                          CurrencyFormatter.exact(
                              (purchase.paidAmount).toDouble(),
                              currency: cur),
                          style: const pw.TextStyle(fontSize: 10)),
                    ],
                  ),
                  if (purchase.dueAmount > 0) ...[
                    pw.SizedBox(height: 3),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('${tr('Payable Due')}:',
                            style: const pw.TextStyle(
                                fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        pw.Text(
                            CurrencyFormatter.exact(
                                (purchase.dueAmount).toDouble(),
                                currency: cur),
                            style: const pw.TextStyle(
                                fontWeight: pw.FontWeight.bold, fontSize: 10)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// Generates a multi-page A4 Business Report PDF from structured tabular rows & KPIs.
  static Future<Uint8List> generateReportPdf({
    required String title,
    required String subtitle,
    required List<String> headers,
    required List<List<String>> rows,
    required BusinessSettings settings,
    Map<String, String>? summaryMetrics,
  }) async {
    final theme = _resolveUnicodeTheme(settings);
    final doc = pw.Document(theme: theme);
    String tr(String key) =>
        _safeText(PosLocalization.tr(key, settings: settings));
    final isRtlDoc = containsRtlScript(settings.businessName) ||
        containsRtlScript(title) ||
        containsRtlScript(subtitle) ||
        headers.any(containsRtlScript) ||
        rows.any((r) => r.any(containsRtlScript)) ||
        const {'ar', 'ur', 'fa', 'ps'}
            .contains(settings.activePrimaryLanguage.toLowerCase());
    final logoImg = _tryLoadImage(settings.logoPath);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: isRtlDoc ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        build: (_) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Row(
                children: [
                  if (logoImg != null) ...[
                    pw.Image(logoImg, width: 42, height: 42),
                    pw.SizedBox(width: 10),
                  ],
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        _safeText(settings.businessName.toUpperCase()),
                        style: const pw.TextStyle(
                            fontSize: 15, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text(_safeText(title),
                          style: const pw.TextStyle(
                              fontSize: 12,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColors.indigo900)),
                      pw.Text(_safeText(subtitle),
                          style: const pw.TextStyle(
                              fontSize: 9, color: PdfColors.grey700)),
                    ],
                  ),
                ],
              ),
              pw.Text(
                _safeText(
                    '${tr('Generated')} ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}'),
                style:
                    const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          if (summaryMetrics != null && summaryMetrics.isNotEmpty) ...[
            pw.Wrap(
              spacing: 8,
              runSpacing: 8,
              children: summaryMetrics.entries
                  .map(
                    (e) => pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.grey100,
                        border: pw.Border.all(color: PdfColors.grey300),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(_safeText(e.key),
                              style: const pw.TextStyle(
                                  fontSize: 8, color: PdfColors.grey700)),
                          pw.Text(_safeText(e.value),
                              style: const pw.TextStyle(
                                  fontSize: 11,
                                  fontWeight: pw.FontWeight.bold)),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
            pw.SizedBox(height: 12),
          ],
          pw.TableHelper.fromTextArray(
            headers: headers.map(_safeText).toList(),
            data: rows.map((r) => r.map(_safeText).toList()).toList(),
            headerStyle: const pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 9),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColors.blueGrey900),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// Saves PDF bytes to the user Downloads folder (or [directoryOverride] in tests).
  static Future<File> savePdfFile(
    Uint8List bytes,
    String baseName, {
    Directory? directoryOverride,
  }) async {
    Directory targetDir;
    if (directoryOverride != null) {
      targetDir = directoryOverride;
    } else {
      final userProfile =
          Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
      final dl = Directory('$userProfile\\Downloads');
      targetDir = dl.existsSync() ? dl : Directory.systemTemp;
    }
    if (!targetDir.existsSync()) {
      targetDir.createSync(recursive: true);
    }
    final cleanBase = baseName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final outFile = File(
        '${targetDir.path}${Platform.pathSeparator}${cleanBase}_$stamp.pdf');
    await outFile.writeAsBytes(bytes, flush: true);
    return outFile;
  }

  /// Opens saved PDF using the OS default PDF handler without `cmd.exe /c start` shell injection.
  static Future<bool> openPdfFile(File file) async {
    try {
      if (!file.existsSync()) return false;
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [file.path]);
        return true;
      } else if (Platform.isMacOS) {
        await Process.run('open', [file.path]);
        return true;
      }
      await Process.run('xdg-open', [file.path]);
      return true;
    } catch (e, st) {
      AppLogger.warning(
          'PdfExportService', 'Failed opening PDF file "${file.path}"', e, st);
      return false;
    }
  }

  /// Exports [bytes] to a PDF file and opens the user's default mail client with prefilled
  /// invoice details (`mailto:`) without shell splitting on `&` or command injection.
  static Future<File> emailPdfInvoice({
    required Uint8List bytes,
    required String baseName,
    String recipientEmail = '',
    required String subject,
    required String body,
    Directory? directoryOverride,
  }) async {
    final savedFile = await savePdfFile(
      bytes,
      baseName,
      directoryOverride: directoryOverride,
    );
    final enrichedBody =
        '$body\n\n---\nPDF Invoice Saved At:\n${savedFile.path}\n(Please attach this generated PDF file before sending.)';
    final uri = Uri(
      scheme: 'mailto',
      path: recipientEmail.trim(),
      query:
          'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(enrichedBody)}',
    );
    try {
      if (Platform.isWindows) {
        await Process.run(
          'powershell',
          [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            r'Start-Process -FilePath $env:SMARTPOS_TARGET_URI',
          ],
          environment: {'SMARTPOS_TARGET_URI': uri.toString()},
        );
      } else if (Platform.isMacOS) {
        await Process.run('open', [uri.toString()]);
      } else {
        await Process.run('xdg-open', [uri.toString()]);
      }
    } catch (e, st) {
      AppLogger.warning(
          'PdfExportService', 'Failed opening mailto client', e, st);
    }
    return savedFile;
  }
}
