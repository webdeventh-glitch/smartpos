import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/pdf_export_service.dart';
import '../../widgets/barcode_type_badge.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../widgets/universal_print_preview_dialog.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';

class PrintLabelsScreen extends StatefulWidget {
  final BusinessSettings settings;
  final Product? initialProduct;

  const PrintLabelsScreen(
      {super.key, required this.settings, this.initialProduct});

  @override
  State<PrintLabelsScreen> createState() => _PrintLabelsScreenState();
}

class _PrintLabelsScreenState extends State<PrintLabelsScreen> {
  List<Product> _allProducts = [];
  final Map<int, int> _selectedProductQuantities = {};

  // Print Settings
  String _paperSize = 'Continuous Roll (50mm x 25mm)';
  double _customWidthMm = 50.0;
  double _customHeightMm = 25.0;
  bool _showBusinessName = true;
  bool _showProductName = true;
  bool _showPrice = true;
  bool _showBarcodeNumber = true;
  bool _showExpiryDate = false;
  bool _showBatchNo = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await DatabaseService.initialize();
    final list = await db.getProducts();
    if (mounted) {
      setState(() {
        final merged = List<Product>.from(list);
        if (widget.initialProduct != null &&
            widget.initialProduct!.id != null &&
            !merged.any((e) => e.id == widget.initialProduct!.id)) {
          merged.insert(0, widget.initialProduct!);
        }
        _allProducts = merged;
        if (widget.initialProduct != null &&
            widget.initialProduct!.id != null) {
          _selectedProductQuantities[widget.initialProduct!.id!] = 4;
        } else if (merged.isNotEmpty && merged.first.id != null) {
          _selectedProductQuantities[merged.first.id!] = 4;
        }
      });
    }
  }

  void _addProductToPrint(Product p) {
    if (p.id == null) return;
    setState(() {
      _selectedProductQuantities[p.id!] =
          (_selectedProductQuantities[p.id!] ?? 0) + 1;
    });
  }

  void _removeProductFromPrint(int id) {
    setState(() {
      _selectedProductQuantities.remove(id);
    });
  }

  Widget _buildBarcodeVisual(String code, {String barcodeType = 'code128'}) {
    final raw = code.trim().isEmpty ? '000000' : code.trim();
    final asciiClean = raw.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
    final safeCode = asciiClean.isEmpty ? '000000' : asciiClean;
    try {
      Iterable<pw.BarcodeElement> barcodeData;
      try {
        barcodeData = BarcodeTypeBadge.pwBarcodeFor(barcodeType, safeCode)
            .make(safeCode, width: 170, height: 38);
      } catch (_) {
        barcodeData =
            pw.Barcode.code128().make(safeCode, width: 170, height: 38);
      }
      return Container(
        height: 38,
        width: 170,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: CustomPaint(
          painter: _RealBarcodePainter(barcodeData),
        ),
      );
    } catch (_) {
      return Container(
        height: 38,
        width: 170,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFFCA5A5)),
        ),
        child: const Text(
          'Invalid Barcode Chars',
          style: TextStyle(
              fontSize: 10,
              color: Color(0xFFDC2626),
              fontWeight: FontWeight.bold),
        ),
      );
    }
  }

  pw.Widget _buildSafePdfBarcode({
    required String barcodeType,
    required String rawCode,
    required double width,
    required double height,
    required bool drawText,
    required double fontSize,
  }) {
    final cleaned =
        rawCode.trim().replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
    final safe = cleaned.isEmpty ? '000000' : cleaned;
    try {
      final bc = BarcodeTypeBadge.pwBarcodeFor(barcodeType, safe);
      // Validate ahead of PDF layout so invalid check-digit/charset never throws during build
      bc.make(safe, width: width, height: height);
      return pw.BarcodeWidget(
        barcode: bc,
        data: safe,
        width: width,
        height: height,
        drawText: drawText,
        textStyle: pw.TextStyle(fontSize: fontSize),
      );
    } catch (_) {
      try {
        pw.Barcode.code128().make(safe, width: width, height: height);
        return pw.BarcodeWidget(
          barcode: pw.Barcode.code128(),
          data: safe,
          width: width,
          height: height,
          drawText: drawText,
          textStyle: pw.TextStyle(fontSize: fontSize),
        );
      } catch (_) {
        return pw.Container(
          width: width,
          height: height,
          alignment: pw.Alignment.center,
          child: pw.Text(safe, style: pw.TextStyle(fontSize: fontSize)),
        );
      }
    }
  }

  ({bool isRoll, double widthMm, double heightMm, int perPage, int cols})
      _resolveLabelLayout(String dialogPaperSize) {
    final norm = dialogPaperSize.trim().toLowerCase();
    final selectedIsRoll = _paperSize.contains('Roll') ||
        _paperSize.contains('Custom') ||
        _paperSize.contains('Jewelry');

    final bool isRoll = norm == 'a4'
        ? false
        : (selectedIsRoll || norm == '58mm' || norm == '80mm');

    if (isRoll) {
      double widthMm = 50.0;
      double heightMm = 25.0;
      if (_paperSize.contains('38mm x 25mm')) {
        widthMm = 38.0;
        heightMm = 25.0;
      } else if (_paperSize.contains('40mm x 30mm')) {
        widthMm = 40.0;
        heightMm = 30.0;
      } else if (_paperSize.contains('100mm x 50mm')) {
        widthMm = 100.0;
        heightMm = 50.0;
      } else if (_paperSize.contains('38mm x 15mm')) {
        widthMm = 38.0;
        heightMm = 15.0;
      } else if (_paperSize.contains('Custom')) {
        widthMm = _customWidthMm > 10 ? _customWidthMm : 50.0;
        heightMm = _customHeightMm > 10 ? _customHeightMm : 25.0;
      } else if (!selectedIsRoll) {
        if (norm.contains('58')) {
          widthMm = 58.0;
          heightMm = 30.0;
        } else {
          widthMm = 80.0;
          heightMm = 40.0;
        }
      }
      return (
        isRoll: true,
        widthMm: widthMm,
        heightMm: heightMm,
        perPage: 1,
        cols: 1,
      );
    }

    final int cols = _paperSize.contains('40') ? 4 : 3;
    final int perPage =
        _paperSize.contains('40') ? 40 : (_paperSize.contains('30') ? 30 : 24);
    return (
      isRoll: false,
      widthMm: 210.0,
      heightMm: 297.0,
      perPage: perPage,
      cols: cols,
    );
  }

  String _defaultPreviewPaperSize() {
    if (_paperSize.contains('A4')) return 'a4';
    final layout = _resolveLabelLayout('roll');
    return layout.widthMm >= 60 ? '80mm' : '58mm';
  }

  String _svgBarcode(String barcodeType, String rawCode,
      {required double width, required double height}) {
    final cleaned =
        rawCode.trim().replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();
    final safe = cleaned.isEmpty ? '000000' : cleaned;
    try {
      return BarcodeTypeBadge.pwBarcodeFor(barcodeType, safe)
          .toSvg(safe, width: width, height: height, drawText: false);
    } catch (_) {
      return pw.Barcode.code128()
          .toSvg(safe, width: width, height: height, drawText: false);
    }
  }

  String _generateLabelsHtml(
    List<Product> selectedProducts,
    String paperSize,
  ) {
    const esc = HtmlEscape();
    final currency = widget.settings.currencySymbol;
    final layout = _resolveLabelLayout(paperSize);
    final expanded = <Product>[];
    for (final p in selectedProducts) {
      final qty = _selectedProductQuantities[p.id] ?? 0;
      for (int i = 0; i < qty; i++) {
        expanded.add(p);
      }
    }

    final labelsHtml = StringBuffer();
    for (final p in expanded) {
      final code = p.barcode.trim().isEmpty ? p.sku : p.barcode.trim();
      final bcType = p.barcodeType.isNotEmpty
          ? p.barcodeType
          : widget.settings.defaultBarcodeType;
      final svg = _svgBarcode(
        bcType,
        code,
        width: layout.isRoll ? (layout.widthMm * 2.8) : 135,
        height: layout.isRoll ? (layout.heightMm * 1.1) : 26,
      );
      labelsHtml.writeln('''
        <div class="label">
          ${_showBusinessName ? '<div class="biz">${esc.convert(widget.settings.businessName)}</div>' : ''}
          ${_showProductName ? '<div class="pname">${esc.convert(p.name)}</div>' : ''}
          <div class="bc">$svg</div>
          ${_showBarcodeNumber ? '<div class="btxt">${esc.convert(code)}</div>' : ''}
          ${_showPrice ? '<div class="price">${esc.convert(CurrencyFormatter.exact(p.sellingPrice, currency: currency))}</div>' : ''}
          ${_showExpiryDate && (p.expiryDate ?? '').isNotEmpty ? '<div class="meta">EXP: ${esc.convert(p.expiryDate!)}</div>' : ''}
          ${_showBatchNo && (p.batchNumber ?? '').isNotEmpty ? '<div class="meta">BATCH: ${esc.convert(p.batchNumber!)}</div>' : ''}
        </div>
      ''');
    }

    if (layout.isRoll) {
      return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Barcode Labels (${expanded.length})</title>
  <style>
    @page { size: ${layout.widthMm}mm ${layout.heightMm}mm; margin: 1.5mm; }
    * { box-sizing: border-box; }
    body { margin: 0; padding: 0; font-family: 'Segoe UI', Tahoma, sans-serif; color: #000; background: #fff; }
    .label { width: ${layout.widthMm}mm; min-height: ${layout.heightMm - 3}mm; padding: 1.5mm; border: 1px dashed #ccc; margin: 0 auto 2mm; text-align: center; page-break-after: always; display: flex; flex-direction: column; justify-content: center; align-items: center; }
    .biz { font-size: 7.5px; font-weight: 800; line-height: 1.15; }
    .pname { font-size: 8.5px; font-weight: 700; line-height: 1.15; max-width: 100%; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    .bc { margin: 2px 0; line-height: 0; }
    .btxt { font-family: monospace; font-size: 8px; font-weight: bold; }
    .price { font-size: 9.5px; font-weight: 900; }
    .meta { font-size: 7px; }
    @media print { .label { border: none; margin: 0; } }
  </style>
</head>
<body>${labelsHtml.toString()}</body>
</html>
''';
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Barcode Labels Sheet (${expanded.length})</title>
  <style>
    @page { size: A4 portrait; margin: 8mm; }
    * { box-sizing: border-box; }
    body { margin: 0; padding: 0; font-family: 'Segoe UI', Tahoma, sans-serif; color: #000; background: #fff; }
    .grid { display: grid; grid-template-columns: repeat(${layout.cols}, 1fr); gap: 4mm; }
    .label { border: 1px solid #888; border-radius: 3px; padding: 4px; text-align: center; display: flex; flex-direction: column; justify-content: center; align-items: center; page-break-inside: avoid; }
    .biz { font-size: 8px; font-weight: 800; }
    .pname { font-size: 9px; font-weight: 700; max-width: 100%; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
    .bc { margin: 2px 0; line-height: 0; }
    .btxt { font-family: monospace; font-size: 8px; font-weight: bold; }
    .price { font-size: 10px; font-weight: 900; }
    .meta { font-size: 7.5px; }
  </style>
</head>
<body><div class="grid">${labelsHtml.toString()}</div></body>
</html>
''';
  }

  Future<Uint8List> _generateLabelsPdf(
    List<Product> selectedProducts,
    String paperSize,
  ) async {
    final unicodeTheme = PdfExportService.resolveUnicodeTheme();
    final doc = pw.Document(theme: unicodeTheme);
    final currency = widget.settings.currencySymbol;
    final expanded = <Product>[];
    for (final p in selectedProducts) {
      final qty = _selectedProductQuantities[p.id] ?? 0;
      for (int i = 0; i < qty; i++) {
        expanded.add(p);
      }
    }

    final layout = _resolveLabelLayout(paperSize);

    if (layout.isRoll) {
      final widthMm = layout.widthMm;
      final heightMm = layout.heightMm;

      final pageFormat = PdfPageFormat(
        widthMm * PdfPageFormat.mm,
        heightMm * PdfPageFormat.mm,
        marginAll: 1.5 * PdfPageFormat.mm,
      );

      for (final p in expanded) {
        final code = p.barcode.trim().isEmpty ? p.sku : p.barcode.trim();
        final barcodeH = (heightMm * 0.36 * PdfPageFormat.mm).clamp(14.0, 56.0);
        final barcodeW = (widthMm * 0.84 * PdfPageFormat.mm).clamp(48.0, 260.0);
        final fontSizeName = (heightMm < 20 || widthMm < 40) ? 5.5 : 7.5;

        doc.addPage(
          pw.Page(
            pageFormat: pageFormat,
            build: (_) => pw.Center(
              child: pw.FittedBox(
                fit: pw.BoxFit.scaleDown,
                child: pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  children: [
                    if (_showBusinessName && heightMm >= 22)
                      pw.Text(
                        widget.settings.businessName,
                        style: const pw.TextStyle(
                            fontSize: 6.0, fontWeight: pw.FontWeight.bold),
                        maxLines: 1,
                      ),
                    if (_showProductName)
                      pw.Text(
                        p.name,
                        style: pw.TextStyle(
                            fontSize: fontSizeName,
                            fontWeight: pw.FontWeight.bold),
                        maxLines: 1,
                      ),
                    pw.SizedBox(height: 1),
                    _buildSafePdfBarcode(
                      barcodeType: p.barcodeType.isNotEmpty
                          ? p.barcodeType
                          : widget.settings.defaultBarcodeType,
                      rawCode: code,
                      width: barcodeW,
                      height: barcodeH,
                      drawText: _showBarcodeNumber,
                      fontSize: 5.5,
                    ),
                    if (_showPrice) ...[
                      pw.SizedBox(height: 1),
                      pw.Text(
                        CurrencyFormatter.exact((p.sellingPrice).toDouble(),
                            currency: currency),
                        style: pw.TextStyle(
                            fontSize: fontSizeName + 0.5,
                            fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                    if (_showExpiryDate &&
                        p.expiryDate != null &&
                        p.expiryDate!.isNotEmpty) ...[
                      pw.Text(
                        'EXP: ${p.expiryDate}',
                        style: const pw.TextStyle(fontSize: 5.0),
                      ),
                    ],
                    if (_showBatchNo &&
                        p.batchNumber != null &&
                        p.batchNumber!.isNotEmpty) ...[
                      pw.Text(
                        'BATCH: ${p.batchNumber}',
                        style: const pw.TextStyle(fontSize: 5.0),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return doc.save();
    }

    // A4 Sheet Layout (24, 30, or 40 labels per A4 sheet) with exact bounded cell height
    final int cols = layout.cols;
    final int perPage = layout.perPage;
    final int rowsPerPage = (perPage / cols).ceil();
    const double margin = 12.0;
    const double gap = 6.0;
    final double cellWidth =
        ((PdfPageFormat.a4.width - (margin * 2)) - ((cols - 1) * gap)) / cols;
    final double cellHeight =
        ((PdfPageFormat.a4.height - (margin * 2)) - ((rowsPerPage - 1) * gap)) /
            rowsPerPage;
    final double a4BarcodeW = (cellWidth - 16).clamp(64.0, 145.0);
    final double a4BarcodeH = (cellHeight * 0.34).clamp(14.0, 26.0);
    final bool isCompactGrid = perPage >= 30;
    final chunks = <List<Product>>[];
    for (int i = 0; i < expanded.length; i += perPage) {
      chunks.add(expanded.sublist(
          i, (i + perPage) > expanded.length ? expanded.length : i + perPage));
    }

    for (final pageItems in chunks) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(margin),
          build: (_) => pw.Wrap(
            spacing: gap,
            runSpacing: gap,
            children: pageItems.map((p) {
              final code = p.barcode.trim().isEmpty ? p.sku : p.barcode.trim();
              return pw.Container(
                width: cellWidth,
                height: cellHeight,
                padding: pw.EdgeInsets.all(isCompactGrid ? 3 : 5),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Center(
                  child: pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    child: pw.Column(
                      mainAxisSize: pw.MainAxisSize.min,
                      mainAxisAlignment: pw.MainAxisAlignment.center,
                      children: [
                        if (_showBusinessName)
                          pw.Text(
                            widget.settings.businessName,
                            style: pw.TextStyle(
                                fontSize: isCompactGrid ? 6.0 : 7.0,
                                fontWeight: pw.FontWeight.bold),
                            maxLines: 1,
                          ),
                        if (_showProductName)
                          pw.Text(
                            p.name,
                            style: pw.TextStyle(
                                fontSize: isCompactGrid ? 7.0 : 8.0,
                                fontWeight: pw.FontWeight.bold),
                            maxLines: 1,
                          ),
                        pw.SizedBox(height: 1.5),
                        _buildSafePdfBarcode(
                          barcodeType: p.barcodeType.isNotEmpty
                              ? p.barcodeType
                              : widget.settings.defaultBarcodeType,
                          rawCode: code,
                          width: a4BarcodeW,
                          height: a4BarcodeH,
                          drawText: _showBarcodeNumber,
                          fontSize: isCompactGrid ? 5.5 : 6.5,
                        ),
                        if (_showPrice) ...[
                          pw.SizedBox(height: 1.5),
                          pw.Text(
                            CurrencyFormatter.exact((p.sellingPrice).toDouble(),
                                currency: currency),
                            style: pw.TextStyle(
                                fontSize: isCompactGrid ? 7.5 : 9.0,
                                fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                        if (_showExpiryDate &&
                            p.expiryDate != null &&
                            p.expiryDate!.isNotEmpty) ...[
                          pw.Text('EXP: ${p.expiryDate}',
                              style: pw.TextStyle(
                                  fontSize: isCompactGrid ? 5.0 : 6.0)),
                        ],
                        if (_showBatchNo &&
                            p.batchNumber != null &&
                            p.batchNumber!.isNotEmpty) ...[
                          pw.Text('BATCH: ${p.batchNumber}',
                              style: pw.TextStyle(
                                  fontSize: isCompactGrid ? 5.0 : 6.0)),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      );
    }
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final innerBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final currency = widget.settings.currencySymbol;
    final selectedProducts = _allProducts
        .where((p) => _selectedProductQuantities.containsKey(p.id))
        .toList();
    final totalLabelsToPrint =
        _selectedProductQuantities.values.fold(0, (sum, q) => sum + q);

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Page Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Print Barcode Labels'),
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: textPrimary,
                            letterSpacing: -0.3),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Generate and print custom barcode sticker labels for shelf placement and stock tagging.'),
                        style: TextStyle(
                            fontSize: 13,
                            color: textSecondary,
                            fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: Text(
                      PosLocalization.trParams('Print {count} Labels',
                          {'count': '$totalLabelsToPrint'}),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: totalLabelsToPrint == 0
                      ? null
                      : () async {
                          final summary = selectedProducts
                              .map((p) =>
                                  '${_selectedProductQuantities[p.id]}x ${p.name} [${p.barcode}] - ${CurrencyFormatter.exact((p.sellingPrice).toDouble(), currency: currency)}')
                              .join('\n');
                          await showDialog(
                            context: context,
                            builder: (_) => UniversalPrintPreviewDialog(
                              title:
                                  'Barcode Labels Sheet ($totalLabelsToPrint labels)',
                              plainTextContent:
                                  'BARCODE LABELS PRINT JOB\nPaper: $_paperSize\nTotal Labels: $totalLabelsToPrint\n\n$summary',
                              htmlGenerator: (paper) =>
                                  _generateLabelsHtml(selectedProducts, paper),
                              settings: widget.settings,
                              defaultPaperSize: _defaultPreviewPaperSize(),
                              preferPdfPreview: true,
                              pdfGenerator: (paper) =>
                                  _generateLabelsPdf(selectedProducts, paper),
                            ),
                          );
                        },
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Top Two Columns: Select Products & Label Settings
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Column: Selected Products Queue
                Expanded(
                  flex: 3,
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr('1. Products in Print Queue'),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: textPrimary),
                        ),
                        const SizedBox(height: 12),
                        // Product Search & Add Dropdown
                        Autocomplete<Product>(
                          displayStringForOption: (p) => '${p.name} (${p.sku})',
                          optionsBuilder: (textEditingValue) {
                            if (textEditingValue.text.isEmpty) {
                              return const Iterable<Product>.empty();
                            }
                            return _allProducts.where((p) =>
                                p.name.toLowerCase().contains(
                                    textEditingValue.text.toLowerCase()) ||
                                p.sku.toLowerCase().contains(
                                    textEditingValue.text.toLowerCase()) ||
                                p.barcode.contains(textEditingValue.text));
                          },
                          onSelected: (p) => _addProductToPrint(p),
                          fieldViewBuilder: (context, controller, focusNode,
                              onFieldSubmitted) {
                            return TextField(
                              controller: controller,
                              focusNode: focusNode,
                              decoration: InputDecoration(
                                hintText: PosLocalization.tr(
                                    'Search product to add to print queue...'),
                                hintStyle: const TextStyle(
                                    fontSize: 13, color: Color(0xFF94A3B8)),
                                prefixIcon: const Icon(Icons.search,
                                    size: 18, color: Color(0xFF94A3B8)),
                                isDense: true,
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                        color: Color(0xFFE2E8F0))),
                                enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: const BorderSide(
                                        color: Color(0xFFE2E8F0))),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 14),

                        if (selectedProducts.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(24),
                            alignment: Alignment.center,
                            child: Text(
                                PosLocalization.tr(
                                    'No products selected. Search above to add items.'),
                                style: const TextStyle(
                                    color: Color(0xFF94A3B8), fontSize: 13)),
                          )
                        else
                          Column(
                            children: selectedProducts.map((p) {
                              final qty = _selectedProductQuantities[p.id] ?? 1;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: innerBg,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(p.name,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13)),
                                          Text(
                                              'SKU: ${p.sku}  •  ${CurrencyFormatter.exact((p.sellingPrice).toDouble(), currency: currency)}',
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Color(0xFF64748B))),
                                        ],
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        IconButton(
                                          icon: const Icon(
                                              Icons.remove_circle_outline,
                                              size: 18,
                                              color: Color(0xFF64748B)),
                                          onPressed: qty > 1
                                              ? () => setState(() =>
                                                  _selectedProductQuantities[
                                                      p.id!] = qty - 1)
                                              : () => _removeProductFromPrint(
                                                  p.id!),
                                        ),
                                        Container(
                                          width: 36,
                                          alignment: Alignment.center,
                                          child: Text('$qty',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                        ),
                                        IconButton(
                                          icon: const Icon(
                                              Icons.add_circle_outline,
                                              size: 18,
                                              color: Color(0xFF4F46E5)),
                                          onPressed: () => setState(() =>
                                              _selectedProductQuantities[
                                                  p.id!] = qty + 1),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline,
                                              size: 18,
                                              color: Color(0xFFDC2626)),
                                          onPressed: () =>
                                              _removeProductFromPrint(p.id!),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 18),

                // Right Column: Label Format & Fields Settings
                Expanded(
                  flex: 2,
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr('2. Label Information & Format'),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: textPrimary),
                        ),
                        const SizedBox(height: 12),
                        Text(PosLocalization.tr('Sheet / Roll Layout'),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: textSecondary)),
                        const SizedBox(height: 6),
                        SmartMenuDropdown<String>(
                          value: _paperSize,
                          items: const [
                            'Continuous Roll (50mm x 25mm)',
                            '38mm x 25mm (Thermal Roll)',
                            '40mm x 30mm (Thermal Roll)',
                            '100mm x 50mm (Shipping Roll)',
                            'Jewelry Tag (38mm x 15mm)',
                            'Custom Roll (mm)',
                            '24 Labels per Sheet (A4)',
                            '30 Labels per Sheet (A4)',
                            '40 Labels per Sheet (A4)',
                          ],
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide:
                                    const BorderSide(color: Color(0xFFE2E8F0))),
                          ),
                          labelBuilder: (e) => e,
                          onChanged: (val) => setState(() => _paperSize = val),
                        ),
                        if (_paperSize == 'Custom Roll (mm)') ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  initialValue:
                                      _customWidthMm.toStringAsFixed(0),
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText: PosLocalization.tr('Width (mm)'),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onChanged: (v) {
                                    final val = double.tryParse(v);
                                    if (val != null && val > 0) {
                                      setState(() => _customWidthMm = val);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  initialValue:
                                      _customHeightMm.toStringAsFixed(0),
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(
                                    labelText:
                                        PosLocalization.tr('Height (mm)'),
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onChanged: (v) {
                                    final val = double.tryParse(v);
                                    if (val != null && val > 0) {
                                      setState(() => _customHeightMm = val);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        Text(PosLocalization.tr('Fields to Print on Label'),
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF475569))),
                        Material(
                          color: Colors.transparent,
                          child: Column(
                            children: [
                              CheckboxListTile(
                                dense: true,
                                title: Text(
                                    PosLocalization.tr('Show Business Name'),
                                    style: const TextStyle(fontSize: 13)),
                                value: _showBusinessName,
                                activeColor: const Color(0xFF4F46E5),
                                onChanged: (v) => setState(
                                    () => _showBusinessName = v ?? true),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                              ),
                              CheckboxListTile(
                                dense: true,
                                title: Text(
                                    PosLocalization.tr(
                                        'Show Product Name & Unit'),
                                    style: const TextStyle(fontSize: 13)),
                                value: _showProductName,
                                activeColor: const Color(0xFF4F46E5),
                                onChanged: (v) => setState(
                                    () => _showProductName = v ?? true),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                              ),
                              CheckboxListTile(
                                dense: true,
                                title: Text(
                                    PosLocalization.tr(
                                        'Show Retail Price (Inc. Tax)'),
                                    style: const TextStyle(fontSize: 13)),
                                value: _showPrice,
                                activeColor: const Color(0xFF4F46E5),
                                onChanged: (v) =>
                                    setState(() => _showPrice = v ?? true),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                              ),
                              CheckboxListTile(
                                dense: true,
                                title: Text(
                                    PosLocalization.tr(
                                        'Show Numeric Barcode / SKU'),
                                    style: const TextStyle(fontSize: 13)),
                                value: _showBarcodeNumber,
                                activeColor: const Color(0xFF4F46E5),
                                onChanged: (v) => setState(
                                    () => _showBarcodeNumber = v ?? true),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                              ),
                              CheckboxListTile(
                                dense: true,
                                title: Text(
                                    PosLocalization.tr('Show Expiry Date'),
                                    style: const TextStyle(fontSize: 13)),
                                value: _showExpiryDate,
                                activeColor: const Color(0xFF4F46E5),
                                onChanged: (v) => setState(
                                    () => _showExpiryDate = v ?? false),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                              ),
                              CheckboxListTile(
                                dense: true,
                                title: Text(
                                    PosLocalization.tr('Show Batch / Lot No'),
                                    style: const TextStyle(fontSize: 13)),
                                value: _showBatchNo,
                                activeColor: const Color(0xFF4F46E5),
                                onChanged: (v) =>
                                    setState(() => _showBatchNo = v ?? false),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Bottom Section: Live Printable Preview
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.preview_rounded,
                                size: 20, color: Color(0xFF4F46E5)),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                PosLocalization.trParams(
                                    'Live Print Preview ({size})',
                                    {'size': _paperSize}),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: textPrimary),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: innerBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: borderColor),
                        ),
                        child: Text(
                          PosLocalization.trParams(
                              '{count} Sticker Labels to print',
                              {'count': '$totalLabelsToPrint'}),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: textSecondary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (totalLabelsToPrint == 0)
                    Container(
                      padding: const EdgeInsets.all(32),
                      alignment: Alignment.center,
                      child: Text(
                          PosLocalization.tr(
                              'Add items above to preview printable barcode labels.'),
                          style: const TextStyle(color: Color(0xFF94A3B8))),
                    )
                  else ...[
                    if (totalLabelsToPrint > 24)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          'Showing first 24 of $totalLabelsToPrint labels in live preview (all $totalLabelsToPrint labels will print in PDF).',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4F46E5)),
                        ),
                      ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: selectedProducts
                          .expand((p) {
                            final qty = _selectedProductQuantities[p.id] ?? 0;
                            return List.generate(qty, (_) => p);
                          })
                          .take(24)
                          .map((p) {
                            return Container(
                              width: 210,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color:
                                        Colors.black.withValues(alpha: 0.18)),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Color(0x04000000),
                                      blurRadius: 4,
                                      offset: Offset(0, 1)),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_showBusinessName)
                                    Text(
                                      widget.settings.businessName,
                                      style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                          letterSpacing: -0.2),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  if (_showProductName)
                                    Text(
                                      p.name,
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF0F172A),
                                          fontWeight: FontWeight.w700),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  const SizedBox(height: 4),
                                  Builder(builder: (_) {
                                    final code = p.barcode.trim().isEmpty
                                        ? p.sku
                                        : p.barcode.trim();
                                    final bcType = p.barcodeType.isNotEmpty
                                        ? p.barcodeType
                                        : widget.settings.defaultBarcodeType;
                                    return _buildBarcodeVisual(
                                      code,
                                      barcodeType: bcType,
                                    );
                                  }),
                                  const SizedBox(height: 2),
                                  if (_showBarcodeNumber)
                                    Text(
                                      p.barcode.trim().isEmpty
                                          ? p.sku
                                          : p.barcode.trim(),
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF0F172A),
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.bold),
                                    ),
                                  if (_showPrice) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      PosLocalization.trParams(
                                          'Price: {price}', {
                                        'price': CurrencyFormatter.exact(
                                            (p.sellingPrice).toDouble(),
                                            currency: currency)
                                      }),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF0F172A)),
                                    ),
                                  ],
                                  if (_showExpiryDate &&
                                      p.expiryDate != null &&
                                      p.expiryDate!.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'EXP: ${p.expiryDate}',
                                      style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFDC2626)),
                                    ),
                                  ],
                                  if (_showBatchNo &&
                                      p.batchNumber != null &&
                                      p.batchNumber!.isNotEmpty) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      'BATCH: ${p.batchNumber}',
                                      style: const TextStyle(
                                          fontSize: 9,
                                          color: Color(0xFF475569)),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          })
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RealBarcodePainter extends CustomPainter {
  final Iterable<pw.BarcodeElement> elements;
  const _RealBarcodePainter(this.elements);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    for (final e in elements) {
      if (e is pw.BarcodeBar && e.black) {
        canvas.drawRect(
          Rect.fromLTWH(e.left, e.top, e.width, e.height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RealBarcodePainter oldDelegate) =>
      oldDelegate.elements != elements;
}
