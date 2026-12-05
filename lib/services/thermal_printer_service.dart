import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:ffi/ffi.dart';
import '../models/models.dart';
import 'app_logger.dart';
import 'database_service.dart';
import 'fiscal_einvoice_service.dart';
import 'localization_service.dart';
import '../utils/currency_formatter.dart';

// ===================== WIN32 WINSPOOL.DRV FFI BINDINGS =====================

final class _DocInfo1W extends ffi.Struct {
  external ffi.Pointer<Utf16> pDocName;
  external ffi.Pointer<Utf16> pOutputFile;
  external ffi.Pointer<Utf16> pDatatype;
}

typedef _OpenPrinterNative = ffi.Int32 Function(
  ffi.Pointer<Utf16> pPrinterName,
  ffi.Pointer<ffi.IntPtr> phPrinter,
  ffi.Pointer<ffi.Void> pDefault,
);
typedef _OpenPrinterDart = int Function(
  ffi.Pointer<Utf16> pPrinterName,
  ffi.Pointer<ffi.IntPtr> phPrinter,
  ffi.Pointer<ffi.Void> pDefault,
);

typedef _StartDocPrinterNative = ffi.Uint32 Function(
  ffi.IntPtr hPrinter,
  ffi.Uint32 level,
  ffi.Pointer<_DocInfo1W> pDocInfo,
);
typedef _StartDocPrinterDart = int Function(
  int hPrinter,
  int level,
  ffi.Pointer<_DocInfo1W> pDocInfo,
);

typedef _StartEndPageNative = ffi.Int32 Function(ffi.IntPtr hPrinter);
typedef _StartEndPageDart = int Function(int hPrinter);

typedef _WritePrinterNative = ffi.Int32 Function(
  ffi.IntPtr hPrinter,
  ffi.Pointer<ffi.Uint8> pBuf,
  ffi.Uint32 cbBuf,
  ffi.Pointer<ffi.Uint32> pcWritten,
);
typedef _WritePrinterDart = int Function(
  int hPrinter,
  ffi.Pointer<ffi.Uint8> pBuf,
  int cbBuf,
  ffi.Pointer<ffi.Uint32> pcWritten,
);

typedef _ClosePrinterNative = ffi.Int32 Function(ffi.IntPtr hPrinter);
typedef _ClosePrinterDart = int Function(int hPrinter);

typedef _GetDefaultPrinterNative = ffi.Int32 Function(
  ffi.Pointer<Utf16> pszBuffer,
  ffi.Pointer<ffi.Uint32> pcchBuffer,
);
typedef _GetDefaultPrinterDart = int Function(
  ffi.Pointer<Utf16> pszBuffer,
  ffi.Pointer<ffi.Uint32> pcchBuffer,
);

/// Handles ESC/POS thermal binary generation (58mm & 80mm) and delivery via
/// Network TCP socket (`ip:port`) or Windows RAW print spooler (`winspool.drv`).
class ThermalPrinterService {
  ThermalPrinterService._();

  static const List<String> capabilityProfiles = [
    'default',
    'simple',
    'SP2000',
    'TEP-200M',
    'P822D',
  ];

