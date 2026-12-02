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

  const UniversalPrintPreviewDialog({
    super.key,
    required this.title,
    this.htmlGenerator,
    this.htmlContent,
    this.plainTextContent = '',
    required this.settings,
    this.defaultPaperSize = '80mm',
    this.pdfGenerator,
  });

  @override
  State<UniversalPrintPreviewDialog> createState() =>
      _UniversalPrintPreviewDialogState();
}

class _UniversalPrintPreviewDialogState
    extends State<UniversalPrintPreviewDialog> {
  late String _selectedPaperSize;
  bool _isPrinting = false;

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
    var text = html
        .replaceAll(
            RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), '')
        .replaceAll(
            RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
            RegExp(r'</(tr|p|div|h[1-6]|li)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(td|th)>', caseSensitive: false), '  |  ')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    final lines = text
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'\s*\|\s*$'), '').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return lines.join('\n');
  }

  Future<void> _handlePrint() async {
    setState(() => _isPrinting = true);
    final html = _getHtml(_selectedPaperSize);
    final res = await PrintService.printHtmlDocument(
      context: context,
      settings: widget.settings,
      htmlContent: html,
      title: widget.title,
      paperSize: _selectedPaperSize,
      pdfFallback: widget.pdfGenerator != null
          ? () => widget.pdfGenerator!(_selectedPaperSize)
          : null,
    );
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
                            onChanged: (val) =>
                                setState(() => _selectedPaperSize = val),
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

              // Preview Content Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    width: previewWidth,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade300),
                      boxShadow: const [
                        BoxShadow(color: Colors.black12, blurRadius: 8)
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
                          if (widget.pdfGenerator != null)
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
                                  final bytes = await widget
                                      .pdfGenerator!(_selectedPaperSize);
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
