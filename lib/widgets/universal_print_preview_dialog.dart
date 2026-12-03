import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../widgets/app_toast.dart';
import '../models/models.dart';
import '../services/localization_service.dart';
import '../services/pdf_export_service.dart';
import '../services/print_service.dart';
import 'smart_menu_dropdown.dart';

class UniversalPrintPreviewDialog extends StatefulWidget {
  final String title;
  final String Function(String paperSize)? htmlGenerator;
  final String? htmlContent;
  final String plainTextContent;
  final BusinessSettings settings;
  final String defaultPaperSize;
  final Future<Uint8List> Function(String paperSize)? pdfGenerator;
  final bool preferPdfPreview;

  const UniversalPrintPreviewDialog({
    super.key,
    required this.title,
    this.htmlGenerator,
    this.htmlContent,
    this.plainTextContent = '',
    required this.settings,
    this.defaultPaperSize = '80mm',
    this.pdfGenerator,
    this.preferPdfPreview = false,
  });

  /// Exposes HTML-to-readable-text normalization for unit/widget tests and
  /// clipboard text export so table rows remain horizontal on one line.
  static String formatHtmlAsReadableText(String html) =>
      _UniversalPrintPreviewDialogState._htmlToReadableText(html);

  @override
  State<UniversalPrintPreviewDialog> createState() =>
      _UniversalPrintPreviewDialogState();
}