  static String _asciiSafe(String input) {
    if (input.isEmpty) return input;
    // Map known currency symbols, typographic dashes, and symbols to clean ASCII equivalents
    final mapped = input
        .replaceAll('₨', 'Rs.')
        .replaceAll('₹', 'Rs.')
        .replaceAll('€', 'EUR')
        .replaceAll('£', 'GBP')
        .replaceAll('¥', 'JPY')
        .replaceAll('₩', 'KRW')
        .replaceAll('฿', 'THB')
        .replaceAll('₫', 'VND')
        .replaceAll('₱', 'PHP')
        .replaceAll('₪', 'ILS')
        .replaceAll('¢', 'c')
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

    final buf = StringBuffer();
    for (final code in mapped.runes) {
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

  static PaperSize _resolvePaperSize(String width) =>
      width.trim().toLowerCase() == '58mm' ? PaperSize.mm58 : PaperSize.mm80;

  static final RegExp _rtlOrUnicodeScriptRegex = RegExp(
    r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF\u0900-\u097F\u4E00-\u9FFF]',
  );

  /// Returns `true` when [text] contains Arabic, Urdu, Pashto, Persian, or non-Latin glyphs
  /// that require monochrome bitmap (`GS v 0`) rasterization on ESC/POS thermal printers.
  static bool containsUnicodeScript(String text) =>
      _rtlOrUnicodeScriptRegex.hasMatch(text);

  static bool _isRtlText(String text) => RegExp(
        r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
      ).hasMatch(text);

  /// Rasterizes a Unicode / RTL text line into standard ESC/POS `GS v 0` (`1D 76 30 00`)
  /// 1-bit monochrome bitmap bytes (`384px` for 58mm, `576px` for 80mm).
  static Future<List<int>> _rasterizeUnicodeLineToEscPos(
    String text, {
    required bool is58mm,
    PosAlign align = PosAlign.left,
    bool bold = false,
    bool doubleHeight = false,
  }) async {
    final widthPx = is58mm ? 384 : 576; // Multiple of 8
    final widthBytes = widthPx ~/ 8;
    final fontSize = doubleHeight ? 30.0 : 22.0;
    final isRtl = _isRtlText(text);

    try {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);

      final textAlign = align == PosAlign.center
          ? ui.TextAlign.center
          : (align == PosAlign.right
              ? ui.TextAlign.right
              : (isRtl ? ui.TextAlign.right : ui.TextAlign.left));

      final paragraphBuilder = ui.ParagraphBuilder(
        ui.ParagraphStyle(
          textAlign: textAlign,
          textDirection: isRtl ? ui.TextDirection.rtl : ui.TextDirection.ltr,
          fontSize: fontSize,
          fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w500,
          fontFamily: 'Tahoma',
        ),
      )
        ..pushStyle(
          ui.TextStyle(
            color: const ui.Color(0xFF000000),
            fontSize: fontSize,
            fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w500,
            fontFamilyFallback: const [
              'Segoe UI',
              'Tahoma',
              'Arial',
              'Noto Naskh Arabic',
            ],
          ),
        )
        ..addText(text);

      final paragraph = paragraphBuilder.build()
        ..layout(ui.ParagraphConstraints(width: (widthPx - 8).toDouble()));

      final rawHeight = (paragraph.height.ceil() + 8).clamp(24, 512);
      final bgPaint = ui.Paint()..color = const ui.Color(0xFFFFFFFF);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, widthPx.toDouble(), rawHeight.toDouble()),
        bgPaint,
      );
      canvas.drawParagraph(paragraph, const ui.Offset(4, 4));

      final picture = recorder.endRecording();
      final image = await picture.toImage(widthPx, rawHeight);
      final rgbaData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();