class _UniversalPrintPreviewDialogState
    extends State<UniversalPrintPreviewDialog> {
  late String _selectedPaperSize;
  bool _isPrinting = false;
  bool _loadingPreview = false;
  bool _grayscale = true;
  PrintPreviewBundle? _bundle;
  String? _selectedPrinter;
  int _currentPage = 0;
  double _zoom = 1.0;
  int _previewGeneration = 0;

  bool get _canRenderVisualPreview =>
      Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    final norm = widget.defaultPaperSize.trim().toLowerCase();
    if (norm == '58mm') {
      _selectedPaperSize = '58mm';
    } else if (norm.startsWith('a4')) {
      _selectedPaperSize = 'a4';
    } else {
      _selectedPaperSize = '80mm';
    }
    if (_canRenderVisualPreview) {
      _prepareVisualPreview();
    }
  }

  Future<void> _prepareVisualPreview() async {
    final html = _getHtml(_selectedPaperSize).trim();
    if (html.isEmpty && widget.pdfGenerator == null) return;

    final gen = ++_previewGeneration;
    if (mounted) {
      setState(() {
        _loadingPreview = true;
        _bundle = null;
        _currentPage = 0;
      });
    }

    try {
      Uint8List? pdfBytes;
      if (widget.preferPdfPreview && widget.pdfGenerator != null) {
        pdfBytes = await widget.pdfGenerator!(_selectedPaperSize);
      }
      if ((pdfBytes == null || pdfBytes.isEmpty) && html.isNotEmpty) {
        pdfBytes = await PrintService.htmlToPdfBytes(
          html,
          title: widget.title,
          settings: widget.settings,
        );
      }
      if ((pdfBytes == null || pdfBytes.isEmpty) &&
          widget.pdfGenerator != null) {
        pdfBytes = await widget.pdfGenerator!(_selectedPaperSize);
      }
      if (pdfBytes != null && pdfBytes.isNotEmpty) {
        final bundle = await PrintService.buildWindowsPrintPreview(pdfBytes);
        if (!mounted || gen != _previewGeneration) return;
        setState(() {
          _bundle = bundle;
          _selectedPrinter = (_selectedPrinter != null &&
                  bundle.printers.contains(_selectedPrinter))
              ? _selectedPrinter
              : (bundle.defaultPrinter ??
                  (bundle.printers.isNotEmpty ? bundle.printers.first : null));
          _loadingPreview = false;
        });
        return;
      }
    } catch (_) {
      // Fall back cleanly to formatted text view if headless Edge preview fails.
    }

    if (mounted && gen == _previewGeneration) {
      setState(() => _loadingPreview = false);
    }
  }

  String _getHtml(String paperSize) {
    if (widget.htmlGenerator != null) {
      return widget.htmlGenerator!(paperSize);
    }
    return widget.htmlContent ?? '';
  }

  String _getDisplayText() {
    if (widget.plainTextContent.trim().isNotEmpty) {
      return widget.plainTextContent;
    }
    final rawHtml = _getHtml(_selectedPaperSize);
    if (rawHtml.trim().isEmpty) return '';
    return _htmlToReadableText(rawHtml);
  }

  static String _htmlToReadableText(String html) {
    // Strip style/script/title blocks and collapse HTML source indentation
    // BEFORE injecting line breaks for structural tags so table rows stay horizontal.
    var text = html
        .replaceAll(
            RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), '')
        .replaceAll(
            RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), '')
        .replaceAll(
            RegExp(r'<title[^>]*>[\s\S]*?</title>', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ');

    // Keep multi-element table cells (<br>, <div>, <span>) on a single row.
    text = text.replaceAllMapped(
      RegExp(r'<(td|th)(\b[^>]*)>([\s\S]*?)</\1>', caseSensitive: false),
      (m) {
        final inner = (m.group(3) ?? '')
            .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
            .replaceAll(
                RegExp(r'</?(div|p|span|small|strong|b|em)[^>]*>',
                    caseSensitive: false),
                ' ')
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        return inner.isEmpty ? '  |  ' : ' $inner  |  ';
      },
    );

    text = text
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
            RegExp(r'</(tr|p|div|h[1-6]|li)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&bull;', '•')
        .replaceAll('&ndash;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&le;', '<=')
        .replaceAll('&ge;', '>=')
        .replaceAll('&times;', '×')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");

    final lines = text
        .split('\n')
        .map((l) => l
            .replaceAll(RegExp(r'[ \t]+'), ' ')
            .replaceAll(RegExp(r'^\s*\|\s*'), '')
            .replaceAll(RegExp(r'\s*\|\s*$'), '')
            .trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return lines.join('\n');
  }

  Future<void> _handlePrint() async {
    setState(() => _isPrinting = true);
    final PrintDispatchResult res;
    if (_bundle != null && _bundle!.pdfBytes.isNotEmpty) {
      res = await PrintService.directPrintPdfBytes(
        pdfBytes: _bundle!.pdfBytes,
        documentName: widget.title,
        printerName: _selectedPrinter,
        landscape: _bundle!.defaultLandscape,
        grayscale: _grayscale,
      );
    } else {
      final html = _getHtml(_selectedPaperSize);
      res = await PrintService.printHtmlDocument(
        context: context,
        settings: widget.settings,
        htmlContent: html,
        title: widget.title,
        paperSize: _selectedPaperSize,
        pdfFallback: widget.pdfGenerator != null
            ? () => widget.pdfGenerator!(_selectedPaperSize)
            : null,
      );
    }
    if (mounted) {
      setState(() => _isPrinting = false);
      if (res.printed) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.print_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(PosLocalization.tr(
                      'Document dispatched to Windows Print Manager!',
                      settings: widget.settings)),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      } else if (res.error != null) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Print failed: ${res.error}'),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isA4 = _selectedPaperSize == 'a4' || _selectedPaperSize == 'A4';
    final is58 = _selectedPaperSize == '58mm';
    final previewWidth = isA4 ? 680.0 : (is58 ? 320.0 : 420.0);
    final dialogWidth =
        (previewWidth + 40) < 560.0 ? 560.0 : (previewWidth + 40);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Center(
        child: Container(
          width: dialogWidth,
          constraints: const BoxConstraints(maxHeight: 820),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            boxShadow: const [
              BoxShadow(
                  color: Colors.black26, blurRadius: 28, offset: Offset(0, 10)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header Controls Bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                  borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(15),
                      topRight: Radius.circular(15)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(Icons.print_rounded,
                              color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.title,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Row(
                      children: [
                        // Paper Size Dropdown
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF334155)),
                          ),
                          child: SmartMenuDropdown<String>(
                            value: _selectedPaperSize,
                            items: const ['80mm', '58mm', 'a4'],
                            compact: true,
                            isExpanded: false,
                            menuMinWidth: 190,
                            iconColor: Colors.white70,
                            textStyle: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                            labelBuilder: (val) => PosLocalization.tr(
                              switch (val) {
                                '58mm' => '58mm Thermal (Mini)',
                                'a4' => 'A4 Standard Sheet',
                                _ => '80mm Thermal (POS)',
                              },
                              settings: widget.settings,
                            ),
                            onChanged: (val) {
                              setState(() => _selectedPaperSize = val);
                              if (_canRenderVisualPreview) {
                                _prepareVisualPreview();
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white70, size: 20),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Compact WYSIWYG Preview Toolbar (Printer, B&W mode, Pages, Zoom)
              if (_bundle != null && _bundle!.pagePngs.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    border: Border(
                      bottom: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_bundle!.printers.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.local_printshop_outlined,
                                size: 15,
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF475569)),
                            const SizedBox(width: 6),
                            Container(
                              constraints: const BoxConstraints(maxWidth: 230),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: SmartMenuDropdown<String>(
                                value:
                                    _selectedPrinter ?? _bundle!.printers.first,
                                items: _bundle!.printers,
                                compact: true,
                                isExpanded: false,
                                menuMinWidth: 230,
                                labelBuilder: (p) => p,
                                onChanged: (val) =>
                                    setState(() => _selectedPrinter = val),
                              ),
                            ),
                          ],
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                            label: const Text('B&W (Mono)',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700)),
                            selected: _grayscale,
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) => setState(() => _grayscale = v),
                          ),
                          if (_bundle!.pagePngs.length > 1)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon:
                                      const Icon(Icons.chevron_left, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                      minWidth: 28, minHeight: 28),
                                  onPressed: _currentPage > 0
                                      ? () => setState(() => _currentPage--)
                                      : null,
                                ),
                                Text(
                                  'Page ${_currentPage + 1}/${_bundle!.pagePngs.length}',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600),
                                ),
                                IconButton(
                                  icon:
                                      const Icon(Icons.chevron_right, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                      minWidth: 28, minHeight: 28),
                                  onPressed: _currentPage <
                                          _bundle!.pagePngs.length - 1
                                      ? () => setState(() => _currentPage++)
                                      : null,
                                ),
                              ],
                            ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.zoom_out, size: 17),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                onPressed: _zoom > 0.6
                                    ? () => setState(() =>
                                        _zoom = (_zoom - 0.15).clamp(0.55, 2.0))
                                    : null,
                              ),
                              Text('${(_zoom * 100).round()}%',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)),
                              IconButton(
                                icon: const Icon(Icons.zoom_in, size: 17),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                onPressed: _zoom < 1.9
                                    ? () => setState(() =>
                                        _zoom = (_zoom + 0.15).clamp(0.55, 2.0))
                                    : null,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

              // Preview Content Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: _loadingPreview
                      ? Container(
                          width: previewWidth,
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(strokeWidth: 2.5),
                              const SizedBox(height: 12),
                              Text(
                                PosLocalization.tr(
                                    'Rendering exact print preview...',
                                    settings: widget.settings),
                                style: const TextStyle(
                                    color: Color(0xFF334155),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        )
                      : (_bundle != null && _bundle!.pagePngs.isNotEmpty)
                          ? SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Container(
                                width: previewWidth * _zoom,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border:
                                      Border.all(color: Colors.grey.shade400),
                                  boxShadow: const [
                                    BoxShadow(
                                        color: Colors.black26, blurRadius: 12)
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Builder(
                                  builder: (_) {
                                    final safePage = _currentPage.clamp(
                                        0, _bundle!.pagePngs.length - 1);
                                    final img = Image.memory(
                                      _bundle!.pagePngs[safePage],
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                    );
                                    return _grayscale
                                        ? ColorFiltered(
                                            colorFilter:
                                                const ColorFilter.matrix(
                                              PrintService.grayscaleColorMatrix,
                                            ),
                                            child: img,
                                          )
                                        : img;
                                  },
                                ),
                              ),
                            )
                          : Container(
                              width: previewWidth,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.grey.shade300),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Colors.black12, blurRadius: 8)
                                ],
                              ),
                              child: SelectableText(
                                _getDisplayText(),
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: Colors.black87,
                                  height: 1.35,
                                ),
                              ),
                            ),
                ),
              ),

              // Bottom Action Buttons
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFC),
                  borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(15),
                      bottomRight: Radius.circular(15)),
                  border: Border(
                      top: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0))),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: Text(PosLocalization.tr('Copy Text',
                                settings: widget.settings)),
                            onPressed: () => PrintService.copyToClipboard(
                                _getDisplayText(), context),
                          ),
                          if (_getHtml(_selectedPaperSize).trim().isNotEmpty)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              icon:
                                  const Icon(Icons.save_alt_rounded, size: 16),
                              label: Text(PosLocalization.tr('Save HTML',
                                  settings: widget.settings)),
                              onPressed: () {
                                final html = _getHtml(_selectedPaperSize);
                                PrintService.saveHtmlToFile(
                                    html, 'smartpos_doc', context);
                              },
                            ),
                          if (widget.pdfGenerator != null ||
                              (_bundle != null && _bundle!.pdfBytes.isNotEmpty))
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFDC2626),
                                side:
                                    const BorderSide(color: Color(0xFFDC2626)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8)),
                              ),
                              icon: const Icon(Icons.picture_as_pdf_rounded,
                                  size: 16),
                              label: Text(PosLocalization.tr('Export PDF',
                                  settings: widget.settings)),
                              onPressed: () async {
                                final messenger = AppToast.of(context);
                                try {
                                  final bytes = widget.pdfGenerator != null
                                      ? await widget
                                          .pdfGenerator!(_selectedPaperSize)
                                      : _bundle!.pdfBytes;
                                  final file =
                                      await PdfExportService.savePdfFile(
                                          bytes, widget.title);
                                  await PdfExportService.openPdfFile(file);
                                  if (!mounted) return;
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(PosLocalization.trParams(
                                          'PDF saved & opened: {path}',
                                          {'path': file.path},
                                          settings: widget.settings)),
                                      backgroundColor: const Color(0xFF10B981),
                                    ),
                                  );
                                } catch (e) {
                                  if (!mounted) return;
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text('PDF export failed: $e'),
                                      backgroundColor: Colors.redAccent,
                                    ),
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          elevation: 2,
                        ),
                        icon: _isPrinting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.print_rounded, size: 18),
                        label: Text(_isPrinting
                            ? PosLocalization.tr('Printing...',
                                settings: widget.settings)
                            : PosLocalization.trParams(
                                'Print to Windows Printer ({size})',
                                {'size': _selectedPaperSize},
                                settings: widget.settings)),
                        onPressed: _isPrinting ? null : _handlePrint,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