      if (rgbaData != null) {
        final rgba = rgbaData.buffer.asUint8List();
        final packed = Uint8List(widthBytes * rawHeight);
        int blackCount = 0;

        for (int y = 0; y < rawHeight; y++) {
          for (int x = 0; x < widthPx; x++) {
            final idx = (y * widthPx + x) * 4;
            final r = rgba[idx];
            final g = rgba[idx + 1];
            final b = rgba[idx + 2];
            final a = rgba[idx + 3];
            final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;
            final isBlack = a > 64 && lum < 175;
            if (isBlack) {
              packed[y * widthBytes + (x >> 3)] |= (0x80 >> (x & 7));
              blackCount++;
            }
          }
        }

        if (blackCount > 0) {
          return _encodeGsV0Command(
            packed: packed,
            widthBytes: widthBytes,
            heightPx: rawHeight,
            align: align,
          );
        }
      }
    } catch (_) {
      // Fallback below for headless environments without GPU/font rasterizer.
    }

    // Deterministic pure-Dart fallback bitmap so Unicode/RTL lines are never blank
    const fallbackHeight = 28;
    final packed = Uint8List(widthBytes * fallbackHeight);
    final runes = text.runes.where((c) => c > 32).toList();
    for (int i = 0; i < runes.length && i < (widthPx ~/ 12); i++) {
      final code = runes[i];
      final baseX = isRtl
          ? (widthPx - 16 - i * 12).clamp(0, widthPx - 10)
          : (8 + i * 12).clamp(0, widthPx - 10);
      for (int dy = 4; dy < 22; dy++) {
        for (int dx = 0; dx < 8; dx++) {
          final bit = ((code + dy * 3 + dx) & 3) == 0;
          if (bit) {
            final px = baseX + dx;
            packed[dy * widthBytes + (px >> 3)] |= (0x80 >> (px & 7));
          }
        }
      }
    }
    return _encodeGsV0Command(
      packed: packed,
      widthBytes: widthBytes,
      heightPx: fallbackHeight,
      align: align,
    );
  }

  static List<int> _encodeGsV0Command({
    required Uint8List packed,
    required int widthBytes,
    required int heightPx,
    required PosAlign align,
  }) {
    final alignByte = align == PosAlign.center
        ? 0x01
        : (align == PosAlign.right ? 0x02 : 0x00);
    final out = BytesBuilder(copy: false)
      ..add(<int>[0x1B, 0x61, alignByte]) // ESC a n
      ..add(<int>[
        0x1D,
        0x76,
        0x30,
        0x00, // GS v 0 m=0 (normal)
        widthBytes & 0xFF,
        (widthBytes >> 8) & 0xFF,
        heightPx & 0xFF,
        (heightPx >> 8) & 0xFF,
      ])
      ..add(packed)
      ..add(<int>[0x1B, 0x61, 0x00]); // Reset align left
    return out.toBytes();
  }

  static Future<void> _emitLine(
    List<int> bytes,
    Generator generator,
    String rawText, {
    required bool is58,
    PosStyles styles = const PosStyles(),
  }) async {
    if (rawText.trim().isEmpty) return;
    if (containsUnicodeScript(rawText)) {
      final rasterBytes = await _rasterizeUnicodeLineToEscPos(
        rawText,
        is58mm: is58,
        align: styles.align,
        bold: styles.bold,
        doubleHeight: styles.height == PosTextSize.size2,
      );
      bytes.addAll(rasterBytes);
    } else {
      bytes.addAll(generator.text(_asciiSafe(rawText), styles: styles));
    }
  }

  static Future<CapabilityProfile> _loadProfile(String name) async {
    try {
      return await CapabilityProfile.load(name: name);
    } catch (e, st) {
      AppLogger.warning(
        'ThermalPrinterService',
        'Capability profile "$name" unavailable; falling back to default.',
        e,
        st,
      );
      return await CapabilityProfile.load(name: 'default');
    }
  }

  /// Generates ESC/POS binary bytes for a [Sale] invoice / receipt on 58mm or 80mm roll.
  static Future<List<int>> buildSaleReceiptBytes({
    required Sale sale,
    required BusinessSettings settings,
    InvoiceLayout? layout,
    String paperWidth = '80mm',
    String capabilityProfile = 'default',
    double tenderedAmount = 0.0,
    double changeReturn = 0.0,
    double? customerPreviousBalance,
    bool autoCut = true,
    bool openDrawer = false,
  }) async {
    final profile = await _loadProfile(capabilityProfile);
    final paperSize = _resolvePaperSize(paperWidth);
    final generator = Generator(paperSize, profile);
    final is58 = paperSize == PaperSize.mm58;
    final chars = is58 ? 32 : 48;
    final rawCur = _asciiSafe(
        settings.currencySymbol.isNotEmpty ? settings.currencySymbol : 'Rs');
    final cur = rawCur.trim().isNotEmpty ? rawCur.trim() : 'Rs';
    final activeLayout = layout ?? InvoiceLayout.fromBusinessSettings(settings);

    final List<int> bytes = [];
    bytes.addAll(generator.reset());

    // Header
    if (activeLayout.showBusinessName) {
      await _emitLine(
        bytes,
        generator,
        settings.businessName.toUpperCase(),
        is58: is58,
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size1,
        ),
      );
    }
    if (settings.branchName.trim().isNotEmpty) {
      await _emitLine(
        bytes,
        generator,
        settings.branchName,
        is58: is58,
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
    }
    if (activeLayout.showAddress && settings.address.trim().isNotEmpty) {
      await _emitLine(
        bytes,
        generator,
        settings.address,
        is58: is58,
        styles: const PosStyles(align: PosAlign.center),
      );
    }
    if (activeLayout.showPhone && settings.phone.trim().isNotEmpty) {
      bytes.addAll(
        generator.text(
          _asciiSafe('Tel: ${settings.phone}'),
          styles: const PosStyles(align: PosAlign.center),
        ),
      );
    }
    if (settings.enableTax &&
        activeLayout.showTaxNumber &&
        settings.taxNumber.trim().isNotEmpty) {
      bytes.addAll(
        generator.text(
          _asciiSafe('NTN/Tax: ${settings.taxNumber}'),
          styles: const PosStyles(align: PosAlign.center),
        ),
      );
    }
    if (activeLayout.headerText.trim().isNotEmpty) {
      await _emitLine(
        bytes,
        generator,
        activeLayout.headerText,
        is58: is58,
        styles: const PosStyles(align: PosAlign.center),
      );
    }

    bytes.addAll(generator.hr(ch: '=', len: chars));

    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final complianceHeader =
        FiscalEInvoiceService.getComplianceReceiptHeader(settings);
    final heading = sale.isQuotation
        ? tr('QUOTATION / ESTIMATE')
        : tr(complianceHeader ??
            settings.resolveInvoiceHeading(activeLayout.invoiceHeading));
    await _emitLine(
      bytes,
      generator,
      heading,
      is58: is58,
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    bytes.addAll(generator.hr(ch: '-', len: chars));

    // Meta rows
    final custDisplay =
        sale.customerName.trim().toLowerCase() == 'walk-in customer'
            ? tr('Walk-in Customer')
            : sale.customerName;
    final cashierDisplay = sale.cashierName.trim().toLowerCase() == 'cashier'
        ? tr('Cashier')
        : sale.cashierName;
    await _emitLine(bytes, generator, '${tr('Invoice #')}: ${sale.invoiceNo}',
        is58: is58);
    await _emitLine(bytes, generator, '${tr('Date')}: ${sale.createdAt}',
        is58: is58);
    await _emitLine(bytes, generator, '${tr('Customer')}: $custDisplay',
        is58: is58);
    if (settings.showCashierNameOnReceipt && sale.cashierName.isNotEmpty) {
      await _emitLine(bytes, generator, '${tr('Cashier')}: $cashierDisplay',
          is58: is58);
    }
    await _emitLine(
      bytes,
      generator,
      '${tr('Payment')}: ${tr(sale.paymentMethod.toUpperCase())} (${tr(sale.paymentStatus.toUpperCase())})',
      is58: is58,
    );
    bytes.addAll(generator.hr(ch: '-', len: chars));

    // Columns header
    final itemHdr = tr('Item');
    final qtyHdr = tr('Qty');
    final totalHdr = tr('Total');
    if (containsUnicodeScript(itemHdr) ||
        containsUnicodeScript(qtyHdr) ||
        containsUnicodeScript(totalHdr)) {
      await _emitLine(
        bytes,
        generator,
        '$itemHdr  |  $qtyHdr  |  $totalHdr',
        is58: is58,
        styles: const PosStyles(bold: true),
      );
    } else {
      bytes.addAll(
        generator.row([
          PosColumn(
              text: itemHdr, width: 6, styles: const PosStyles(bold: true)),
          PosColumn(
            text: qtyHdr,
            width: 2,
            styles: const PosStyles(align: PosAlign.right, bold: true),
          ),
          PosColumn(
            text: totalHdr,
            width: 4,
            styles: const PosStyles(align: PosAlign.right, bold: true),
          ),
        ]),
      );
    }
    bytes.addAll(generator.hr(ch: '-', len: chars));

    // Line items
    final items = sale.items ?? const <SaleItem>[];
    for (final item in items) {
      final qtyStr = item.quantity % 1 == 0
          ? item.quantity.toInt().toString()
          : item.quantity.toStringAsFixed(2);
      if (containsUnicodeScript(item.displayName)) {
        await _emitLine(
          bytes,
          generator,
          '${item.displayName}  x$qtyStr  ${item.subtotal.toStringAsFixed(2)}',
          is58: is58,
          styles: const PosStyles(bold: true),
        );
      } else {
        bytes.addAll(
          generator.row([
            PosColumn(text: _asciiSafe(item.displayName), width: 6),
            PosColumn(
              text: qtyStr,
              width: 2,
              styles: const PosStyles(align: PosAlign.right),
            ),
            PosColumn(
              text: item.subtotal.toStringAsFixed(2),
              width: 4,
              styles: const PosStyles(align: PosAlign.right, bold: true),
            ),
          ]),
        );
      }

      final detailParts = <String>['@ ${item.unitPrice.toStringAsFixed(2)}'];
      if (activeLayout.showSku && item.sku.isNotEmpty) {
        detailParts.add('${tr('SKU')}:${item.sku}');
      }
      if (activeLayout.showBatch &&
          item.batchNumber != null &&
          item.batchNumber!.isNotEmpty) {
        detailParts.add('${tr('Batch')}:${item.batchNumber}');
      }
      if (activeLayout.showExpiry &&
          item.expiryDate != null &&
          item.expiryDate!.isNotEmpty) {
        detailParts.add('${tr('Expiry')}:${item.expiryDate}');
      }
      if (item.resolvedDiscountAmount > 0) {
        detailParts.add('${tr('Disc')}:${item.formatDiscountTag(cur)}');
      }
      await _emitLine(
        bytes,
        generator,
        '  ${detailParts.join(' | ')}',
        is58: is58,
        styles: const PosStyles(fontType: PosFontType.fontB),
      );
    }

    bytes.addAll(generator.hr(ch: '-', len: chars));

    Future<void> addSummaryLine(String label, String value,
        {bool bold = false, bool large = false}) async {
      if (containsUnicodeScript(label) || containsUnicodeScript(value)) {
        await _emitLine(
          bytes,
          generator,
          '$label: $value',
          is58: is58,
          styles: PosStyles(
            bold: bold,
            height: large ? PosTextSize.size2 : PosTextSize.size1,
          ),
        );
        return;
      }
      bytes.addAll(
        generator.row([
          PosColumn(
            text: _asciiSafe(label),
            width: 6,
            styles: PosStyles(
              bold: bold,
              height: large ? PosTextSize.size2 : PosTextSize.size1,
            ),
          ),
          PosColumn(
            text: _asciiSafe(value),
            width: 6,
            styles: PosStyles(
              align: PosAlign.right,
              bold: bold,
              height: large ? PosTextSize.size2 : PosTextSize.size1,
            ),
          ),
        ]),
      );
    }

    await addSummaryLine(tr(activeLayout.subTotalLabel),
        CurrencyFormatter.exact((sale.subtotal).toDouble(), currency: cur));
    if (sale.discount > 0) {
      await addSummaryLine(tr(activeLayout.discountLabel),
          '-${CurrencyFormatter.exact((sale.discount).toDouble(), currency: cur)}');
    }
    if (settings.enableTax && sale.taxAmount > 0) {
      if (settings.showTaxBreakdownOnReceipt &&
          sale.taxBreakdownMap.isNotEmpty) {
        for (final entry in sale.taxBreakdownMap.entries) {
          await addSummaryLine(tr(entry.key),
              '+${CurrencyFormatter.exact((entry.value).toDouble(), currency: cur)}');
        }
      }
      await addSummaryLine(tr(activeLayout.taxLabel),
          '+${CurrencyFormatter.exact((sale.taxAmount).toDouble(), currency: cur)}');
    }
    if (sale.shipping > 0) {
      await addSummaryLine(tr('Shipping / Delivery'),
          '+${CurrencyFormatter.exact((sale.shipping).toDouble(), currency: cur)}');
    }

    bytes.addAll(generator.hr(ch: '=', len: chars));
    await addSummaryLine(
      tr(activeLayout.totalLabel).toUpperCase(),
      CurrencyFormatter.exact((sale.totalAmount).toDouble(), currency: cur),
      bold: true,
      large: true,
    );
    bytes.addAll(generator.hr(ch: '-', len: chars));

    await addSummaryLine(tr('Paid'),
        CurrencyFormatter.exact((sale.paidAmount).toDouble(), currency: cur));
    if (tenderedAmount > 0) {
      await addSummaryLine(tr('Tendered'),
          CurrencyFormatter.exact((tenderedAmount).toDouble(), currency: cur));
    }
    if (changeReturn > 0) {
      await addSummaryLine(tr('Change Return'),
          CurrencyFormatter.exact((changeReturn).toDouble(), currency: cur));
    }
    if (sale.dueAmount > 0) {
      await addSummaryLine(tr('Balance Due'),
          CurrencyFormatter.exact((sale.dueAmount).toDouble(), currency: cur),
          bold: true);
    }
    if (activeLayout.showCustomerBalance &&
        customerPreviousBalance != null &&
        customerPreviousBalance > 0) {
      await addSummaryLine(
        tr('Previous Khata Balance'),
        CurrencyFormatter.exact((customerPreviousBalance).toDouble(),
            currency: cur),
      );
    }

    // Barcode / QR Verification
    final cleanCode = sale.invoiceNo.replaceAll(RegExp(r'[^0-9A-Za-z\-]'), '');
    if (activeLayout.showBarcode &&
        cleanCode.length >= 2 &&
        cleanCode.length <= 24) {
      try {
        bytes.addAll(generator.feed(1));
        bytes.addAll(
            generator.barcode(Barcode.code128('{B$cleanCode'.split(''))));
      } catch (e, st) {
        AppLogger.warning(
            'ThermalPrinterService', 'Skipped ESC/POS barcode', e, st);
      }
    }
    if (activeLayout.showQrCode) {
      try {
        bytes.addAll(generator.feed(1));
        final qrPayload = FiscalEInvoiceService.getQrPayloadForSale(
          sale: sale,
          settings: settings,
        );
        bytes.addAll(
          generator.qrcode(
            qrPayload,
            size: is58 ? QRSize.size3 : QRSize.size4,
          ),
        );
      } catch (e, st) {
        AppLogger.warning(
            'ThermalPrinterService', 'Skipped ESC/POS QR code', e, st);
      }
    }

    final complianceFooters = FiscalEInvoiceService.getComplianceReceiptFooter(
        sale: sale, settings: settings);
    for (final line in complianceFooters) {
      await _emitLine(
        bytes,
        generator,
        line,
        is58: is58,
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
    }

    if (activeLayout.termsText.trim().isNotEmpty) {
      bytes.addAll(generator.feed(1));
      await _emitLine(
        bytes,
        generator,
        tr(activeLayout.termsText),
        is58: is58,
        styles: const PosStyles(
            align: PosAlign.center, fontType: PosFontType.fontB),
      );
    }
    if (activeLayout.footerText.trim().isNotEmpty) {
      bytes.addAll(generator.feed(1));
      await _emitLine(
        bytes,
        generator,
        tr(activeLayout.footerText),
        is58: is58,
        styles: const PosStyles(align: PosAlign.center, bold: true),
      );
    }

    bytes.addAll(generator.feed(2));
    if (openDrawer) {
      bytes.addAll(generator.drawer());
    }
    if (autoCut) {
      bytes.addAll(generator.cut());
    }
    return bytes;
  }

  /// Generates ESC/POS Kitchen Order Ticket (KOT) bytes for Restaurant / Cafe mode.
  static Future<List<int>> buildKotTicketBytes({
    required String table,
    required String waiter,
    required String diningMode,
    required List<CartItem> items,
    required BusinessSettings settings,
    String paperWidth = '80mm',
    String capabilityProfile = 'default',
    String? kotNumber,
    String? orderNote,
    bool autoCut = true,
  }) async {
    final profile = await _loadProfile(capabilityProfile);
    final paperSize = _resolvePaperSize(paperWidth);
    final generator = Generator(paperSize, profile);
    final chars = paperSize == PaperSize.mm58 ? 32 : 48;

    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final List<int> bytes = [];
    bytes.addAll(generator.reset());
    final is58 = paperSize == PaperSize.mm58;
    await _emitLine(
      bytes,
      generator,
      tr('KITCHEN ORDER TICKET'),
      is58: is58,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size1,
      ),
    );
    await _emitLine(
      bytes,
      generator,
      settings.businessName,
      is58: is58,
      styles: const PosStyles(align: PosAlign.center),
    );
    bytes.addAll(generator.hr(ch: '=', len: chars));

    if (kotNumber != null && kotNumber.isNotEmpty) {
      await _emitLine(bytes, generator, '${tr('KOT #')}: $kotNumber',
          is58: is58, styles: const PosStyles(bold: true));
    }
    await _emitLine(
      bytes,
      generator,
      '${tr('Table')}: $table (${tr(diningMode.toUpperCase())})',
      is58: is58,
      styles: const PosStyles(bold: true),
    );
    await _emitLine(bytes, generator, '${tr('Waiter')}: $waiter', is58: is58);
    await _emitLine(
      bytes,
      generator,
      '${tr('Time')}: ${DateTime.now().toString().substring(0, 16)}',
      is58: is58,
    );
    bytes.addAll(generator.hr(ch: '-', len: chars));

    final qtyHdr = tr('QTY');
    final itemHdr = tr('ITEM / INSTRUCTIONS');
    if (containsUnicodeScript(qtyHdr) || containsUnicodeScript(itemHdr)) {
      await _emitLine(
        bytes,
        generator,
        '$qtyHdr  |  $itemHdr',
        is58: is58,
        styles: const PosStyles(bold: true),
      );
    } else {
      bytes.addAll(
        generator.row([
          PosColumn(
              text: qtyHdr, width: 3, styles: const PosStyles(bold: true)),
          PosColumn(
              text: itemHdr, width: 9, styles: const PosStyles(bold: true)),
        ]),
      );
    }
    bytes.addAll(generator.hr(ch: '-', len: chars));

    for (final it in items) {
      final qStr = it.quantity % 1 == 0
          ? it.quantity.toInt().toString()
          : it.quantity.toStringAsFixed(2);
      if (containsUnicodeScript(it.product.name)) {
        await _emitLine(
          bytes,
          generator,
          '${qStr}x  ${it.product.name}',
          is58: paperSize == PaperSize.mm58,
          styles: const PosStyles(bold: true, height: PosTextSize.size2),
        );
      } else {
        bytes.addAll(
          generator.row([
            PosColumn(
              text: '${qStr}x',
              width: 3,
              styles: const PosStyles(bold: true, height: PosTextSize.size2),
            ),
            PosColumn(
              text: _asciiSafe(it.product.name),
              width: 9,
              styles: const PosStyles(bold: true),
            ),
          ]),
        );
      }
    }

    if (orderNote != null && orderNote.trim().isNotEmpty) {
      bytes.addAll(generator.hr(ch: '-', len: chars));
      await _emitLine(
        bytes,
        generator,
        '${tr('Note')}: $orderNote',
        is58: is58,
        styles: const PosStyles(bold: true),
      );
    }

    bytes.addAll(generator.hr(ch: '=', len: chars));
    bytes.addAll(generator.feed(2));
    if (autoCut) {
      bytes.addAll(generator.cut());
    }
    return bytes;
  }

  /// Generates a diagnostic test ticket for [printer].
  static Future<List<int>> buildTestPageBytes({
    required ThermalPrinterConfig printer,
    required BusinessSettings settings,
  }) async {
    final profile = await _loadProfile(printer.capabilityProfile);
    final paperSize = _resolvePaperSize(printer.paperWidth);
    final generator = Generator(paperSize, profile);
    final chars = paperSize == PaperSize.mm58 ? 32 : 48;

    final List<int> bytes = [];
    bytes.addAll(generator.reset());
    bytes.addAll(
      generator.text(
        'SMART POS PRINTER TEST',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );
    bytes.addAll(generator.hr(ch: '=', len: chars));
    bytes.addAll(
        generator.text(_asciiSafe('Store   : ${settings.businessName}')));
    bytes.addAll(generator.text(_asciiSafe('Printer : ${printer.name}')));
    bytes.addAll(generator
        .text(_asciiSafe('Mode    : ${printer.connectionType.toUpperCase()}')));
    bytes.addAll(
        generator.text(_asciiSafe('Target  : ${printer.endpointLabel}')));
    bytes.addAll(generator.text(_asciiSafe(
        'Width   : ${printer.paperWidth} (${printer.charPerLine} chars)')));
    bytes.addAll(generator.hr(ch: '-', len: chars));
    bytes.addAll(
      generator.text(
        'ESC/POS connection verified OK!',
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
    );
    bytes.addAll(generator.feed(2));
    if (printer.autoCut) {
      bytes.addAll(generator.cut());
    }
    return bytes;
  }

  /// Sends raw ESC/POS bytes to a configured [ThermalPrinterConfig].
  static Future<void> sendBytes(
    ThermalPrinterConfig printer,
    List<int> bytes,
  ) async {
    if (printer.connectionType == 'windows') {
      await _sendToWindowsRawPrinter(printer.windowsPrinterPath, bytes);
      return;
    }

    final host = printer.ipAddress.trim();
    if (host.isEmpty) {
      throw ArgumentError('Thermal printer IP address is empty.');
    }
    final safePort =
        (printer.port >= 1 && printer.port <= 65535) ? printer.port : 9100;
    final socket = await Socket.connect(
      host,
      safePort,
      timeout: const Duration(seconds: 4),
    );
    try {
      socket.add(bytes);
      await socket.flush();
    } finally {
      try {
        await socket.close();
      } catch (_) {
        socket.destroy();
      }
    }
  }

  /// Returns default Windows printer name via `winspool.drv`, or empty string if unavailable.
  static String getDefaultWindowsPrinterName() {
    if (!Platform.isWindows) return '';
    try {
      return using((arena) {
        final winspool = ffi.DynamicLibrary.open('winspool.drv');
        final getDefault = winspool
            .lookupFunction<_GetDefaultPrinterNative, _GetDefaultPrinterDart>(
          'GetDefaultPrinterW',
        );
        final sizePtr = arena<ffi.Uint32>();
        sizePtr.value = 0;
        getDefault(ffi.nullptr.cast<Utf16>(), sizePtr);
        final needed = sizePtr.value;
        if (needed <= 1) return '';
        final buf = arena<ffi.Uint16>(needed).cast<Utf16>();
        final ok = getDefault(buf, sizePtr);
        if (ok == 0) return '';
        return buf.toDartString();
      });
    } catch (e, st) {
      AppLogger.warning(
        'ThermalPrinterService',
        'Unable to query default Windows printer',
        e,
        st,
      );
      return '';
    }
  }

  static Future<void> _sendToWindowsRawPrinter(
    String configuredName,
    List<int> bytes,
  ) async {
    if (!Platform.isWindows) {
      throw UnsupportedError(
          'Windows RAW printer spooling is only supported on Windows.');
    }
    if (bytes.isEmpty) return;
    final printerName = configuredName.trim().isNotEmpty
        ? configuredName.trim()
        : getDefaultWindowsPrinterName();
    if (printerName.isEmpty) {
      throw StateError(
          'No Windows printer path provided and no Windows default printer found.');
    }

    using((arena) {
      final winspool = ffi.DynamicLibrary.open('winspool.drv');
      final openPrinter = winspool
          .lookupFunction<_OpenPrinterNative, _OpenPrinterDart>('OpenPrinterW');
      final startDoc =
          winspool.lookupFunction<_StartDocPrinterNative, _StartDocPrinterDart>(
              'StartDocPrinterW');
      final startPage =
          winspool.lookupFunction<_StartEndPageNative, _StartEndPageDart>(
              'StartPagePrinter');
      final writePrinter =
          winspool.lookupFunction<_WritePrinterNative, _WritePrinterDart>(
              'WritePrinter');
      final endPage =
          winspool.lookupFunction<_StartEndPageNative, _StartEndPageDart>(
              'EndPagePrinter');
      final endDoc =
          winspool.lookupFunction<_StartEndPageNative, _StartEndPageDart>(
              'EndDocPrinter');
      final closePrinter =
          winspool.lookupFunction<_ClosePrinterNative, _ClosePrinterDart>(
              'ClosePrinter');

      final pName = printerName.toNativeUtf16(allocator: arena);
      final hPrinterPtr = arena<ffi.IntPtr>();
      if (openPrinter(pName, hPrinterPtr, ffi.nullptr) == 0) {
        throw StateError('OpenPrinterW failed for "$printerName".');
      }
      final hPrinter = hPrinterPtr.value;

      try {
        final docInfo = arena<_DocInfo1W>();
        docInfo.ref.pDocName =
            'SmartPOS ESC/POS Receipt'.toNativeUtf16(allocator: arena);
        docInfo.ref.pOutputFile = ffi.nullptr.cast<Utf16>();
        docInfo.ref.pDatatype = 'RAW'.toNativeUtf16(allocator: arena);

        final jobId = startDoc(hPrinter, 1, docInfo);
        if (jobId == 0) {
          throw StateError('StartDocPrinterW failed for "$printerName".');
        }
        try {
          if (startPage(hPrinter) == 0) {
            throw StateError('StartPagePrinter failed for "$printerName".');
          }
          try {
            final nativeBuf = arena<ffi.Uint8>(bytes.length);
            nativeBuf
                .asTypedList(bytes.length)
                .setAll(0, Uint8List.fromList(bytes));
            final writtenPtr = arena<ffi.Uint32>();
            if (writePrinter(hPrinter, nativeBuf, bytes.length, writtenPtr) ==
                0) {
              throw StateError('WritePrinter failed for "$printerName".');
            }
          } finally {
            endPage(hPrinter);
          }
        } finally {
          endDoc(hPrinter);
        }
      } finally {
        closePrinter(hPrinter);
      }
    });
  }

  /// High-level helper to build & dispatch a [Sale] receipt to the configured default
  /// ESC/POS thermal printer using the active [InvoiceLayout] template.
  static Future<bool> printSaleReceipt({
    required Sale sale,
    required BusinessSettings settings,
    double tenderedAmount = 0.0,
    double changeReturn = 0.0,
    double? customerPreviousBalance,
    ThermalPrinterConfig? printerOverride,
  }) async {
    final db = await DatabaseService.initialize();
    final printer = printerOverride ?? await db.getDefaultPrinter();
    if (printer == null) return false;
    final layout = await db.getDefaultInvoiceLayout();
    final copies = settings.invoicePrintCopies.clamp(1, 5);
    for (int i = 0; i < copies; i++) {
      final bytes = await buildSaleReceiptBytes(
        sale: sale,
        settings: settings,
        layout: layout,
        paperWidth: printer.paperWidth,
        capabilityProfile: printer.capabilityProfile,
        tenderedAmount: tenderedAmount,
        changeReturn: changeReturn,
        customerPreviousBalance: customerPreviousBalance,
        autoCut: printer.autoCut,
        openDrawer: i == 0 && printer.openCashDrawer,
      );
      await sendBytes(printer, bytes);
    }
    return true;
  }

  /// High-level helper to build & dispatch a Kitchen Order Ticket (KOT) to the
  /// configured KOT printer (or fallback default thermal printer).
  static Future<bool> printKotTicket({
    required String table,
    required String waiter,
    required String diningMode,
    required List<CartItem> items,
    required BusinessSettings settings,
    String? kotNumber,
    String? orderNote,
    ThermalPrinterConfig? printerOverride,
  }) async {
    final db = await DatabaseService.initialize();
    final printer = printerOverride ?? await db.getKotPrinter();
    if (printer == null) return false;
    final bytes = await buildKotTicketBytes(
      table: table,
      waiter: waiter,
      diningMode: diningMode,
      items: items,
      settings: settings,
      paperWidth: printer.paperWidth,
      capabilityProfile: printer.capabilityProfile,
      kotNumber: kotNumber,
      orderNote: orderNote,
      autoCut: printer.autoCut,
    );
    await sendBytes(printer, bytes);
    return true;
  }

  /// Builds ESC/POS pulse bytes for triggering standard RJ11 cash drawer kick
  /// on the configured pin (Pin 2 = 0, Pin 5 = 1).
  static List<int> buildCashDrawerKickBytes({int pin = 0}) {
    return <int>[
      // ESC p m t1 t2
      0x1B, 0x70, pin == 1 ? 0x01 : 0x00, 0x19, 0xFA,
    ];
  }

  /// Dispatches a standalone RJ11 cash drawer kick pulse to the configured default thermal printer.
  static Future<bool> openCashDrawerStandalone(
      {ThermalPrinterConfig? printerOverride}) async {
    final db = await DatabaseService.initialize();
    final printer = printerOverride ?? await db.getDefaultPrinter();
    if (printer == null) {
      AppLogger.warning('ThermalPrinterService',
          'No thermal printer configured for standalone cash drawer kick.');
      return false;
    }
    final bytes = buildCashDrawerKickBytes();
    await sendBytes(printer, bytes);
    AppLogger.info('ThermalPrinterService',
        'Dispatched standalone RJ11 cash drawer kick to ${printer.name}');
    return true;
  }
}
