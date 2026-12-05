import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/models.dart';
import '../widgets/native_print_dialog.dart';
import 'app_logger.dart';
import 'number_to_words_service.dart';
import 'localization_service.dart';
import 'urdu_font_service.dart';
import '../utils/currency_formatter.dart';

class PrintDispatchResult {
  final bool printed;
  final bool cancelled;
  final String? error;

  const PrintDispatchResult({
    required this.printed,
    this.cancelled = false,
    this.error,
  });
}

class PrintPreviewBundle {
  final Uint8List pdfBytes;
  final List<Uint8List> pagePngs;
  final List<String> printers;
  final String? defaultPrinter;
  final bool defaultLandscape;

  const PrintPreviewBundle({
    required this.pdfBytes,
    required this.pagePngs,
    required this.printers,
    this.defaultPrinter,
    this.defaultLandscape = false,
  });
}

class PrintService {
  /// Standard ITU-R BT.709 luminance grayscale matrix for monochrome B&W print previews.
  static const List<double> grayscaleColorMatrix = <double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0, //
  ];

  /// Returns an HTML `<img>` element embedding the uploaded business logo as a
  /// data URI whenever [settings.logoPath] points to an existing local file.
  static String _htmlLogoTag(
    BusinessSettings settings, {
    double size = 42,
    bool centered = false,
    bool respectReceiptToggle = false,
  }) {
    if (respectReceiptToggle && !settings.showLogoOnReceipt) return '';
    final path = settings.logoPath.trim();
    if (path.isEmpty) return '';
    try {
      final file = File(path);
      if (!file.existsSync()) return '';
      final bytes = file.readAsBytesSync();
      if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) return '';
      final lower = path.toLowerCase();
      final mime = lower.endsWith('.jpg') || lower.endsWith('.jpeg')
          ? 'image/jpeg'
          : (lower.endsWith('.webp')
              ? 'image/webp'
              : (lower.endsWith('.gif') ? 'image/gif' : 'image/png'));
      final b64 = base64Encode(bytes);
      final sizePx = size.toStringAsFixed(0);
      final marginStyle = centered
          ? 'margin: 0 auto 6px auto; display: block;'
          : 'margin-right: 10px; flex-shrink: 0;';
      return '<img src="data:$mime;base64,$b64" alt="${_escape(settings.businessName)}" '
          'style="width: ${sizePx}px; height: ${sizePx}px; object-fit: contain; border-radius: 6px; $marginStyle" />';
    } catch (_) {
      return '';
    }
  }

  static String? _findHeadlessBrowserExecutable() {
    if (!Platform.isWindows) return null;
    final pf86 =
        Platform.environment['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)';
    final pf = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final candidates = <String>[
      '$pf86\\Microsoft\\Edge\\Application\\msedge.exe',
      '$pf\\Microsoft\\Edge\\Application\\msedge.exe',
      if (localAppData.isNotEmpty)
        '$localAppData\\Microsoft\\Edge\\Application\\msedge.exe',
      '$pf\\Google\\Chrome\\Application\\chrome.exe',
      '$pf86\\Google\\Chrome\\Application\\chrome.exe',
      if (localAppData.isNotEmpty)
        '$localAppData\\Google\\Chrome\\Application\\chrome.exe',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  /// Injects `dir="rtl"` and RTL CSS rules into HTML documents whenever the
  /// active primary language is right-to-left (Urdu, Arabic, Persian, Pashto).
  static String applyRtlHtmlDirection(
    String html, {
    BusinessSettings? settings,
  }) {
    final lang = (settings?.activePrimaryLanguage ??
            PosLocalization.settingsNotifier.value?.activePrimaryLanguage ??
            'en')
        .trim()
        .toLowerCase();
    if (!PosLocalization.isRtl(lang)) return html;

    var out = html;
    if (!RegExp(r'<html[^>]*dir\s*=', caseSensitive: false).hasMatch(out)) {
      out = out.replaceFirst(
        RegExp(r'<html([^>]*)>', caseSensitive: false),
        '<html\$1 dir="rtl" lang="$lang">',
      );
    }
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final secPct =
        (((settings?.secondaryFontScale ?? 0.82).clamp(0.68, 1.0)) * 100)
            .round();
    final rtlCss =
        '<style data-smartpos-rtl="1">body{direction:rtl;text-align:right;font-family:$cssFont;}table{direction:rtl;}.sec-lang{font-size:$secPct%;opacity:0.88;}</style>';
    if (!out.contains('data-smartpos-rtl')) {
      if (RegExp(r'</head>', caseSensitive: false).hasMatch(out)) {
        out = out.replaceFirst(
          RegExp(r'</head>', caseSensitive: false),
          '$rtlCss</head>',
        );
      } else {
        out = '$rtlCss$out';
      }
    }
    return out;
  }

  static String _prepareHtmlForHeadlessPdf(
    String html, {
    BusinessSettings? settings,
  }) {
    // Strip auto-invoking window.print() scripts so headless PDF export never stalls.
    var cleaned = applyRtlHtmlDirection(html, settings: settings).replaceAll(
      RegExp(
        r'<script[^>]*>[\s\S]*?window\.print\s*\(\s*\)[\s\S]*?</script>',
        caseSensitive: false,
      ),
      '',
    );
    if (!cleaned.contains('charset=')) {
      cleaned = cleaned.replaceFirst(
        RegExp(r'<head>', caseSensitive: false),
        '<head><meta charset="utf-8">',
      );
    }
    return cleaned;
  }

  /// Renders HTML into vector PDF bytes via headless Edge/Chrome without opening
  /// any browser window, preserving Unicode scripts (Urdu/Arabic/Farsi) and CSS.
  static Future<Uint8List?> htmlToPdfBytes(
    String htmlContent, {
    String title = 'Document',
    BusinessSettings? settings,
  }) async {
    final exe = _findHeadlessBrowserExecutable();
    if (exe == null) return null;

    final tempDir = Directory.systemTemp;
    final cleanTitle = title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final htmlFile =
        File('${tempDir.path}\\smartpos_${cleanTitle}_$stamp.html');
    final pdfFile = File('${tempDir.path}\\smartpos_${cleanTitle}_$stamp.pdf');
    final userDataDir = Directory('${tempDir.path}\\smartpos_edge_pdf_$stamp');

    try {
      await htmlFile.writeAsString(
        _prepareHtmlForHeadlessPdf(htmlContent, settings: settings),
      );
      final uri = Uri.file(htmlFile.path).toString();
      final result = await Process.run(
        exe,
        [
          '--headless',
          '--disable-gpu',
          '--no-first-run',
          '--no-pdf-header-footer',
          '--user-data-dir=${userDataDir.path}',
          '--print-to-pdf=${pdfFile.path}',
          uri,
        ],
      ).timeout(const Duration(seconds: 20));

      if (await pdfFile.exists()) {
        final bytes = await pdfFile.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }
      AppLogger.warning(
        'PrintService',
        'Headless PDF export exited with ${result.exitCode}: ${result.stderr}',
      );
      return null;
    } catch (e, st) {
      AppLogger.warning(
          'PrintService', 'Headless HTML-to-PDF conversion failed', e, st);
      return null;
    } finally {
      try {
        if (await htmlFile.exists()) await htmlFile.delete();
      } catch (_) {}
      try {
        if (await pdfFile.exists()) await pdfFile.delete();
      } catch (_) {}
      try {
        if (await userDataDir.exists()) {
          await userDataDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  static const String _winRtPdfPreamble = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage, ContentType=WindowsRuntime]

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
function AwaitOp($op, $type) {
  $netTask = $asTaskGeneric.MakeGenericMethod($type).Invoke($null, @($op))
  $netTask.Wait(-1) | Out-Null
  return $netTask.Result
}
$asTaskAction = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
})[0]
function AwaitAct($act) {
  $netTask = $asTaskAction.Invoke($null, @($act))
  $netTask.Wait(-1) | Out-Null
}
''';

  /// Renders PDF pages as PNGs via WinRT PdfDocument and enumerates installed
  /// Windows printers so the in-app Print Preview dialog shows live pages.
  static Future<PrintPreviewBundle> buildWindowsPrintPreview(
      Uint8List pdfBytes) async {
    final tempDir = Directory.systemTemp;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final workDir = Directory('${tempDir.path}\\smartpos_preview_$stamp');
    final pdfFile = File('${workDir.path}\\doc.pdf');
    final psFile = File('${workDir.path}\\preview.ps1');

    final script = '''
$_winRtPdfPreamble
\$pdfPath = '${pdfFile.path.replaceAll("'", "''")}'
\$outDir = '${workDir.path.replaceAll("'", "''")}'
\$file = AwaitOp ([Windows.Storage.StorageFile]::GetFileFromPathAsync(\$pdfPath)) ([Windows.Storage.StorageFile])
\$pdfDoc = AwaitOp ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync(\$file)) ([Windows.Data.Pdf.PdfDocument])
\$pageCount = [int]\$pdfDoc.PageCount
\$isLandscape = \$false
\$pngFiles = @()
for (\$i = 0; \$i -lt \$pageCount; \$i++) {
  \$page = \$pdfDoc.GetPage([uint32]\$i)
  if (\$i -eq 0 -and \$page.Size.Width -gt 400 -and \$page.Size.Width -gt \$page.Size.Height) {
    \$isLandscape = \$true
  }
  \$stream = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
  \$opts = New-Object Windows.Data.Pdf.PdfPageRenderOptions
  \$dpiScale = [Math]::Min(4.0, [Math]::Max(2.0, 620.0 / [Math]::Max(1.0, \$page.Size.Width)))
  \$opts.DestinationWidth = [uint32]([Math]::Max(1, [int][Math]::Round(\$page.Size.Width * \$dpiScale)))
  \$opts.DestinationHeight = [uint32]([Math]::Max(1, [int][Math]::Round(\$page.Size.Height * \$dpiScale)))
  AwaitAct (\$page.RenderToStreamAsync(\$stream, \$opts))
  \$stream.Seek(0) | Out-Null
  \$netStream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead(\$stream)
  \$img = [System.Drawing.Image]::FromStream(\$netStream)
  \$outPng = Join-Path \$outDir ("page_" + \$i + ".png")
  \$img.Save(\$outPng, [System.Drawing.Imaging.ImageFormat]::Png)
  \$img.Dispose()
  \$netStream.Dispose()
  \$stream.Dispose()
  \$page.Dispose()
  \$pngFiles += \$outPng
}

\$defaultDoc = New-Object System.Drawing.Printing.PrintDocument
\$defaultName = \$defaultDoc.PrinterSettings.PrinterName
\$defaultDoc.Dispose()
\$printers = @([System.Drawing.Printing.PrinterSettings]::InstalledPrinters | ForEach-Object { \$_ })

@{
  defaultPrinter = \$defaultName
  printers = \$printers
  defaultLandscape = \$isLandscape
  pages = \$pngFiles
} | ConvertTo-Json -Compress
''';

    try {
      await workDir.create(recursive: true);
      await pdfFile.writeAsBytes(pdfBytes, flush: true);
      await psFile.writeAsString(script, flush: true);
      final res = await Process.run(
        'powershell.exe',
        [
          '-STA',
          '-NoProfile',
          '-WindowStyle',
          'Hidden',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          psFile.path,
        ],
      ).timeout(const Duration(seconds: 30));
      if (res.exitCode != 0) {
        throw Exception('${res.stderr}'.trim());
      }
      final rawJson = '${res.stdout}'.trim();
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final rawPrinters = decoded['printers'];
      final printers = <String>[
        if (rawPrinters is List)
          ...rawPrinters.map((e) => e.toString())
        else if (rawPrinters is String && rawPrinters.isNotEmpty)
          rawPrinters,
      ];
      final rawPages = decoded['pages'];
      final pagePaths = <String>[
        if (rawPages is List)
          ...rawPages.map((e) => e.toString())
        else if (rawPages is String && rawPages.isNotEmpty)
          rawPages,
      ];
      final pagePngs = <Uint8List>[];
      for (final p in pagePaths) {
        final f = File(p);
        if (await f.exists()) {
          pagePngs.add(await f.readAsBytes());
        }
      }
      return PrintPreviewBundle(
        pdfBytes: pdfBytes,
        pagePngs: pagePngs,
        printers: printers,
        defaultPrinter: decoded['defaultPrinter']?.toString(),
        defaultLandscape: decoded['defaultLandscape'] == true,
      );
    } finally {
      try {
        if (await workDir.exists()) {
          await workDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// Dispatches PDF bytes straight to the selected Windows printer spooler
  /// (or optional OS driver dialog) via WinRT PdfDocument + .NET PrintDocument.
  static Future<PrintDispatchResult> directPrintPdfBytes({
    required Uint8List pdfBytes,
    required String documentName,
    String? printerName,
    int copies = 1,
    bool? landscape,
    bool grayscale = false,
    bool showSystemDialog = false,
  }) async {
    return _printPdfOnWindows(
      pdfBytes: pdfBytes,
      documentName: documentName,
      printerName: printerName,
      copies: copies,
      landscape: landscape,
      grayscale: grayscale,
      showDialogPrompt: showSystemDialog,
    );
  }

  /// Dispatches PDF bytes straight to the native Windows PrintDialog or
  /// chosen Windows printer using built-in WinRT PdfDocument + .NET
  /// (zero Flutter plugins, zero symlinks, zero browser windows).
  static Future<PrintDispatchResult> _printPdfOnWindows({
    required Uint8List pdfBytes,
    required String documentName,
    String? printerName,
    int copies = 1,
    bool? landscape,
    bool grayscale = false,
    bool showDialogPrompt = true,
  }) async {
    final tempDir = Directory.systemTemp;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final pdfFile = File('${tempDir.path}\\smartpos_job_$stamp.pdf');
    final psFile = File('${tempDir.path}\\smartpos_job_$stamp.ps1');
    final escapedName = documentName.replaceAll("'", "''");
    final escapedPrinter = (printerName ?? '').replaceAll("'", "''");
    final landscapeExpr =
        landscape == null ? '\$null' : (landscape ? '\$true' : '\$false');

    final script = '''
$_winRtPdfPreamble
\$pdfPath = '${pdfFile.path.replaceAll("'", "''")}'
\$file = AwaitOp ([Windows.Storage.StorageFile]::GetFileFromPathAsync(\$pdfPath)) ([Windows.Storage.StorageFile])
\$pdfDoc = AwaitOp ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync(\$file)) ([Windows.Data.Pdf.PdfDocument])
if (\$pdfDoc.PageCount -le 0) {
  throw 'PDF has 0 pages.'
}

\$printDoc = New-Object System.Drawing.Printing.PrintDocument
\$printDoc.DocumentName = '$escapedName'
\$printDoc.DefaultPageSettings.Margins = New-Object System.Drawing.Printing.Margins(0, 0, 0, 0)
\$firstPage = \$pdfDoc.GetPage([uint32]0)
\$landscapeOverride = $landscapeExpr
if (\$null -ne \$landscapeOverride) {
  \$printDoc.DefaultPageSettings.Landscape = [bool]\$landscapeOverride
} elseif (\$firstPage.Size.Width -gt 400 -and \$firstPage.Size.Width -gt \$firstPage.Size.Height) {
  \$printDoc.DefaultPageSettings.Landscape = \$true
}
\$firstPage.Dispose()
\$printerOverride = '$escapedPrinter'
if (\$printerOverride.Length -gt 0) {
  \$printDoc.PrinterSettings.PrinterName = \$printerOverride
}
if (${showDialogPrompt ? '\$false' : '\$true'} -and (-not \$printDoc.PrinterSettings.IsValid)) {
  throw ('Selected printer "' + \$printDoc.PrinterSettings.PrinterName + '" is not available or invalid.')
}
if (${copies.clamp(1, 99)} -gt 1) {
  \$printDoc.PrinterSettings.Copies = [int16]${copies.clamp(1, 99)}
}
if (${grayscale ? '\$true' : '\$false'}) {
  \$printDoc.DefaultPageSettings.Color = \$false
}

\$fromPage = 1
\$toPage = [int]\$pdfDoc.PageCount

if (${showDialogPrompt ? '\$true' : '\$false'}) {
  [System.Windows.Forms.Application]::EnableVisualStyles()
  \$owner = New-Object System.Windows.Forms.Form
  \$owner.ShowInTaskbar = \$false
  \$owner.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
  \$owner.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
  \$owner.Size = New-Object System.Drawing.Size(1, 1)
  \$owner.Opacity = 0
  \$owner.TopMost = \$true
  \$owner.Show()
  \$owner.Activate()

  \$dlg = New-Object System.Windows.Forms.PrintDialog
  \$dlg.Document = \$printDoc
  \$dlg.UseEXDialog = \$true
  \$dlg.AllowSomePages = \$true
  \$dlg.AllowCurrentPage = \$false
  \$dlg.AllowSelection = \$false
  \$dlg.PrinterSettings.MinimumPage = 1
  \$dlg.PrinterSettings.MaximumPage = [int]\$pdfDoc.PageCount
  \$dlg.PrinterSettings.FromPage = 1
  \$dlg.PrinterSettings.ToPage = [int]\$pdfDoc.PageCount

  \$res = \$dlg.ShowDialog(\$owner)
  \$owner.Close()
  \$owner.Dispose()
  if (\$res -ne [System.Windows.Forms.DialogResult]::OK) {
    exit 2
  }
  if (\$printDoc.PrinterSettings.PrintRange -eq [System.Drawing.Printing.PrintRange]::SomePages) {
    \$fromPage = [Math]::Max(1, \$printDoc.PrinterSettings.FromPage)
    \$toPage = [Math]::Min([int]\$pdfDoc.PageCount, \$printDoc.PrinterSettings.ToPage)
  }
}

\$script:curIndex = \$fromPage - 1
\$script:endIndex = \$toPage - 1
\$printDoc.add_PrintPage({
  param(\$sender, \$ev)
  \$page = \$pdfDoc.GetPage([uint32]\$script:curIndex)
  \$stream = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
  \$opts = New-Object Windows.Data.Pdf.PdfPageRenderOptions
  \$dpiScale = 3.125
  \$opts.DestinationWidth = [uint32]([Math]::Max(1, [int][Math]::Round(\$page.Size.Width * \$dpiScale)))
  \$opts.DestinationHeight = [uint32]([Math]::Max(1, [int][Math]::Round(\$page.Size.Height * \$dpiScale)))
  AwaitAct (\$page.RenderToStreamAsync(\$stream, \$opts))
  \$stream.Seek(0) | Out-Null
  \$netStream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead(\$stream)
  \$img = [System.Drawing.Image]::FromStream(\$netStream)
  try {
    \$ev.Graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    \$hardX = [float]\$ev.PageSettings.HardMarginX
    \$hardY = [float]\$ev.PageSettings.HardMarginY
    \$ev.Graphics.TranslateTransform(-\$hardX, -\$hardY)
    \$bounds = \$ev.PageBounds
    \$ratioX = [double]\$bounds.Width / [double]\$img.Width
    \$ratioY = [double]\$bounds.Height / [double]\$img.Height
    \$ratio = [Math]::Min(\$ratioX, \$ratioY)
    \$drawW = [float](\$img.Width * \$ratio)
    \$drawH = [float](\$img.Height * \$ratio)
    \$drawX = [float](\$bounds.X + ((\$bounds.Width - \$drawW) / 2.0))
    \$drawY = [float]\$bounds.Y
    \$ev.Graphics.DrawImage(\$img, \$drawX, \$drawY, \$drawW, \$drawH)
  } finally {
    \$img.Dispose()
    \$netStream.Dispose()
    \$stream.Dispose()
    \$page.Dispose()
  }
  \$script:curIndex++
  \$ev.HasMorePages = (\$script:curIndex -le \$script:endIndex)
})

\$printDoc.Print()
\$printDoc.Dispose()
''';

    try {
      await pdfFile.writeAsBytes(pdfBytes, flush: true);
      await psFile.writeAsString(script, flush: true);
      final procFuture = Process.run(
        'powershell.exe',
        [
          '-STA',
          '-NoProfile',
          '-WindowStyle',
          'Hidden',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          psFile.path,
        ],
      );
      final res = showDialogPrompt
          ? await procFuture
          : await procFuture.timeout(const Duration(seconds: 45));
      if (res.exitCode == 0) {
        return const PrintDispatchResult(printed: true);
      }
      if (res.exitCode == 2) {
        return const PrintDispatchResult(printed: false, cancelled: true);
      }
      final err = '${res.stderr}'.trim();
      AppLogger.warning(
          'PrintService', 'Windows PrintDialog failed (${res.exitCode}): $err');
      return PrintDispatchResult(
        printed: false,
        error: err.isNotEmpty
            ? err
            : 'Windows printer spooler returned code ${res.exitCode}.',
      );
    } catch (e, st) {
      AppLogger.warning('PrintService', 'Windows print exception', e, st);
      return PrintDispatchResult(printed: false, error: '$e');
    } finally {
      try {
        if (await pdfFile.exists()) await pdfFile.delete();
      } catch (_) {}
      try {
        if (await psFile.exists()) await psFile.delete();
      } catch (_) {}
    }
  }

  /// Prints HTML directly from inside the application. When [context] is
  /// supplied on Windows, shows the in-app live Print Preview & Printer Picker
  /// dialog before sending the job directly to the selected printer.
  static Future<PrintDispatchResult> printHtmlDocument({
    required String htmlContent,
    required String title,
    String? paperSize,
    Future<Uint8List> Function()? pdfFallback,
    String? printerName,
    bool showDialogPrompt = true,
    BuildContext? context,
    BusinessSettings? settings,
  }) async {
    final cleanTitle = title.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    try {
      if (Platform.isWindows) {
        if (showDialogPrompt && context != null && context.mounted) {
          return await NativePrintDialog.show(
            context,
            title: title,
            htmlContent: htmlContent,
            pdfFallback: pdfFallback,
            settings: settings,
          );
        }
        Uint8List? pdfBytes;
        if (htmlContent.trim().isNotEmpty) {
          pdfBytes = await htmlToPdfBytes(
            htmlContent,
            title: cleanTitle,
            settings: settings,
          );
        }
        if ((pdfBytes == null || pdfBytes.isEmpty) && pdfFallback != null) {
          pdfBytes = await pdfFallback();
        }
        if (pdfBytes != null && pdfBytes.isNotEmpty) {
          return await _printPdfOnWindows(
            pdfBytes: pdfBytes,
            documentName: title,
            printerName: printerName,
            copies: (settings?.invoicePrintCopies ?? 1).clamp(1, 5),
            showDialogPrompt: showDialogPrompt,
          );
        }
        return const PrintDispatchResult(
          printed: false,
          error:
              'Unable to prepare document for printing. Use PDF Export or ensure Microsoft Edge is installed.',
        );
      } else {
        final tempDir = Directory.systemTemp;
        final tempFile = File(
            '${tempDir.path}/smartpos_${cleanTitle}_${DateTime.now().millisecondsSinceEpoch}.html');
        await tempFile.writeAsString(htmlContent);
        await Process.run('open', [tempFile.path]);
        return const PrintDispatchResult(printed: true);
      }
    } catch (e, st) {
      AppLogger.warning('PrintService', 'Direct print failed', e, st);
      return PrintDispatchResult(printed: false, error: '$e');
    }
  }

  /// Opens the in-app Print Preview & Printer Dialog (or native Print Dialog
  /// when [context] is omitted) without launching a browser tab.
  static Future<bool> openPrintWindow({
    required String htmlContent,
    required String title,
    String? paperSize,
    Future<Uint8List> Function()? pdfFallback,
    BuildContext? context,
    BusinessSettings? settings,
  }) async {
    final res = await printHtmlDocument(
      htmlContent: htmlContent,
      title: title,
      paperSize: paperSize,
      pdfFallback: pdfFallback,
      context: context,
      settings: settings,
    );
    return res.printed;
  }

  /// Copies receipt or document text to clipboard
  static Future<void> copyToClipboard(String text, BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white, size: 18),
              SizedBox(width: 8),
              Text('Document content copied to clipboard!'),
            ],
          ),
          backgroundColor: Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  /// Saves HTML document to Downloads folder
  static Future<void> saveHtmlToFile(
      String htmlContent, String baseName, BuildContext context) async {
    try {
      final userProfile =
          Platform.environment['USERPROFILE'] ?? 'C:\\Users\\Public';
      final downloadDir = Directory('$userProfile\\Downloads');
      final targetDir =
          await downloadDir.exists() ? downloadDir : Directory(userProfile);
      final fileName =
          '${baseName}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.html';
      final file = File('${targetDir.path}\\$fileName');
      await file.writeAsString(htmlContent);

      if (context.mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Document saved to: ${file.path}'),
            backgroundColor: const Color(0xFF4F46E5),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              content: Text('Failed to save file: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  // ================= 1. BILL / THERMAL SALES INVOICE =================
  static String generateSaleInvoiceHtml({
    required Sale sale,
    required BusinessSettings settings,
    double tenderedAmount = 0.0,
    double changeReturn = 0.0,
    String? paperSizeOverride,
    double? customerPreviousBalance,
  }) {
    final cur = settings.currencySymbol;
    final cfg = settings.printConfig;
    final paperSize =
        (paperSizeOverride ?? cfg.paperSizeFor(PrintableDocType.sale, settings))
            .toLowerCase();
    final isA4 =
        paperSize == 'a4' || paperSize == 'a4 agency' || paperSize == 'a5';
    if (isA4) {
      return generateA4AgencyInvoiceHtml(
        sale: sale,
        settings: settings,
        customerPreviousBalance: customerPreviousBalance,
      );
    }
    final is58mm = paperSize.contains('58mm') || paperSize.contains('58 mm');
    final estimatedHeightMm =
        (115 + ((sale.items?.length ?? 0) * 14)).clamp(120, 3000);
    final pageSizeCss =
        is58mm ? '58mm ${estimatedHeightMm}mm' : '80mm ${estimatedHeightMm}mm';
    final maxWidthCss = is58mm ? '52mm' : '74mm';
    final basePt = cfg.baseFontSize.clamp(8.0, 14.0);
    final fontSizeCss =
        '${(is58mm ? (basePt - 0.5).clamp(8.0, 13.0) : basePt).toStringAsFixed(1)}pt';
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final docHeading = cfg.headingFor(PrintableDocType.sale, settings);
    final docFooter = cfg.footerFor(PrintableDocType.sale, settings);
    final accentHex = cfg.accentColorHex;
    final alignCss = cfg.headerAlignment;

    final itemsHtml = StringBuffer();
    if (sale.items != null) {
      for (int i = 0; i < sale.items!.length; i++) {
        final item = sale.items![i];
        final qStr = item.quantity == item.quantity.toInt()
            ? item.quantity.toInt().toString()
            : item.quantity.toStringAsFixed(2);
        final uLabel = item.unitName != null && item.unitName!.isNotEmpty
            ? ' ${item.unitName}'
            : '';
        // Thermal Slip Layout
        itemsHtml.writeln('''
          <tr style="border-bottom: 1px dashed #ccc;">
            <td colspan="4" style="padding-top: 4px; font-weight: bold;">${_escape(item.productName)}</td>
          </tr>
          <tr style="border-bottom: 1px dotted #ddd;">
            <td style="padding-bottom: 4px;">$qStr$uLabel x ${CurrencyFormatter.exact((item.unitPrice).toDouble(), currency: cur)}</td>
            <td style="padding-bottom: 4px; text-align:center;">${item.batchNumber != null && item.batchNumber!.isNotEmpty ? 'B:${item.batchNumber}' : ''}</td>
            <td style="padding-bottom: 4px; text-align:right;">${item.resolvedDiscountAmount > 0 ? item.formatDiscountTag(cur) : ''}</td>
            <td style="padding-bottom: 4px; text-align:right; font-weight: bold;">${CurrencyFormatter.exact((item.subtotal).toDouble(), currency: cur)}</td>
          </tr>
        ''');
      }
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Invoice - ${_escape(sale.invoiceNo)}</title>
  <style>
    @page {
      size: $pageSizeCss;
      margin: ${cfg.marginMm.clamp(2.0, 12.0).toStringAsFixed(1)}mm;
    }
    body {
      font-family: $cssFont;
      margin: 0;
      padding: 0;
      color: #000;
      background: #fff;
      font-size: $fontSizeCss;
      line-height: 1.35;
    }
    .sec-lang { font-size: ${(settings.secondaryFontScale * 100).round()}%; opacity: 0.85; }
    .ticket {
      max-width: $maxWidthCss;
      margin: 0 auto;
      padding: 2mm;
    }
    .text-center { text-align: center; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    .title { font-size: ${isA4 ? '22px' : '16px'}; font-weight: 900; letter-spacing: 0.5px; margin: 0; }
    .subtitle { font-size: 11px; color: #333; margin: 2px 0 6px 0; }
    .divider { border-top: 1px dashed #000; margin: 6px 0; }
    .double-divider { border-top: 2px solid #000; margin: 6px 0; }
    table { width: 100%; border-collapse: collapse; font-size: inherit; }
    th { border-bottom: 1px solid #000; padding: 4px; font-weight: bold; text-align: left; }
    td { padding: 3px 2px; }
    .totals-row td { padding: 2px 0; }
    .grand-total { font-size: ${isA4 ? '18px' : '15px'}; font-weight: 900; }
    .barcode-box { text-align: center; margin: 10px 0 4px 0; letter-spacing: 4px; font-family: monospace; font-size: 14px; }
    .footer-note { font-size: 10px; text-align: center; margin-top: 8px; color: #444; }
    @media print {
      body { margin: 0; }
      .no-print { display: none !important; }
    }
  </style>
  <script>
    window.addEventListener('load', function() {
      setTimeout(function() { window.print(); }, 250);
    });
  </script>
</head>
<body>
  <div class="ticket">
    <!-- Header -->
    <div style="text-align: $alignCss;">
      ${_htmlLogoTag(settings, size: cfg.logoHeightPx, centered: alignCss == 'center', respectReceiptToggle: true)}
      <div class="title" style="color: $accentHex;">${_escape(settings.businessName.toUpperCase())}</div>
      ${docHeading.isNotEmpty ? '<div style="font-size: 11px; font-weight: 800; letter-spacing: 0.6px; color: $accentHex; margin-top: 2px;">${_escape(docHeading.toUpperCase())}</div>' : ''}
      ${settings.receiptHeaderTagline.isNotEmpty ? '<div class="subtitle">${_escape(settings.receiptHeaderTagline)}</div>' : ''}
      ${cfg.showStoreAddress ? '<div style="font-size: 11px;">${_escape(settings.branchName)} &bull; ${_escape(settings.address)}</div>' : ''}
      ${cfg.showStorePhone && settings.phone.isNotEmpty ? '<div style="font-size: 11px;">${_escape(PosLocalization.tr('Ph', settings: settings))}: ${_escape(settings.phone)}</div>' : ''}
      ${cfg.showStoreEmail && settings.email.isNotEmpty ? '<div style="font-size: 10.5px;">${_escape(settings.email)}</div>' : ''}
      ${cfg.showTaxNumber && settings.enableTax && settings.taxNumber.isNotEmpty ? '<div style="font-size: 11px; font-weight: bold;">NTN / GST: ${_escape(settings.taxNumber)}</div>' : ''}
    </div>

    ${settings.receiptHeaderNote.isNotEmpty ? '<div class="text-center" style="font-size: 11px; margin-top: 4px;">${_escape(PosLocalization.tr(settings.receiptHeaderNote, settings: settings))}</div>' : ''}

    <div class="divider"></div>

    <!-- Invoice Meta Information -->
    <table>
      <tr>
        <td><strong>${_escape(PosLocalization.tr('Invoice #', settings: settings))}:</strong> ${_escape(sale.invoiceNo)}</td>
        <td class="text-right"><strong>${_escape(PosLocalization.tr('DATE', settings: settings))}:</strong> ${_formatDateTime(sale.createdAt)}</td>
      </tr>
      <tr>
        <td><strong>${_escape(PosLocalization.tr('CUSTOMER', settings: settings))}:</strong> ${_escape(sale.customerName.trim().toLowerCase() == 'walk-in customer' ? PosLocalization.tr('Walk-in Customer', settings: settings) : sale.customerName)}</td>
        <td class="text-right">${cfg.showPaymentDetails ? '<strong>${_escape(PosLocalization.tr('MODE', settings: settings))}:</strong> ${_escape(PosLocalization.tr(sale.paymentMethod.toUpperCase(), settings: settings))}' : ''}</td>
      </tr>
      ${cfg.showRepresentativeName && sale.representativeName.trim().isNotEmpty ? '<tr><td colspan="2"><strong>${_escape(PosLocalization.tr('Salesman / Handover', settings: settings))}:</strong> ${_escape(sale.representativeName.trim())}</td></tr>' : ''}
      ${settings.showCashierNameOnReceipt && sale.userName != null ? '<tr><td colspan="2"><strong>${_escape(PosLocalization.tr('CASHIER', settings: settings))}:</strong> ${_escape(sale.userName!.trim().toLowerCase() == 'cashier' ? PosLocalization.tr('Cashier', settings: settings) : sale.userName!)}</td></tr>' : ''}
    </table>

    <div class="divider"></div>

    <!-- Itemized List Table -->
    <table>
      ${isA4 ? '''
        <thead>
          <tr>
            <th style="width: 28px; text-align:center;">#</th>
            <th>${_escape(PosLocalization.tr('Item Description', settings: settings))}</th>
            <th>${_escape(PosLocalization.tr('Batch', settings: settings))}</th>
            <th>${_escape(PosLocalization.tr('Expiry', settings: settings))}</th>
            <th style="text-align:center;">${_escape(PosLocalization.tr('Qty', settings: settings))}</th>
            <th style="text-align:right;">${_escape(PosLocalization.tr('Rate', settings: settings))}</th>
            <th style="text-align:right;">${_escape(PosLocalization.tr('Disc', settings: settings))}</th>
            <th style="text-align:right;">${_escape(PosLocalization.tr('Total', settings: settings))}</th>
          </tr>
        </thead>
      ''' : '''
        <thead>
          <tr>
            <th colspan="2">${_escape(PosLocalization.tr('Item', settings: settings))}</th>
            <th style="text-align:right;">${_escape(PosLocalization.tr('Disc', settings: settings))}</th>
            <th style="text-align:right;">${_escape(PosLocalization.tr('Total', settings: settings))}</th>
          </tr>
        </thead>
      '''}
      <tbody>
        $itemsHtml
      </tbody>
    </table>

    <div class="divider"></div>

    <!-- Calculation Totals -->
    <table class="totals-row">
      <tr>
        <td>${_escape(PosLocalization.tr('Gross Subtotal', settings: settings))}:</td>
        <td class="text-right bold">${CurrencyFormatter.exact((sale.subtotal).toDouble(), currency: cur)}</td>
      </tr>
      ${sale.discount > 0 ? '''
      <tr>
        <td>${_escape(PosLocalization.tr('Bill Discount', settings: settings))}:</td>
        <td class="text-right bold" style="color: #dc2626;">-${CurrencyFormatter.exact((sale.discount).toDouble(), currency: cur)}</td>
      </tr>
      ''' : ''}
      ${sale.shipping > 0 ? '''
      <tr>
        <td>${_escape(PosLocalization.tr('Shipping / Delivery', settings: settings))}:</td>
        <td class="text-right bold">+${CurrencyFormatter.exact((sale.shipping).toDouble(), currency: cur)}</td>
      </tr>
      ''' : ''}
      ${settings.enableTax && settings.showTaxBreakdownOnReceipt && sale.taxAmount > 0 ? '''
      ${sale.taxBreakdownMap.entries.map((e) => '''
      <tr>
        <td style="color:#475569; padding-left:8px;">${_escape(e.key)}:</td>
        <td class="text-right">+${CurrencyFormatter.exact((e.value).toDouble(), currency: cur)}</td>
      </tr>
      ''').join()}
      <tr>
        <td>${_escape(PosLocalization.tr('Taxes / GST Total', settings: settings))}:</td>
        <td class="text-right bold">+${CurrencyFormatter.exact((sale.taxAmount).toDouble(), currency: cur)}</td>
      </tr>
      ''' : ''}
      <tr class="grand-total">
        <td style="border-top: 1px solid #000; border-bottom: 2px solid #000; padding: 4px 0;">${_escape(PosLocalization.tr('NET AMOUNT DUE', settings: settings))}:</td>
        <td class="text-right" style="border-top: 1px solid #000; border-bottom: 2px solid #000; padding: 4px 0;">${CurrencyFormatter.exact((sale.totalAmount).toDouble(), currency: cur)}</td>
      </tr>
      <tr>
        <td style="padding-top: 4px;">${_escape(PosLocalization.tr('Amount Tendered / Paid', settings: settings))}:</td>
        <td class="text-right bold" style="padding-top: 4px;">${CurrencyFormatter.exact(((tenderedAmount > 0 ? tenderedAmount : sale.paidAmount)).toDouble(), currency: cur)}</td>
      </tr>
      ${changeReturn > 0 ? '''
      <tr>
        <td>${_escape(PosLocalization.tr('Change Returned', settings: settings))}:</td>
        <td class="text-right bold">${CurrencyFormatter.exact((changeReturn).toDouble(), currency: cur)}</td>
      </tr>
      ''' : ''}
      ${sale.note.contains('Foreign') ? '''
      <tr>
        <td colspan="2" style="font-size: 9.5px; color: #374151; padding: 2px 0; border-top: 1px dashed #ccc;">${_escape(sale.note)}</td>
      </tr>
      ''' : ''}
      ${settings.showCustomerBalanceOnReceipt && sale.dueAmount > 0 ? '''
      <tr style="color: #b91c1c; font-weight: bold;">
        <td>${_escape(PosLocalization.tr('CURRENT BILL DUE', settings: settings))}:</td>
        <td class="text-right">${CurrencyFormatter.exact((sale.dueAmount).toDouble(), currency: cur)}</td>
      </tr>
      ''' : ''}
    </table>

    <!-- Real Scannable SVG Code 128 Barcode -->
    ${settings.showBarcodeOnReceipt && sale.invoiceNo.trim().isNotEmpty ? '''
      <div class="barcode-box">
        ${pw.Barcode.code128().toSvg(sale.invoiceNo.trim(), width: is58mm ? 160 : 210, height: 36, drawText: true, fontHeight: 10)}
      </div>
    ''' : ''}

    <div class="double-divider"></div>

    <!-- Return Policy & Footer Notice -->
    <div class="footer-note">
      ${settings.receiptReturnPolicy.isNotEmpty ? '<div>${_escape(PosLocalization.tr(settings.receiptReturnPolicy, settings: settings))}</div>' : ''}
      ${docFooter.isNotEmpty ? '<div style="margin-top: 4px; font-weight: bold;">${_escape(PosLocalization.tr(docFooter, settings: settings))}</div>' : ''}
      ${cfg.showSignatureLine ? '<div style="margin-top: 10px; border-top: 1px dashed #666; padding-top: 4px; font-size: 10px;">${_escape(PosLocalization.tr(cfg.signatureLabel, settings: settings))} ___________________</div>' : ''}
      <div style="margin-top: 4px; font-size: 9px; color: #888;">${_escape(PosLocalization.tr('Generated by Smart POS Enterprise System', settings: settings))}</div>
    </div>
  </div>
</body>
</html>
''';
  }

  // ================= 2. QUOTATION / ESTIMATE DOCUMENT =================
  static String generateQuotationHtml({
    Sale? quotation,
    Sale? sale,
    required BusinessSettings settings,
    String validDays = '15',
    String? paperSize,
    String? paperSizeOverride,
  }) {
    final effectiveQuotation = quotation ?? sale!;
    final cur = settings.currencySymbol;
    final cfg = settings.printConfig;
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final docHeading = cfg.headingFor(PrintableDocType.quotation, settings);
    final docFooter = cfg.footerFor(PrintableDocType.quotation, settings);
    final accentHex = cfg.accentColorHex;
    final effectivePaper = (paperSizeOverride ??
            paperSize ??
            cfg.paperSizeFor(PrintableDocType.quotation, settings))
        .toLowerCase();
    final pageSpec = effectivePaper == 'a5' ? 'A5 portrait' : 'A4 portrait';
    final itemsHtml = StringBuffer();
    if (effectiveQuotation.items != null) {
      for (int i = 0; i < effectiveQuotation.items!.length; i++) {
        final item = effectiveQuotation.items![i];
        final qStr = item.quantity == item.quantity.toInt()
            ? item.quantity.toInt().toString()
            : item.quantity.toStringAsFixed(2);
        final uLabel = item.unitName != null && item.unitName!.isNotEmpty
            ? ' ${item.unitName}'
            : '';
        itemsHtml.writeln('''
          <tr>
            <td style="text-align:center; padding: 6px;">${i + 1}</td>
            <td style="padding: 6px; font-weight:bold;">${_escape(item.productName)}</td>
            <td style="text-align:center; padding: 6px;">$qStr${_escape(uLabel)}</td>
            <td style="text-align:right; padding: 6px;">${CurrencyFormatter.exact((item.unitPrice).toDouble(), currency: cur)}</td>
            <td style="text-align:right; padding: 6px;">${item.resolvedDiscountAmount > 0 ? item.formatDiscountTag(cur) : '-'}</td>
            <td style="text-align:right; padding: 6px; font-weight:bold;">${CurrencyFormatter.exact((item.subtotal).toDouble(), currency: cur)}</td>
          </tr>
        ''');
      }
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Quotation - ${_escape(effectiveQuotation.invoiceNo)}</title>
  <style>
    @page { size: $pageSpec; margin: ${cfg.marginMm.clamp(4.0, 18.0).toStringAsFixed(1)}mm; }
    body { font-family: $cssFont; font-size: ${(cfg.baseFontSize + 2.0).clamp(9.0, 15.0).toStringAsFixed(1)}px; color: #1e293b; line-height: 1.4; }
    .box { border: 1px solid #cbd5e1; border-radius: 8px; padding: 16px; margin-bottom: 16px; }
    table { width: 100%; border-collapse: collapse; }
    th { background: #f1f5f9; padding: 8px 6px; text-align: left; font-size: 12px; border-bottom: 2px solid #94a3b8; }
    td { border-bottom: 1px solid #e2e8f0; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    @media print { body { margin: 0; } }
  </style>
  <script>
    window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });
  </script>
</head>
<body>
  <div style="display: flex; justify-content: space-between; align-items: flex-start; border-bottom: 2px solid $accentHex; padding-bottom: 14px; margin-bottom: 16px;">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: cfg.logoHeightPx, respectReceiptToggle: true)}
      <div>
        <h1 style="margin: 0; font-size: 24px; color: $accentHex;">${_escape(settings.businessName.toUpperCase())}</h1>
        ${cfg.showStoreAddress ? '<div style="font-size: 13px; color: #475569;">${_escape(settings.branchName)} &bull; ${_escape(settings.address)}</div>' : ''}
        <div style="font-size: 13px; color: #475569;">${cfg.showStorePhone && settings.phone.isNotEmpty ? '${_escape(PosLocalization.tr('Contact', settings: settings))}: ${_escape(settings.phone)}' : ''}${cfg.showStorePhone && cfg.showStoreEmail && settings.phone.isNotEmpty && settings.email.isNotEmpty ? ' | ' : ''}${cfg.showStoreEmail && settings.email.isNotEmpty ? '${_escape(PosLocalization.tr('Email', settings: settings))}: ${_escape(settings.email)}' : ''}</div>
        ${cfg.showTaxNumber && settings.enableTax && settings.taxNumber.isNotEmpty ? '<div style="font-size: 12px; font-weight: bold;">${_escape(PosLocalization.tr('NTN / Tax ID', settings: settings))}: ${_escape(settings.taxNumber)}</div>' : ''}
      </div>
    </div>
    <div style="text-align: end;">
      <div style="font-size: 22px; font-weight: 900; color: $accentHex; letter-spacing: 1px;">${_escape(PosLocalization.tr(docHeading.toUpperCase(), settings: settings))}</div>
      <div style="font-size: 14px; font-weight: bold; color: #4f46e5; margin-top: 4px;">${_escape(PosLocalization.tr('REF', settings: settings))}: ${_escape(effectiveQuotation.invoiceNo)}</div>
      <div style="font-size: 12px; color: #64748b;">${_escape(PosLocalization.tr('DATE', settings: settings))}: ${_formatDateTime(effectiveQuotation.createdAt)}</div>
      <div style="font-size: 12px; color: #b91c1c; font-weight: bold; margin-top: 2px;">${_escape(PosLocalization.tr('VALIDITY', settings: settings))}: $validDays ${_escape(PosLocalization.tr('Days', settings: settings))}</div>
    </div>
  </div>

  <div class="box" style="background: #f8fafc;">
    <strong>${_escape(PosLocalization.tr('PROSPECTIVE CLIENT / PARTY DETAILS', settings: settings))}:</strong>
    <div style="font-size: 16px; font-weight: bold; color: #0f172a; margin-top: 4px;">${_escape(effectiveQuotation.customerName)}</div>
    <div style="font-size: 12px; color: #64748b;">${_escape(PosLocalization.tr('Quotation status: Formal Estimate', settings: settings))} &bull; ${_escape(PosLocalization.tr('Currency', settings: settings))}: ${_escape(settings.currencyCode)}</div>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width: 35px; text-align: center;">S#</th>
        <th>${_escape(PosLocalization.tr('Product Description & Specification', settings: settings))}</th>
        <th style="width: 70px; text-align: center;">${_escape(PosLocalization.tr('Quantity', settings: settings))}</th>
        <th style="width: 110px; text-align: end;">${_escape(PosLocalization.tr('Quoted Rate', settings: settings))}</th>
        <th style="width: 80px; text-align: end;">${_escape(PosLocalization.tr('Disc %', settings: settings))}</th>
        <th style="width: 120px; text-align: end;">${_escape(PosLocalization.tr('Total', settings: settings))} ($cur)</th>
      </tr>
    </thead>
    <tbody>
      $itemsHtml
    </tbody>
  </table>

  <div style="display: flex; justify-content: flex-end; margin-top: 16px;">
    <table style="width: 320px; font-size: 14px;">
      <tr>
        <td>${_escape(PosLocalization.tr('Subtotal', settings: settings))}:</td>
        <td class="text-right bold">${CurrencyFormatter.exact((effectiveQuotation.subtotal).toDouble(), currency: cur)}</td>
      </tr>
      ${effectiveQuotation.discount > 0 ? '<tr><td>${_escape(PosLocalization.tr('Discount', settings: settings))}:</td><td class="text-right bold" style="color:#dc2626;">-${CurrencyFormatter.exact((effectiveQuotation.discount).toDouble(), currency: cur)}</td></tr>' : ''}
      ${settings.enableTax && effectiveQuotation.taxAmount > 0 ? '<tr><td>${_escape(PosLocalization.tr('Estimated Taxes', settings: settings))}:</td><td class="text-right bold">+${CurrencyFormatter.exact((effectiveQuotation.taxAmount).toDouble(), currency: cur)}</td></tr>' : ''}
      <tr style="font-size: 16px; font-weight: 900; border-top: 2px solid #0f172a;">
        <td style="padding: 8px 0;">${_escape(PosLocalization.tr('NET QUOTED TOTAL', settings: settings))}:</td>
        <td class="text-right" style="padding: 8px 0; color: #4f46e5;">${CurrencyFormatter.exact((effectiveQuotation.totalAmount).toDouble(), currency: cur)}</td>
      </tr>
    </table>
  </div>

  <div style="margin-top: 24px; padding: 12px; border-left: 4px solid $accentHex; background: #f8fafc; font-size: 11px; color: #475569;">
    <strong>${_escape(PosLocalization.tr(docFooter, settings: settings))}</strong><br>
    ${_escape(PosLocalization.trParams('1. The prices quoted above are valid for {days} days from the date of issue.', {
              'days': validDays
            }, settings: settings))}<br>
    ${_escape(PosLocalization.tr('2. Delivery schedule and stock allocation will be finalized upon formal purchase order confirmation.', settings: settings))}<br>
    ${_escape(PosLocalization.tr('3. Payment terms as agreed upon invoice generation. This document constitutes a formal price estimate and is not a tax invoice.', settings: settings))}
  </div>

  ${cfg.showSignatureLine ? '''<div style="margin-top: 50px; display: flex; justify-content: space-between;">
    <div style="text-align: center; width: 220px; border-top: 1px solid #000; padding-top: 6px; font-size: 12px; font-weight: bold;">
      ${_escape(PosLocalization.tr('Client Acceptance & Stamp', settings: settings))}
    </div>
    <div style="text-align: center; width: 220px; border-top: 1px solid #000; padding-top: 6px; font-size: 12px; font-weight: bold;">
      ${_escape(PosLocalization.tr(cfg.signatureLabel, settings: settings))} (${_escape(settings.businessName)})
    </div>
  </div>''' : ''}
</body>
</html>
''';
  }

  // ================= 3. PRICE LIST / PRODUCT CATALOG =================
  static String generatePriceListHtml({
    required List<Product> products,
    required BusinessSettings settings,
    String? categoryFilter,
    String? paperSize,
    String? paperSizeOverride,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final rowsHtml = StringBuffer();

    for (int i = 0; i < products.length; i++) {
      final p = products[i];
      final inStock = p.stockQuantity > 0;
      rowsHtml.writeln('''
        <tr style="background: ${i % 2 == 0 ? '#ffffff' : '#fafafa'};">
          <td style="text-align:center; padding: 6px 4px;">${i + 1}</td>
          <td style="font-weight: bold; padding: 6px 8px; color: #000;">${_escape(p.name)}</td>
          <td style="padding: 6px 8px; color: #222;">${_escape(p.categoryName)}</td>
          <td style="padding: 6px 8px; font-family: monospace; color: #000;">${_escape(p.sku.isNotEmpty ? p.sku : p.barcode)}</td>
          <td style="text-align:center; padding: 6px 4px; color: #000;">${_escape(p.unit)}</td>
          <td style="text-align:right; padding: 6px 8px; font-weight: bold; color: #000;">${CurrencyFormatter.exact((p.purchasePrice).toDouble(), currency: cur)}</td>
          <td style="text-align:right; padding: 6px 8px; font-weight: 900; color: #000;">${CurrencyFormatter.exact((p.sellingPrice).toDouble(), currency: cur)}</td>
          <td style="text-align:center; padding: 6px 4px;">
            <span style="display:inline-block; padding: 2px 6px; border-radius: 3px; font-size: 10.5px; font-weight: bold; border: 1px solid #000; background: ${inStock ? '#ffffff' : '#f3f4f6'}; color: #000;">
              ${inStock ? '${p.stockQuantity.toStringAsFixed(0)} ${_escape(tr('in stock'))}' : _escape(tr('OUT OF STOCK'))}
            </span>
          </td>
        </tr>
      ''');
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Price List'))} - ${_escape(settings.businessName)}</title>
  <style>
    * { box-sizing: border-box; }
    @page { size: A4 portrait; margin: 10mm; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 12px; color: #000; background: #fff; margin: 0; padding: 0; }
    table { width: 100%; border-collapse: collapse; margin-top: 12px; border: 1px solid #000; }
    th { background: #f3f4f6; color: #000; padding: 7px 6px; text-align: start; font-size: 11px; font-weight: bold; border: 1px solid #000; }
    td { border: 1px solid #444; font-size: 11px; color: #000; }
    .text-right { text-align: right; }
    @media print { body { margin: 0; } }
  </style>
  <script>
    window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });
  </script>
</head>
<body>
  <div style="display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 2px solid #000; padding-bottom: 8px;">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 42)}
      <div>
        <h2 style="margin: 0; font-size: 20px; color: #000;">${_escape(settings.businessName.toUpperCase())}</h2>
        <div style="font-size: 11.5px; color: #222;">${_escape(settings.branchName)} &bull; ${_escape(tr('Official Product Rate Card & Price Catalog'))}</div>
      </div>
    </div>
    <div style="text-align: end; font-size: 11px; color: #000;">
      <div><strong>${_escape(tr('TOTAL ITEMS'))}:</strong> ${products.length}</div>
      ${categoryFilter != null ? '<div><strong>${_escape(tr('CATEGORY'))}:</strong> ${_escape(categoryFilter)}</div>' : ''}
      <div><strong>${_escape(tr('DATE'))}:</strong> ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}</div>
    </div>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width: 30px; text-align: center;">${_escape(tr('S#'))}</th>
        <th>${_escape(tr('Product Name'))}</th>
        <th style="width: 100px;">${_escape(tr('Category'))}</th>
        <th style="width: 110px;">${_escape(tr('Code / SKU'))}</th>
        <th style="width: 45px; text-align: center;">${_escape(tr('Unit'))}</th>
        <th style="width: 90px; text-align: right;">${_escape(tr('Cost Price'))}</th>
        <th style="width: 95px; text-align: right;">${_escape(tr('Retail Price'))}</th>
        <th style="width: 95px; text-align: center;">${_escape(tr('Availability'))}</th>
      </tr>
    </thead>
    <tbody>
      $rowsHtml
    </tbody>
  </table>

  <div style="margin-top: 20px; font-size: 10px; color: #333; text-align: center; border-top: 1px solid #000; padding-top: 8px;">
    ${_escape(tr('Prices and inventory stock are subject to commercial change without prior notice.'))} ${_escape(tr('Generated by Smart POS Enterprise System'))}
  </div>
</body>
</html>
''';
  }

  // ================= 3B. STOCK DEMAND & REORDER SHEET =================
  static String generateDemandReorderSheetHtml({
    required List<Product> products,
    required BusinessSettings settings,
    String? categoryFilter,
    Map<int, double>? demandQtyOverrides,
    Map<int, double?>? upcomingCostOverrides,
    String? supplierName,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final rowsHtml = StringBuffer();
    double totalEstimatedBudget = 0.0;
    double totalUnitsDemanded = 0.0;
    int quotedCount = 0;
    int displayedRows = 0;

    for (int i = 0; i < products.length; i++) {
      final p = products[i];
      final currentStock = p.stockQuantity;
      final alertQty = p.alertQuantity > 0 ? p.alertQuantity : 5.0;
      final double defaultDemand =
          ((alertQty * 2) - currentStock).clamp(1.0, 99999.0);
      final double reorderDemandQty = (p.id != null &&
              demandQtyOverrides != null &&
              demandQtyOverrides.containsKey(p.id))
          ? demandQtyOverrides[p.id]!
          : defaultDemand;
      if (reorderDemandQty <= 0) continue;

      final double? effectiveUnitCost = upcomingCostOverrides != null
          ? (p.id != null ? upcomingCostOverrides[p.id] : null)
          : p.purchasePrice;
      final bool hasAgreedCost =
          effectiveUnitCost != null && effectiveUnitCost > 0;
      final double estLineCost =
          hasAgreedCost ? reorderDemandQty * effectiveUnitCost : 0.0;
      if (hasAgreedCost) {
        totalEstimatedBudget += estLineCost;
        quotedCount++;
      }
      totalUnitsDemanded += reorderDemandQty;
      displayedRows++;

      final isOutOfStock = currentStock <= 0;
      final stockCellHtml = isOutOfStock
          ? '<span style="display:inline-block; font-size: 9.5px; font-weight: 900; border: 1.5px solid #000; background: #fff; color: #000; padding: 2px 5px; border-radius: 2px;">${_escape(tr('OUT OF STOCK'))}</span>'
          : '${currentStock == currentStock.roundToDouble() ? currentStock.toStringAsFixed(0) : currentStock.toStringAsFixed(2)} ${_escape(p.unit)}';

      final demandStr = reorderDemandQty == reorderDemandQty.roundToDouble()
          ? reorderDemandQty.toStringAsFixed(0)
          : reorderDemandQty.toStringAsFixed(2);
      final alertStr = alertQty == alertQty.roundToDouble()
          ? alertQty.toStringAsFixed(0)
          : alertQty.toStringAsFixed(2);

      final unitCostCell = hasAgreedCost
          ? CurrencyFormatter.exact(effectiveUnitCost.toDouble(), currency: cur)
          : '<span style="color:#444; font-weight:normal;">${_escape(tr('Supplier Quote'))}</span>';
      final estTotalCell = hasAgreedCost
          ? CurrencyFormatter.exact(estLineCost.toDouble(), currency: cur)
          : '<span style="color:#444; font-weight:normal;">${_escape(tr('TBD'))}</span>';

      rowsHtml.writeln('''
        <tr style="background: ${displayedRows.isOdd ? '#ffffff' : '#fafafa'};">
          <td style="text-align:center; padding: 6px 4px;">$displayedRows</td>
          <td style="font-weight: bold; padding: 6px 8px; color: #000;">
            ${_escape(p.name)}
            ${p.brandName.isNotEmpty ? '<br><small style="color: #333; font-weight: normal;">${_escape(tr('Brand'))}: ${_escape(p.brandName)}</small>' : ''}
          </td>
          <td style="padding: 6px 8px; font-family: monospace; color: #000;">${_escape(p.sku.isNotEmpty ? p.sku : p.barcode)}</td>
          <td style="padding: 6px 8px; color: #222;">${_escape(p.categoryName)}</td>
          <td style="text-align:center; padding: 6px 4px; font-weight: bold; color: #000;">$stockCellHtml</td>
          <td style="text-align:center; padding: 6px 4px; color: #000;">$alertStr</td>
          <td style="text-align:center; padding: 6px 4px; font-weight: 900; color: #000; background: #f3f4f6;">
            $demandStr ${_escape(p.unit)}
          </td>
          <td style="text-align:right; padding: 6px 8px; font-weight: bold; color: #000;">$unitCostCell</td>
          <td style="text-align:right; padding: 6px 8px; font-weight: 900; color: #000;">$estTotalCell</td>
        </tr>
      ''');
    }

    final budgetSummary = quotedCount == 0
        ? _escape(tr('Pending Supplier Quote'))
        : CurrencyFormatter.exact(totalEstimatedBudget.toDouble(),
            currency: cur);

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Stock Demand & Reorder Sheet'))} - ${_escape(settings.businessName)}</title>
  <style>
    * { box-sizing: border-box; }
    @page { size: A4 portrait; margin: 10mm; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11.5px; color: #000; background: #fff; margin: 0; padding: 0; }
    table { width: 100%; border-collapse: collapse; margin-top: 12px; border: 1px solid #000; }
    th { background: #f3f4f6; color: #000; padding: 7px 6px; text-align: start; font-size: 10.5px; font-weight: bold; border: 1px solid #000; }
    td { border: 1px solid #444; font-size: 11px; color: #000; }
    .text-right { text-align: right; }
    @media print { body { margin: 0; } }
  </style>
  <script>
    window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });
  </script>
</head>
<body>
  <div style="display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 2px solid #000; padding-bottom: 8px;">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 42)}
      <div>
        <h2 style="margin: 0; font-size: 19px; color: #000;">${_escape(settings.businessName.toUpperCase())}</h2>
        <div style="font-size: 11.5px; color: #222;">${_escape(settings.branchName)} &bull; ${_escape(tr('Official Inventory Reorder Demand Sheet'))}</div>
        ${(supplierName ?? '').trim().isNotEmpty ? '<div style="font-size: 11px; color: #000; margin-top: 2px;"><strong>${_escape(tr('SUPPLIER / VENDOR'))}:</strong> ${_escape(supplierName!.trim())}</div>' : ''}
      </div>
    </div>
    <div style="text-align: end; font-size: 11px; color: #000;">
      <div><strong>${_escape(tr('ITEMS TO REORDER'))}:</strong> $displayedRows</div>
      <div><strong>${_escape(tr('TOTAL DEMAND UNITS'))}:</strong> ${totalUnitsDemanded == totalUnitsDemanded.roundToDouble() ? totalUnitsDemanded.toStringAsFixed(0) : totalUnitsDemanded.toStringAsFixed(2)}</div>
      <div><strong>${_escape(tr('ESTIMATED BUDGET'))}:</strong> $budgetSummary</div>
      <div><strong>${_escape(tr('DATE'))}:</strong> ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}</div>
    </div>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width: 28px; text-align: center;">${_escape(tr('S#'))}</th>
        <th>${_escape(tr('Product Name & Specification'))}</th>
        <th style="width: 90px;">${_escape(tr('Code / SKU'))}</th>
        <th style="width: 85px;">${_escape(tr('Category'))}</th>
        <th style="width: 78px; text-align: center;">${_escape(tr('Current Stock'))}</th>
        <th style="width: 55px; text-align: center;">${_escape(tr('Min Alert'))}</th>
        <th style="width: 80px; text-align: center;">${_escape(tr('Demand Qty'))}</th>
        <th style="width: 85px; text-align: right;">${_escape(tr('Unit Cost'))}</th>
        <th style="width: 90px; text-align: right;">${_escape(tr('Est. Total'))}</th>
      </tr>
    </thead>
    <tbody>
      $rowsHtml
    </tbody>
    <tfoot>
      <tr style="background: #f3f4f6; font-weight: bold; border-top: 2px solid #000; border-bottom: 2px solid #000;">
        <td colspan="6" style="padding: 8px 6px; text-align: end; color: #000;">${_escape(tr('GRAND TOTALS'))}:</td>
        <td style="text-align: center; color: #000; font-weight: 900; padding: 8px 4px;">${totalUnitsDemanded == totalUnitsDemanded.roundToDouble() ? totalUnitsDemanded.toStringAsFixed(0) : totalUnitsDemanded.toStringAsFixed(2)} ${_escape(tr('Units'))}</td>
        <td></td>
        <td style="text-align: right; color: #000; font-weight: 900; padding: 8px 6px;">$budgetSummary</td>
      </tr>
    </tfoot>
  </table>

  <div style="margin-top: 28px; display: flex; justify-content: space-between; font-size: 11px; color: #000;">
    <div>
      <div>${_escape(tr('Prepared By (Store Manager)'))}: _______________________</div>
      <div style="color: #333; font-size: 10px; margin-top: 2px;">${_escape(tr('Sign & Stamp'))}</div>
    </div>
    <div style="text-align: end;">
      <div>${_escape(tr('Approved By (Owner / Procurement)'))}: _______________________</div>
      <div style="color: #333; font-size: 10px; margin-top: 2px;">${_escape(tr('Purchase Order Approval'))}</div>
    </div>
  </div>

  <div style="margin-top: 22px; font-size: 9.5px; color: #333; text-align: center; border-top: 1px solid #000; padding-top: 8px;">
    ${_escape(tr('Official Purchase Requisition'))} &bull; ${_escape(tr('Generated by Smart POS Enterprise System'))}
  </div>
</body>
</html>
''';
  }

  // ================= 4. DEFAULTERS / DUES RECOVERY SHEET =================
  static String generateDefaultersListHtml({
    required List<Contact> defaulters,
    required BusinessSettings settings,
    String? paperSize,
    String? paperSizeOverride,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final rowsHtml = StringBuffer();
    double grandTotalDues = 0.0;

    for (int i = 0; i < defaulters.length; i++) {
      final c = defaulters[i];
      final due = c.balance > 0 ? c.balance : 0.0;
      grandTotalDues += due;
      rowsHtml.writeln('''
        <tr style="background: ${i % 2 == 0 ? '#ffffff' : '#fafafa'};">
          <td style="text-align:center; padding: 8px 4px;">${i + 1}</td>
          <td style="font-weight: bold; padding: 8px; color: #000;">
            ${_escape(c.name)}
            ${c.businessName != null && c.businessName!.isNotEmpty ? '<br><span style="font-size: 10px; color: #333;">${_escape(tr('Shop'))}: ${_escape(c.businessName!)}</span>' : ''}
          </td>
          <td style="padding: 8px; font-family: monospace; color: #000;">${_escape(c.phone.isNotEmpty ? c.phone : '-')}</td>
          <td style="padding: 8px; font-size: 11px; color: #222;">${_escape(c.address.isNotEmpty ? c.address : '-')}</td>
          <td style="text-align:right; padding: 8px; color: #000;">${CurrencyFormatter.exact((c.creditLimit).toDouble(), currency: cur)}</td>
          <td style="text-align:right; padding: 8px; font-weight: 900; color: #000; font-size: 12.5px;">${CurrencyFormatter.exact((due).toDouble(), currency: cur)}</td>
          <td style="width: 140px; padding: 4px;"></td>
        </tr>
      ''');
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Defaulters Recovery Sheet'))} - ${_escape(settings.businessName)}</title>
  <style>
    * { box-sizing: border-box; }
    @page { size: A4 landscape; margin: 10mm; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 12px; color: #000; background: #fff; margin: 0; padding: 0; }
    table { width: 100%; border-collapse: collapse; margin-top: 12px; border: 1px solid #000; }
    th { background: #f3f4f6; color: #000; padding: 8px 6px; text-align: start; font-size: 11px; font-weight: bold; border: 1px solid #000; }
    td { border: 1px solid #444; color: #000; }
    .text-right { text-align: right; }
    @media print { body { margin: 0; } }
  </style>
  <script>
    window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });
  </script>
</head>
<body>
  <div style="display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 2px solid #000; padding-bottom: 8px;">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 42)}
      <div>
        <h2 style="margin: 0; font-size: 20px; color: #000;">${_escape(settings.businessName.toUpperCase())}</h2>
        <div style="font-size: 13px; font-weight: bold; color: #000;">${_escape(tr('CREDIT DEFAULTERS & OUTSTANDING RECEIVABLES RECOVERY SHEET'))}</div>
        <div style="font-size: 11px; color: #222;">${_escape(tr('Branch'))}: ${_escape(settings.branchName)} &bull; ${_escape(tr('Contact'))}: ${_escape(settings.phone)}</div>
      </div>
    </div>
    <div style="text-align: end; color: #000;">
      <div style="font-size: 14px; font-weight: 900;">${_escape(tr('TOTAL OVERDUE'))}: ${CurrencyFormatter.exact((grandTotalDues).toDouble(), currency: cur)}</div>
      <div style="font-size: 12px; font-weight: bold;">${_escape(tr('TOTAL DEFAULTERS'))}: ${defaulters.length} ${_escape(tr('Accounts'))}</div>
      <div style="font-size: 11px; color: #222;">${_escape(tr('GENERATED'))}: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}</div>
    </div>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width: 30px; text-align: center;">${_escape(tr('S#'))}</th>
        <th style="width: 200px;">${_escape(tr('Customer / Business Name'))}</th>
        <th style="width: 130px;">${_escape(tr('Phone Number'))}</th>
        <th>${_escape(tr('Address / Location'))}</th>
        <th style="width: 100px; text-align: right;">${_escape(tr('Credit Limit'))}</th>
        <th style="width: 120px; text-align: right;">${_escape(tr('Overdue Due'))}</th>
        <th style="width: 140px; text-align: center;">${_escape(tr('Recovery Agent Notes / Sign'))}</th>
      </tr>
    </thead>
    <tbody>
      $rowsHtml
    </tbody>
  </table>

  <div style="margin-top: 30px; display: flex; justify-content: space-between; font-size: 12px; font-weight: bold;">
    <div>${_escape(tr('Recovery Officer Signature'))}: _______________________</div>
    <div>${_escape(tr('Accounts Manager Verification'))}: _______________________</div>
  </div>
</body>
</html>
''';
  }

  // ================= 5. EXECUTIVE BUSINESS REPORT =================
  static String generateReportHtml({
    String? title,
    required Map<String, dynamic> reportData,
    required BusinessSettings settings,
    String dateRange = '',
    String? period,
    String? paperSize,
    String? paperSizeOverride,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final effectiveTitle = tr(title ?? 'Executive Financial & Business Report');
    final effectiveDateRange =
        dateRange.isNotEmpty ? dateRange : (period ?? '');
    final cur = settings.currencySymbol;
    final totalSales = (reportData['totalSales'] as num?)?.toDouble() ?? 0.0;
    final netSales = (reportData['netSales'] as num?)?.toDouble() ?? totalSales;
    final totalPurchases =
        (reportData['totalPurchases'] as num?)?.toDouble() ?? 0.0;
    final totalExpenses =
        (reportData['totalExpenses'] as num?)?.toDouble() ?? 0.0;
    final grossProfit = (reportData['grossProfit'] as num?)?.toDouble() ?? 0.0;
    final netProfit = (reportData['netProfit'] as num?)?.toDouble() ?? 0.0;
    final totalReceivable =
        (reportData['totalReceivable'] as num?)?.toDouble() ?? 0.0;
    final totalPayable =
        (reportData['totalPayable'] as num?)?.toDouble() ?? 0.0;
    final totalStockCost =
        (reportData['totalStockCost'] as num?)?.toDouble() ?? 0.0;

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(effectiveTitle)} - ${_escape(settings.businessName)}</title>
  <style>
    * { box-sizing: border-box; }
    @page { size: A4 portrait; margin: 12mm; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 12.5px; color: #000; background: #fff; margin: 0; padding: 0; line-height: 1.4; }
    .grid { display: flex; flex-wrap: wrap; gap: 10px; margin: 14px 0; }
    .card { flex: 1; min-width: 140px; background: #fff; border: 1px solid #000; border-radius: 4px; padding: 10px; }
    .card-title { font-size: 10px; font-weight: bold; color: #222; text-transform: uppercase; }
    .card-val { font-size: 17px; font-weight: 900; margin-top: 4px; color: #000 !important; }
    table { width: 100%; border-collapse: collapse; margin-top: 12px; border: 1px solid #000; }
    th { background: #f3f4f6; color: #000; padding: 8px; text-align: start; font-size: 11px; font-weight: bold; border: 1px solid #000; }
    td { padding: 7px 8px; border: 1px solid #444; color: #000; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    @media print { body { margin: 0; } }
  </style>
  <script>
    window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });
  </script>
</head>
<body>
  <div style="border-bottom: 2px solid #000; padding-bottom: 10px; display: flex; justify-content: space-between; align-items: flex-end;">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 44)}
      <div>
        <h2 style="margin: 0; font-size: 21px; color: #000;">${_escape(settings.businessName.toUpperCase())}</h2>
        <div style="font-size: 14px; font-weight: 900; color: #000; margin-top: 2px;">${_escape(effectiveTitle)}</div>
        <div style="font-size: 11px; color: #222;">${_escape(settings.branchName)} &bull; ${_escape(tr('Date Period'))}: ${_escape(effectiveDateRange.isNotEmpty ? effectiveDateRange : tr('All-Time Analytics'))}</div>
      </div>
    </div>
    <div style="text-align: end; font-size: 11px; color: #222;">
      <div>${_escape(tr('Generated'))}: ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}</div>
      <div>${_escape(tr('Software'))}: Smart POS Enterprise ERP</div>
    </div>
  </div>

  <div class="grid">
    <div class="card">
      <div class="card-title">${_escape(tr('Net Sales Revenue'))}</div>
      <div class="card-val" style="color: #059669;">${CurrencyFormatter.exact((netSales).toDouble(), currency: cur)}</div>
    </div>
    <div class="card">
      <div class="card-title">${_escape(tr('Total Purchases (Stock)'))}</div>
      <div class="card-val" style="color: #0284c7;">${CurrencyFormatter.exact((totalPurchases).toDouble(), currency: cur)}</div>
    </div>
    <div class="card">
      <div class="card-title">${_escape(tr('Operating Expenses'))}</div>
      <div class="card-val" style="color: #dc2626;">${CurrencyFormatter.exact((totalExpenses).toDouble(), currency: cur)}</div>
    </div>
    <div class="card">
      <div class="card-title">${_escape(tr('Net Profit Margin'))}</div>
      <div class="card-val" style="color: ${netProfit >= 0 ? '#10b981' : '#ef4444'};">${CurrencyFormatter.exact((netProfit).toDouble(), currency: cur)}</div>
    </div>
  </div>

  <h3 style="margin: 18px 0 6px 0; font-size: 14px; border-bottom: 1px solid #cbd5e1; padding-bottom: 4px;">${_escape(tr('Executive Financial Statement'))}</h3>
  <table>
    <thead>
      <tr>
        <th>${_escape(tr('Accounting Line Item'))}</th>
        <th style="width: 150px; text-align: right;">${_escape(tr('Amount'))} ($cur)</th>
        <th style="width: 250px;">${_escape(tr('Commercial Impact'))}</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td class="bold">${_escape(tr('Gross Sales Invoices'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((totalSales).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Customer orders dispatched'))}</td>
      </tr>
      <tr>
        <td class="bold">${_escape(tr('Cost of Goods Sold (COGS)'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((((reportData['totalCogs'] as num?)?.toDouble() ?? (totalSales - grossProfit))).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Acquisition cost of sold inventory'))}</td>
      </tr>
      <tr style="background:#f3f4f6;">
        <td class="bold">${_escape(tr('Gross Profit'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((grossProfit).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Gross Trading Margin'))}</td>
      </tr>
      <tr>
        <td class="bold">${_escape(tr('Operating Overhead Expenses'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((totalExpenses).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Rent, salaries, bills & transport'))}</td>
      </tr>
      <tr style="background:#f3f4f6; font-size: 13px; border-top: 2px solid #000; border-bottom: 2px solid #000;">
        <td class="bold">${_escape(tr('NET BUSINESS PROFIT'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((netProfit).toDouble(), currency: cur)}</td>
        <td class="bold">${_escape(tr('Net Retained Earnings'))}</td>
      </tr>
      <tr>
        <td class="bold">${_escape(tr('Inventory Asset Valuation'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((totalStockCost).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Current asset value in warehouse'))}</td>
      </tr>
      <tr>
        <td class="bold">${_escape(tr('Customer Dues (Receivables / Khata)'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((totalReceivable).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Outstanding receivables to be collected'))}</td>
      </tr>
      <tr>
        <td class="bold">${_escape(tr('Supplier Dues (Payables)'))}</td>
        <td class="text-right bold">${CurrencyFormatter.exact((totalPayable).toDouble(), currency: cur)}</td>
        <td>${_escape(tr('Vendor liabilities payable'))}</td>
      </tr>
    </tbody>
  </table>

  <div style="margin-top: 40px; display: flex; justify-content: space-between; font-size: 11.5px; border-top: 1px solid #cbd5e1; padding-top: 10px;">
    <div>${_escape(tr('Report compiled for'))}: ${_escape(settings.businessName)}</div>
    <div>${_escape(tr('Certified by'))}: ${_escape(tr('Commercial Operations'))}</div>
  </div>
</body>
</html>
''';
  }

  /// Converts numeric amounts into written words using NumberToWordsService
  static String numberToWords(
    double amount, {
    String language = 'en',
    String? currencySymbol,
    String? currencyCode,
  }) {
    return NumberToWordsService.convert(
      amount,
      language: language,
      currencySymbol: currencySymbol,
      currencyCode: currencyCode,
    );
  }

  /// Full 9-Column Boxed A4 Agency Invoice (Pixel-perfect match with Preview dialog)
  static String generateA4AgencyInvoiceHtml({
    required Sale sale,
    required BusinessSettings settings,
    double? customerPreviousBalance,
    String? customerAddress,
  }) {
    final cur = settings.currencySymbol;
    final cfg = settings.printConfig;
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final accentHex = cfg.accentColorHex;
    final docHeading = cfg.headingFor(PrintableDocType.sale, settings);
    final docFooter = cfg.footerFor(PrintableDocType.sale, settings);
    final activePaper =
        cfg.paperSizeFor(PrintableDocType.sale, settings).toLowerCase();
    final pageSpec = activePaper == 'a5' ? 'A5 portrait' : 'A4 portrait';
    final items = sale.items ?? [];
    final itemsHtml = StringBuffer();
    final showBatch = settings.showBatchOnInvoice;
    final showExpiry = settings.showExpiryOnInvoice;
    final showSku = settings.showSkuOnInvoice;
    final showWarranty = settings.showWarrantyOnInvoice;
    final showWords = settings.showTotalInWords;

    for (var it in items) {
      final packVal = it.unitPrice * it.quantity;
      final discVal = it.resolvedDiscountAmount;
      final qStr = it.quantity == it.quantity.toInt()
          ? it.quantity.toInt().toString()
          : it.quantity.toStringAsFixed(2);
      final uLabel = it.unitName != null && it.unitName!.isNotEmpty
          ? ' ${it.unitName}'
          : '';

      String itemDesc = _escape(it.productName);
      if (showSku && it.sku.isNotEmpty) {
        itemDesc +=
            '<br><small style="color: #64748b; font-size: 9.5px;">SKU: ${_escape(it.sku)}</small>';
      }

      final batchText = (it.batchNumber != null && it.batchNumber!.isNotEmpty)
          ? _escape(it.batchNumber!)
          : '-';
      final expText = (it.expiryDate != null && it.expiryDate!.isNotEmpty)
          ? _escape(it.expiryDate!)
          : '-';

      itemsHtml.writeln('''
        <tr>
          <td style="border: 1px solid #000; padding: 4px 6px; font-weight: bold; text-align: start;">$itemDesc</td>
          ${showBatch ? '<td style="border: 1px solid #000; padding: 4px; text-align: center;">$batchText</td>' : ''}
          ${showExpiry ? '<td style="border: 1px solid #000; padding: 4px; text-align: center; color: #d97706; font-weight: bold;">$expText</td>' : ''}
          <td style="border: 1px solid #000; padding: 4px; text-align: center;">$qStr$uLabel</td>
          <td style="border: 1px solid #000; padding: 4px; text-align: center; color: #059669; font-weight: bold;">${it.bonusQuantity > 0 ? it.bonusQuantity.toInt() : 0}</td>
          <td style="border: 1px solid #000; padding: 4px; text-align: end;">${it.unitPrice.toStringAsFixed(2)}</td>
          <td style="border: 1px solid #000; padding: 4px; text-align: end;">${packVal.toStringAsFixed(2)}</td>
          <td style="border: 1px solid #000; padding: 4px; text-align: end;">${discVal > 0 ? discVal.toStringAsFixed(2) : '0.00'}</td>
          <td style="border: 1px solid #000; padding: 4px; text-align: end; font-weight: bold;">${it.subtotal.toStringAsFixed(2)}</td>
        </tr>
      ''');
    }

    final dateStr = sale.createdAt.split(RegExp(r'[T ]')).first;
    final timeStr = sale.createdAt.contains(' ')
        ? sale.createdAt.split(' ').last
        : (sale.createdAt.contains('T')
            ? sale.createdAt.split('T').last.split('.').first
            : '-');
    final isWalkIn = sale.customerName.toLowerCase().contains('walk-in') ||
        sale.customerName.toLowerCase().contains('walk in') ||
        sale.customerName.toLowerCase() == 'cash customer' ||
        sale.customerName.toLowerCase().contains('walkin');

    final prevBal = customerPreviousBalance ?? 0.0;
    final currentBill = sale.totalAmount;
    final paidToday = sale.paidAmount;
    final netClosing = prevBal + currentBill - paidToday;

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Invoice - ${_escape(sale.invoiceNo)}</title>
  <style>
    * {
      box-sizing: border-box;
    }
    @page {
      size: $pageSpec;
      margin: ${cfg.marginMm.clamp(4.0, 18.0).toStringAsFixed(1)}mm;
    }
    body {
      font-family: $cssFont;
      margin: 0;
      padding: 0;
      color: #000;
      background: #fff;
      font-size: ${(cfg.baseFontSize + 1.0).clamp(9.0, 14.0).toStringAsFixed(1)}px;
      line-height: 1.3;
    }
    .a4-container {
      width: 100%;
      max-width: 780px;
      margin: 0 auto;
    }
    .text-center { text-align: center; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    .biz-header {
      text-align: center;
      margin-bottom: 8px;
    }
    .biz-title {
      font-size: 22px;
      font-weight: 900;
      letter-spacing: 0.5px;
      margin: 0;
      text-transform: uppercase;
      color: #0f172a;
    }
    .biz-sub {
      font-size: 11px;
      font-weight: bold;
      color: #334155;
      margin-top: 2px;
    }
    .biz-meta {
      font-size: 11px;
      color: #64748b;
    }
    .biz-cell {
      font-size: 11px;
      font-weight: 600;
      color: #334155;
    }
    .meta-box {
      border: 1.2px solid #000;
      padding: 8px 10px;
      margin: 10px 0;
      display: flex;
      justify-content: space-between;
    }
    .meta-col {
      width: 48%;
    }
    .meta-row {
      display: flex;
      margin-bottom: 3px;
      font-size: 11px;
    }
    .meta-label {
      width: 100px;
      font-weight: bold;
      color: #000;
    }
    .meta-val {
      flex: 1;
      color: #000;
    }
    table.a4-table {
      width: 100%;
      border-collapse: collapse;
      border: 1px solid #000;
      font-size: 11px;
    }
    table.a4-table th {
      border: 1px solid #000;
      background-color: #f1f5f9;
      padding: 5px 3px;
      font-weight: bold;
      font-size: 10.5px;
      text-align: center;
    }
    .subtotals-bar {
      border-left: 1px solid #000;
      border-right: 1px solid #000;
      border-bottom: 1px solid #000;
      padding: 6px 10px;
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-weight: bold;
      font-size: 11px;
    }
    .words-bar {
      display: flex;
      justify-content: space-between;
      font-size: 11px;
      margin: 8px 0;
    }
    .ledger-box {
      border: 1px solid #000;
      background-color: #f8fafc;
      padding: 6px 10px;
      margin: 8px 0;
      display: flex;
      justify-content: space-between;
      align-items: center;
    }
    .ledger-item {
      display: flex;
      flex-direction: column;
    }
    .ledger-label {
      font-size: 9.5px;
      font-weight: bold;
      color: #475569;
    }
    .ledger-val {
      font-size: 12px;
      font-weight: 900;
      color: #0f172a;
    }
    .ledger-val.highlight {
      color: #dc2626;
    }
    .warranty-box {
      border: 1px solid #cbd5e1;
      background-color: #f8fafc;
      padding: 6px 8px;
      margin: 8px 0;
      font-size: 9px;
      color: #475569;
      line-height: 1.35;
      border-radius: 4px;
    }
    .footer-bar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-top: 14px;
      font-size: 11px;
      font-weight: 600;
    }
    .urdu-notice {
      color: #b91c1c;
      font-weight: bold;
      font-size: 12px;
      direction: rtl;
    }
    @media print {
      body { margin: 0; }
      .no-print { display: none !important; }
    }
  </style>
  <script>
    window.addEventListener('load', function() {
      setTimeout(function() { window.print(); }, 250);
    });
  </script>
</head>
<body>
  <div class="a4-container">
    <!-- Header -->
    <div class="biz-header" style="text-align: ${cfg.headerAlignment};">
      ${_htmlLogoTag(settings, size: cfg.logoHeightPx, centered: cfg.headerAlignment == 'center', respectReceiptToggle: true)}
      <div class="biz-title" style="color: $accentHex;">${_escape(settings.businessName.toUpperCase())}</div>
      <div class="biz-sub" style="color: $accentHex;">${_escape(PosLocalization.tr(docHeading.toUpperCase(), settings: settings))} &bull; ${_escape(settings.branchName.toUpperCase())}</div>
      ${cfg.showStoreAddress ? '<div class="biz-meta">${_escape(settings.address)}</div>' : ''}
      ${cfg.showStorePhone && settings.phone.isNotEmpty ? '<div class="biz-cell">${_escape(PosLocalization.tr('CELL NO', settings: settings))}: ${_escape(settings.phone)}${cfg.showTaxNumber && settings.isTaxEnabled && settings.showTaxBreakdownOnReceipt && settings.taxNumber.isNotEmpty ? ' &bull; NTN/GST: ${_escape(settings.taxNumber)}' : ''}</div>' : ''}
    </div>

    <!-- Boxed Party and Invoice Info -->
    <div class="meta-box">
      <div class="meta-col">
        <div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('INVOICE NO', settings: settings))}:</span><span class="meta-val">${_escape(sale.invoiceNo)}</span></div>
        <div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('PARTY CODE', settings: settings))}:</span><span class="meta-val">${sale.customerId ?? 1}</span></div>
        <div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('PARTY NAME', settings: settings))}:</span><span class="meta-val bold">${_escape(sale.customerName.trim().toLowerCase() == 'walk-in customer' ? PosLocalization.tr('Walk-in Customer', settings: settings) : sale.customerName)}</span></div>
        ${cfg.showRepresentativeName && sale.representativeName.trim().isNotEmpty ? '<div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('HANDOVER / REP', settings: settings))}:</span><span class="meta-val bold">${_escape(sale.representativeName.trim())}</span></div>' : ''}
        ${cfg.showPartyAddress ? '<div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('ADDRESS', settings: settings))}:</span><span class="meta-val">${_escape((customerAddress != null && customerAddress.trim().isNotEmpty) ? customerAddress.trim() : (isWalkIn ? PosLocalization.tr('Walk-in Counter', settings: settings) : '-'))}</span></div>' : ''}
      </div>
      <div class="meta-col">
        <div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('DATE', settings: settings))}:</span><span class="meta-val">${_escape(dateStr)}</span></div>
        <div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('CASHIER / S.MAN', settings: settings))}:</span><span class="meta-val bold">${_escape((sale.userName ?? '').trim().toLowerCase() == 'cashier' ? PosLocalization.tr('Cashier', settings: settings) : (sale.userName ?? PosLocalization.tr('Admin Counter', settings: settings)))}</span></div>
        <div class="meta-row"><span class="meta-label">${_escape(PosLocalization.tr('TIME', settings: settings))}:</span><span class="meta-val">${_escape(timeStr)}</span></div>
      </div>
    </div>

    <!-- Products Table -->
    <table class="a4-table">
      <thead>
        <tr>
          <th style="text-align: start; padding-inline-start: 6px;">${_escape(PosLocalization.tr('DESCRIPTION', settings: settings))}</th>
          ${showBatch ? '<th style="width: 10%;">${_escape(PosLocalization.tr('BATCH', settings: settings))}</th>' : ''}
          ${showExpiry ? '<th style="width: 11%;">${_escape(PosLocalization.tr('EXP-DATE', settings: settings))}</th>' : ''}
          <th style="width: 7%;">${_escape(PosLocalization.tr('QTY', settings: settings))}</th>
          <th style="width: 7%;">${_escape(PosLocalization.tr('BONUS', settings: settings))}</th>
          <th style="width: 10%; text-align: end;">${_escape(PosLocalization.tr((settings.isTaxEnabled && settings.showTaxBreakdownOnReceipt) ? 'RATE+GST' : 'RATE', settings: settings))}</th>
          <th style="width: 10%; text-align: end;">${_escape(PosLocalization.tr('PACK VALUE', settings: settings))}</th>
          <th style="width: 8%; text-align: end;">${_escape(PosLocalization.tr('PACK DISC', settings: settings))}</th>
          <th style="width: 10%; text-align: end; padding-inline-end: 6px;">${_escape(PosLocalization.tr('NET TOTAL', settings: settings))}</th>
        </tr>
      </thead>
      <tbody>
        $itemsHtml
      </tbody>
    </table>

    <!-- Subtotals Row -->
    <div class="subtotals-bar">
      <div>
        ${(settings.enableTax && ((settings.isTaxEnabled && settings.showTaxBreakdownOnReceipt) || sale.taxAmount > 0)) ? (sale.taxAmount > 0 ? (sale.taxBreakdownMap.isNotEmpty ? '${_escape(PosLocalization.tr('Tax Breakdown', settings: settings))}: ${sale.taxBreakdownMap.entries.map((e) => '${_escape(e.key)} (${CurrencyFormatter.exact((e.value).toDouble(), currency: cur)})').join(' + ')} = <b>${CurrencyFormatter.exact((sale.taxAmount).toDouble(), currency: cur)}</b>' : '${_escape(PosLocalization.tr('Tax', settings: settings))}${sale.taxRate > 0 ? ' (${sale.taxRate.toStringAsFixed(sale.taxRate == sale.taxRate.roundToDouble() ? 0 : 2)}%)' : ''}: <b>${CurrencyFormatter.exact((sale.taxAmount).toDouble(), currency: cur)}</b>') : _escape(PosLocalization.tr('Tax: Exempt (0.00%)', settings: settings))) : ''}${sale.discount > 0 ? ' &nbsp;|&nbsp; ${_escape(PosLocalization.tr('Discount', settings: settings))}: -${CurrencyFormatter.exact((sale.discount).toDouble(), currency: cur)}' : ''}${sale.shipping > 0 ? ' &nbsp;|&nbsp; ${_escape(PosLocalization.tr('Shipping', settings: settings))}: +${CurrencyFormatter.exact((sale.shipping).toDouble(), currency: cur)}' : ''}
      </div>
      <div>
        ${_escape(PosLocalization.tr('TOTAL', settings: settings))}: &nbsp;<span style="font-size: 13px; font-weight: 900; direction: ltr; display: inline-block;">${CurrencyFormatter.exact((sale.totalAmount).toDouble(), currency: cur)}</span>
      </div>
    </div>

    <!-- Numbers of Products & Amount in Words -->
    <div class="words-bar">
      <div class="bold">${_escape(PosLocalization.trParams('Numbers of Products:  {count}', {
              'count': '${items.length}'
            }, settings: settings))}</div>
      ${showWords ? '<div>${_escape(PosLocalization.trParams('Amount in Words: {words}', {
              'words': numberToWords(sale.totalAmount,
                  language: settings.activePrimaryLanguage,
                  currencySymbol: settings.currencySymbol,
                  currencyCode: settings.currencyCode)
            }, settings: settings))}${settings.hasEffectiveSecondaryLanguage ? '<br><span style="font-size: 8.5px; font-weight: 600;">(${numberToWords(sale.totalAmount, language: settings.secondaryLanguage, currencySymbol: settings.currencySymbol, currencyCode: settings.currencyCode)})</span>' : ''}</div>' : ''}
    </div>

    ${(!isWalkIn && settings.showCustomerBalanceOnReceipt) ? '''
    <!-- Customer Khata Ledger Summary -->
    <div class="ledger-box">
      <div class="ledger-item">
        <span class="ledger-label">${_localizedLedgerLabel('prev_balance', enableSecondary: settings.hasEffectiveSecondaryLanguage, secondaryLanguage: settings.secondaryLanguage, primaryLanguage: settings.activePrimaryLanguage)}</span>
        <span class="ledger-val">${CurrencyFormatter.exact((prevBal).toDouble(), currency: cur)}</span>
      </div>
      <div class="ledger-item">
        <span class="ledger-label">${_localizedLedgerLabel('current_invoice', enableSecondary: settings.hasEffectiveSecondaryLanguage, secondaryLanguage: settings.secondaryLanguage, primaryLanguage: settings.activePrimaryLanguage)}</span>
        <span class="ledger-val">${CurrencyFormatter.exact((currentBill).toDouble(), currency: cur)}</span>
      </div>
      <div class="ledger-item">
        <span class="ledger-label">${_localizedLedgerLabel('received_today', enableSecondary: settings.hasEffectiveSecondaryLanguage, secondaryLanguage: settings.secondaryLanguage, primaryLanguage: settings.activePrimaryLanguage)}</span>
        <span class="ledger-val">${CurrencyFormatter.exact((paidToday).toDouble(), currency: cur)}</span>
      </div>
      <div class="ledger-item">
        <span class="ledger-label">${_localizedLedgerLabel('net_closing', enableSecondary: settings.hasEffectiveSecondaryLanguage, secondaryLanguage: settings.secondaryLanguage, primaryLanguage: settings.activePrimaryLanguage)}</span>
        <span class="ledger-val highlight">${CurrencyFormatter.exact((netClosing).toDouble(), currency: cur)}</span>
      </div>
    </div>
    ''' : ''}

    <!-- Warranty Section -->
    ${showWarranty ? (settings.isPharmacy ? '''
    <div class="warranty-box">
      <strong>WARRANTY :-</strong><br>
      FORM 2A (SEE RULES 19 &amp; 30). WARRANTY UNDER SECTION 23(i) OF DRUG ACT, 1976.<br>
      I am being a resident of Pakistan carrying on business at ${_escape(settings.address.split(',').first)}. Do hereby give this warranty that the drug contained in this invoice, described as sold by us do not contravene in any way the provision of section 23 of the Drug Act, 1976.<br>
      <em>Note: This Warranty does not apply to Unani, Homeopathic, Bio Chemic, System of Medicine, Herbal and General Item.</em>
    </div>
    ''' : '''
    <div class="warranty-box">
      <strong>${_escape(PosLocalization.tr('TERMS & CONDITIONS :-', settings: settings))}</strong><br>
      ${_escape(PosLocalization.tr('1. Goods once sold can be exchanged within 7 days upon presentation of original bill.', settings: settings))}<br>
      ${_escape(PosLocalization.tr('2. Altered, damaged, or clearance items are non-refundable.', settings: settings))}
    </div>
    ''') : ''}

    <!-- Signatures and Notice -->
    <div class="footer-bar">
      ${cfg.showSignatureLine ? '<div>${_escape(PosLocalization.tr(cfg.signatureLabel, settings: settings))} _______________________</div>' : '<div></div>'}
      <div class="urdu-notice" style="direction: ${PosLocalization.isRtl(settings.activePrimaryLanguage) ? 'rtl' : 'ltr'}; font-size: 9.5px; font-weight: 600; color: $accentHex;">${_escape(PosLocalization.tr(docFooter, settings: settings))}</div>
    </div>
  </div>
</body>
</html>
    ''';
  }

  /// Generates Official A4 Account Ledger Statement for Customers and Suppliers
  static String generateOfficialLedgerHtml({
    required BusinessSettings settings,
    required Contact contact,
    required String contactType,
    required double openingBalance,
    required double totalDebit,
    required double totalCredit,
    required double closingBalance,
    required List<LedgerEntry> entries,
    required String periodText,
  }) {
    final cur = settings.currencySymbol;
    final cfg = settings.printConfig;
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final accentHex = cfg.accentColorHex;
    final docFooter = cfg.footerFor(PrintableDocType.ledger, settings);
    final isCustomer = contactType.toLowerCase() == 'customer';
    final nowFormatted =
        DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now());
    final enSec =
        cfg.showBilingualOnPrint && settings.hasEffectiveSecondaryLanguage;
    final secL = settings.secondaryLanguage;
    final primL = settings.activePrimaryLanguage;

    final String statusText;
    if (primL == 'ur') {
      statusText = closingBalance > 0
          ? (isCustomer ? 'واجب الادا (گاہک ذمہ)' : 'واجب الادا (سپلائر ذمہ)')
          : (closingBalance < 0 ? 'پیشگی جمع (ایڈوانس)' : 'کھاتہ بے باق');
    } else if (primL == 'fa') {
      statusText = closingBalance > 0
          ? (isCustomer
              ? 'بدهکار (مشتری بدهکار است)'
              : 'بستانکار (طلبکار از شما)')
          : (closingBalance < 0 ? 'پیش‌پرداخت (بستانکار)' : 'تسویه‌شده');
    } else if (primL == 'ar') {
      statusText = closingBalance > 0
          ? (isCustomer
              ? 'مستحق القبض (العميل مدين)'
              : 'مستحق الدفع (المورد دائن)')
          : (closingBalance < 0 ? 'رصيد مقدم (دائن)' : 'حساب متوازن');
    } else {
      statusText = closingBalance > 0
          ? (isCustomer
              ? (enSec
                  ? 'Net Receivable / واجب الادا (Customer Owes)'
                  : 'Net Receivable (Customer Owes)')
              : (enSec
                  ? 'Net Payable / واجب الادا (You Owe Supplier)'
                  : 'Net Payable (You Owe Supplier)'))
          : (closingBalance < 0
              ? (enSec ? 'Advance Balance / پیشگی جمع' : 'Advance Balance')
              : (enSec
                  ? 'Balanced / Cleared (کھاتہ بے باق)'
                  : 'Balanced / Cleared'));
    }

    final statusColor = closingBalance > 0
        ? '#dc2626'
        : (closingBalance < 0 ? '#059669' : '#0f172a');

    final rowsHtml = StringBuffer();
    for (int i = 0; i < entries.length; i++) {
      final e = entries[i];
      final isDebit = e.debit > 0;
      final isCredit = e.credit > 0;
      final dateClean = e.date.length > 16 ? e.date.substring(0, 16) : e.date;
      final balType = e.runningBalance > 0
          ? (isCustomer
              ? (enSec ? "Dr (واجب)" : "Dr")
              : (enSec ? "Cr (واجب)" : "Cr"))
          : (e.runningBalance < 0 ? (enSec ? "Adv (جمع)" : "Adv") : "Nil");
      final balColor = e.runningBalance > 0
          ? "#dc2626"
          : (e.runningBalance < 0 ? "#059669" : "#334155");

      String typeLabel = e.transactionType.toUpperCase().replaceAll('_', ' ');
      if (e.transactionType.contains('payment')) {
        typeLabel = enSec ? 'PAYMENT / وصولی' : 'PAYMENT';
      } else if (e.transactionType.contains('sale')) {
        typeLabel = enSec ? 'INVOICE / بل' : 'INVOICE';
      } else if (e.transactionType.contains('purchase')) {
        typeLabel = enSec ? 'PURCHASE / خریداری' : 'PURCHASE';
      } else if (e.transactionType.contains('return')) {
        typeLabel = enSec ? 'RETURN / واپسی' : 'RETURN';
      }

      rowsHtml.writeln('''
      <tr>
        <td style="text-align: center; font-size: 10px;">${i + 1}</td>
        <td style="font-size: 10px; white-space: nowrap;">$dateClean</td>
        <td style="font-weight: bold; color: #4338ca; font-size: 10.5px;">${_escape(e.refNo)}</td>
        <td style="font-size: 10px; font-weight: 600;">$typeLabel</td>
        <td style="font-size: 10px;">${_escape(e.description)}</td>
        <td style="text-align: right; font-weight: bold; color: ${isDebit ? '#1e40af' : '#94a3b8'}; font-size: 10.5px;">${isDebit ? CurrencyFormatter.exact((e.debit).toDouble(), currency: cur) : '-'}</td>
        <td style="text-align: right; font-weight: bold; color: ${isCredit ? '#047857' : '#94a3b8'}; font-size: 10.5px;">${isCredit ? CurrencyFormatter.exact((e.credit).toDouble(), currency: cur) : '-'}</td>
        <td style="text-align: right; font-weight: 900; color: $balColor; font-size: 11px;">${CurrencyFormatter.exact((e.runningBalance.abs()).toDouble(), currency: cur)} <span style="font-size: 9px; font-weight: bold;">$balType</span></td>
      </tr>
      ''');
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(contact.name)} - Official Ledger Statement</title>
  <style>
    @page {
      size: A4 portrait;
      margin: ${cfg.marginMm.clamp(4.0, 18.0).toStringAsFixed(1)}mm;
    }
    body {
      font-family: $cssFont;
      font-size: ${(cfg.baseFontSize + 1.0).clamp(9.0, 14.0).toStringAsFixed(1)}px;
      line-height: 1.35;
      color: #0f172a;
      margin: 0;
      padding: 0;
      background: #fff;
    }
    .ledger-container {
      max-width: 100%;
      margin: 0 auto;
    }
    .header-table {
      width: 100%;
      border-bottom: 2px solid $accentHex;
      padding-bottom: 8px;
      margin-bottom: 10px;
    }
    .biz-title {
      font-size: 20px;
      font-weight: 900;
      letter-spacing: 0.5px;
      color: #0f172a;
      text-transform: uppercase;
    }
    .biz-sub {
      font-size: 10.5px;
      color: #475569;
      font-weight: 600;
    }
    .doc-badge {
      display: inline-block;
      background: $accentHex;
      color: #fff;
      padding: 4px 10px;
      font-weight: 800;
      font-size: 12px;
      letter-spacing: 0.8px;
      border-radius: 4px;
      text-transform: uppercase;
    }
    .party-card {
      border: 1px solid #000;
      background: #f8fafc;
      padding: 10px 14px;
      margin-bottom: 12px;
      display: flex;
      justify-content: space-between;
    }
    .party-col {
      flex: 1;
    }
    .party-name {
      font-size: 15px;
      font-weight: 900;
      color: #0f172a;
    }
    .meta-line {
      font-size: 10px;
      color: #334155;
      margin-top: 2px;
    }
    .summary-grid {
      display: flex;
      gap: 10px;
      margin-bottom: 12px;
    }
    .summary-box {
      flex: 1;
      border: 1px solid #cbd5e1;
      background: #fff;
      padding: 8px 10px;
      border-radius: 4px;
    }
    .summary-box.highlight {
      border: 2px solid $statusColor;
      background: #fef2f2;
    }
    .summary-label {
      font-size: 9px;
      font-weight: bold;
      color: #64748b;
      text-transform: uppercase;
    }
    .summary-val {
      font-size: 14px;
      font-weight: 900;
      color: #0f172a;
      margin-top: 3px;
    }
    .summary-val.highlight {
      color: $statusColor;
    }
    table.ledger-table {
      width: 100%;
      border-collapse: collapse;
      margin-top: 6px;
    }
    table.ledger-table th {
      background-color: #0f172a;
      color: #ffffff;
      font-size: 9.5px;
      font-weight: bold;
      text-transform: uppercase;
      padding: 6px 5px;
      border: 1px solid #0f172a;
    }
    table.ledger-table td {
      padding: 5px 5px;
      border: 1px solid #cbd5e1;
      font-size: 10px;
    }
    table.ledger-table tr:nth-child(even) {
      background-color: #f8fafc;
    }
    .totals-row td {
      background-color: #f1f5f9 !important;
      font-weight: 900;
      border-top: 2px solid #0f172a !important;
      border-bottom: 2px solid #0f172a !important;
    }
    .sign-row {
      display: flex;
      justify-content: space-between;
      margin-top: 30px;
      padding-top: 10px;
    }
    .sign-box {
      width: 28%;
      text-align: center;
      border-top: 1px dashed #475569;
      padding-top: 6px;
      font-size: 9.5px;
      font-weight: bold;
      color: #334155;
    }
    .notice-box {
      margin-top: 14px;
      padding: 6px 10px;
      background: #f8fafc;
      border: 1px solid #cbd5e1;
      font-size: 9px;
      color: #475569;
      display: flex;
      justify-content: space-between;
    }
  </style>
</head>
<body>
  <div class="ledger-container">
    <table class="header-table">
      <tr>
        <td style="vertical-align: top;">
          <div style="display: flex; align-items: center;">
            ${_htmlLogoTag(settings, size: 42)}
            <div>
              <div class="biz-title">${_escape(settings.businessName)}</div>
              <div class="biz-sub">${_escape(settings.businessType.toUpperCase())} &bull; ${_escape(settings.branchName.isNotEmpty ? settings.branchName.toUpperCase() : 'MAIN BRANCH')}</div>
              <div class="biz-sub">${settings.phone.isNotEmpty ? 'Cell / WhatsApp: ${_escape(settings.phone)}' : ''}${settings.phone.isNotEmpty && settings.address.isNotEmpty ? ' &bull; ' : ''}${settings.address.isNotEmpty ? _escape(settings.address) : ''}</div>
            </div>
          </div>
        </td>
        <td style="text-align: right; vertical-align: top;">
          <div class="doc-badge">${_escape(PosLocalization.tr('OFFICIAL ACCOUNT STATEMENT', settings: settings))}</div>
          <div style="font-size: 10px; color: #64748b; margin-top: 5px; font-weight: 600;">${_escape(PosLocalization.tr('Statement Period', settings: settings))}: ${_escape(periodText)}</div>
          <div style="font-size: 10px; color: #64748b; font-weight: 600;">${_escape(PosLocalization.tr('Printed', settings: settings))}: $nowFormatted</div>
        </td>
      </tr>
    </table>

    <div class="party-card">
      <div class="party-col">
        <div style="font-size: 9.5px; font-weight: bold; color: #4338ca; text-transform: uppercase;">${_localizedLedgerLabel(isCustomer ? "customer" : "supplier", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
        <div class="party-name">${_escape(contact.name)}</div>
        <div class="meta-line"><strong>${_escape(PosLocalization.tr('Business', settings: settings))}:</strong> ${_escape((contact.businessName != null && contact.businessName!.isNotEmpty) ? contact.businessName! : "N/A")}</div>
        <div class="meta-line"><strong>${_escape(PosLocalization.tr('Phone / Mobile', settings: settings))}:</strong> ${_escape(contact.phone.isNotEmpty ? contact.phone : "N/A")}</div>
        <div class="meta-line"><strong>${_escape(PosLocalization.tr('Address', settings: settings))}:</strong> ${_escape(contact.address.isNotEmpty ? contact.address : "Main City Market")}</div>
      </div>
      <div class="party-col" style="text-align: right;">
        <div style="font-size: 9.5px; font-weight: bold; color: #64748b; text-transform: uppercase;">${_localizedLedgerLabel("account_status", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
        <div style="font-size: 13px; font-weight: 900; color: $statusColor; margin-top: 3px;">$statusText</div>
        <div class="meta-line" style="margin-top: 5px;"><strong>${_escape(PosLocalization.tr('Credit Limit', settings: settings))}:</strong> ${CurrencyFormatter.exact((contact.creditLimit).toDouble(), currency: cur)}</div>
        <div class="meta-line"><strong>${_escape(PosLocalization.tr('Party Code / ID', settings: settings))}:</strong> #CON-${contact.id ?? 1}</div>
      </div>
    </div>

    <!-- 4 Summary KPI Boxes -->
    <div class="summary-grid">
      <div class="summary-box">
        <div class="summary-label">${_localizedLedgerLabel("opening_balance", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
        <div class="summary-val">${CurrencyFormatter.exact((openingBalance).toDouble(), currency: cur)}</div>
      </div>
      <div class="summary-box">
        <div class="summary-label">${_localizedLedgerLabel(isCustomer ? "total_invoices" : "total_purchases", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
        <div class="summary-val" style="color: #1e40af;">${CurrencyFormatter.exact(((isCustomer ? totalDebit : totalCredit)).toDouble(), currency: cur)}</div>
      </div>
      <div class="summary-box">
        <div class="summary-label">${_localizedLedgerLabel(isCustomer ? "total_received" : "total_payments", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
        <div class="summary-val" style="color: #047857;">${CurrencyFormatter.exact(((isCustomer ? totalCredit : totalDebit)).toDouble(), currency: cur)}</div>
      </div>
      <div class="summary-box highlight">
        <div class="summary-label" style="color: $statusColor;">${_localizedLedgerLabel("net_balance", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
        <div class="summary-val highlight">${CurrencyFormatter.exact((closingBalance).toDouble(), currency: cur)}</div>
      </div>
    </div>

    <!-- Ledger Table -->
    <table class="ledger-table">
      <thead>
        <tr>
          <th style="width: 25px; text-align: center;">#</th>
          <th style="width: 105px;">${_localizedLedgerLabel("date_time", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
          <th style="width: 85px;">${_localizedLedgerLabel("ref", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
          <th style="width: 80px;">${_localizedLedgerLabel("type", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
          <th>${_localizedLedgerLabel("narration", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
          <th style="width: 85px; text-align: right;">${_localizedLedgerLabel("debit", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
          <th style="width: 85px; text-align: right;">${_localizedLedgerLabel("credit", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
          <th style="width: 100px; text-align: right;">${_localizedLedgerLabel("balance", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</th>
        </tr>
      </thead>
      <tbody>
        ${entries.isEmpty ? '<tr><td colspan="8" style="text-align: center; padding: 20px; color: #64748b;">${_escape(PosLocalization.tr('No ledger records found for this period.', settings: settings))}</td></tr>' : rowsHtml.toString()}
        <tr class="totals-row">
          <td colspan="5" style="text-align: right; padding-right: 12px;">${_localizedLedgerLabel("totals", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</td>
          <td style="text-align: right; color: #1e40af;">${CurrencyFormatter.exact((totalDebit).toDouble(), currency: cur)}</td>
          <td style="text-align: right; color: #047857;">${CurrencyFormatter.exact((totalCredit).toDouble(), currency: cur)}</td>
          <td style="text-align: right; color: $statusColor;">${CurrencyFormatter.exact((closingBalance).toDouble(), currency: cur)}</td>
        </tr>
      </tbody>
    </table>

    <!-- Notice -->
    <div class="notice-box">
      <div>${_escape(docFooter)}</div>
      ${enSec ? '<div style="direction: rtl; font-weight: bold; font-size: ${(settings.secondaryFontScale * 100).round()}%;">نوٹ: یہ کمپیوٹر کا تیار کردہ سرکاری کھاتہ ہے۔ کسی بھی غلطی کی صورت میں 7 یوم کے اندر مطلع فرمائیں۔</div>' : ''}
    </div>

    ${cfg.showSignatureLine ? '''<!-- Signatures -->
    <div class="sign-row">
      <div class="sign-box">${_localizedLedgerLabel("prepared_by", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
      <div class="sign-box">${_localizedLedgerLabel("audited_by", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
      <div class="sign-box">${_localizedLedgerLabel("party_sign", enableSecondary: enSec, secondaryLanguage: secL, primaryLanguage: primL)}</div>
    </div>''' : ''}
  </div>
</body>
</html>
    ''';
  }

  // ================= 8. CASH REGISTER & SHIFT AUDIT REPORT =================
  static String generateRegisterReportHtml({
    required List<Map<String, dynamic>> registers,
    required BusinessSettings settings,
    String period = '',
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    double totalOpening = 0.0;
    double totalCash = 0.0;
    double totalCard = 0.0;
    double totalClosing = 0.0;
    double totalVariance = 0.0;

    final rowsHtml = StringBuffer();
    for (int i = 0; i < registers.length; i++) {
      final r = registers[i];
      final id = r['id'] ?? (i + 1);
      final rawCashier = (r['cashier_name'] as String?) ?? 'Unknown';
      final cashier = _escape(rawCashier.trim().toLowerCase() == 'cashier'
          ? tr('Cashier')
          : rawCashier);
      final status = (r['status'] as String?) ?? 'closed';
      final openedAt = _formatDateTime(r['opened_at'] as String?);
      final closedAt = status == 'open'
          ? _escape(tr('Active Shift'))
          : _formatDateTime(r['closed_at'] as String?);
      final opening = (r['opening_amount'] as num?)?.toDouble() ?? 0.0;
      final cash = (r['total_sales_cash'] as num?)?.toDouble() ?? 0.0;
      final card = (r['total_sales_card'] as num?)?.toDouble() ?? 0.0;
      final other = (r['total_sales_other'] as num?)?.toDouble() ?? 0.0;
      final totalSales =
          (r['total_sales'] as num?)?.toDouble() ?? (cash + card + other);
      final closing = (r['closing_amount'] as num?)?.toDouble() ?? 0.0;
      final diff = (r['difference'] as num?)?.toDouble() ??
          (status == 'closed' ? (closing - (opening + cash)) : 0.0);

      totalOpening += opening;
      totalCash += cash;
      totalCard += (card + other);
      if (status == 'closed') {
        totalClosing += closing;
        totalVariance += diff;
      }

      final statusBadge = status == 'open'
          ? '<span style="background: #f3f4f6; color: #000; font-weight: bold; padding: 2px 6px; border: 1px solid #000;">${_escape(tr('OPEN'))}</span>'
          : '<span style="background: #fff; color: #000; font-weight: bold; padding: 2px 6px; border: 1px solid #555;">${_escape(tr('CLOSED'))}</span>';

      final diffText = status == 'open'
          ? '--'
          : (diff == 0.0
              ? '<span style="color: #000; font-weight: bold;">${_escape(tr('Exact Match'))}</span>'
              : (diff > 0
                  ? '<span style="color: #000; font-weight: bold;">+${CurrencyFormatter.exact((diff).toDouble(), currency: cur)} ${_escape(tr('Surplus'))}</span>'
                  : '<span style="color: #000; font-weight: 900; text-decoration: underline;">-${CurrencyFormatter.exact(((-diff)).toDouble(), currency: cur)} ${_escape(tr('Shortage'))}</span>'));

      rowsHtml.writeln('''
        <tr>
          <td style="text-align: center;">#$id</td>
          <td class="bold">$cashier</td>
          <td style="text-align: center;">$statusBadge</td>
          <td>$openedAt</td>
          <td>$closedAt</td>
          <td class="text-right">${CurrencyFormatter.exact((opening).toDouble(), currency: cur)}</td>
          <td class="text-right">${CurrencyFormatter.exact((cash).toDouble(), currency: cur)}</td>
          <td class="text-right">${CurrencyFormatter.exact(((card + other)).toDouble(), currency: cur)}</td>
          <td class="text-right bold">${CurrencyFormatter.exact((totalSales).toDouble(), currency: cur)}</td>
          <td class="text-right">${status == 'closed' ? CurrencyFormatter.exact((closing).toDouble(), currency: cur) : '--'}</td>
          <td class="text-right">$diffText</td>
        </tr>
      ''');
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Cash Register Shifts Audit Report'))} - ${_escape(settings.businessName)}</title>
  <style>
    @page { size: A4 landscape; margin: 10mm; }
    * { box-sizing: border-box; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11px; color: #000; background: #fff; margin: 0; padding: 0; }
    .header { text-align: center; margin-bottom: 14px; border-bottom: 2px solid #000; padding-bottom: 8px; }
    .title { font-size: 18px; font-weight: 900; text-transform: uppercase; color: #000; }
    .subtitle { font-size: 11px; color: #333; margin-top: 3px; }
    .kpi-row { display: flex; gap: 10px; margin-bottom: 14px; }
    .kpi-card { flex: 1; background: #fff; border: 1.5px solid #000; padding: 8px 12px; }
    .kpi-title { font-size: 9.5px; font-weight: bold; color: #333; text-transform: uppercase; }
    .kpi-val { font-size: 15px; font-weight: 900; color: #000; margin-top: 2px; }
    table { width: 100%; border-collapse: collapse; margin-top: 8px; }
    th { background: #f3f4f6; color: #000; border-top: 1.5px solid #000; border-bottom: 1.5px solid #000; padding: 6px 8px; font-size: 10px; font-weight: 800; text-align: start; text-transform: uppercase; }
    td { padding: 6px 8px; border-bottom: 1px solid #d1d5db; color: #000; font-size: 10.5px; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    .totals-row td { background: #f3f4f6; font-weight: 900; border-top: 2px solid #000; border-bottom: 2px solid #000; color: #000; }
    @media print { body { margin: 0; } }
  </style>
  <script>window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });</script>
</head>
<body>
  <div class="header">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 38)}
      <div>
        <div class="title">${_escape(settings.businessName)} - ${_escape(tr('CASH REGISTER & SHIFT REPORT'))}</div>
        <div class="subtitle">${_escape(tr('Location'))}: ${_escape(settings.branchName)} &bull; ${_escape(tr('Period'))}: ${_escape(period.isNotEmpty ? period : tr('All Shifts'))} &bull; ${_escape(tr('Generated'))}: $now</div>
      </div>
    </div>
  </div>

  <div class="kpi-row">
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Total Shifts Audited'))}</div>
      <div class="kpi-val">${registers.length} ${_escape(tr('Shifts'))}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Total Cash Sales'))}</div>
      <div class="kpi-val">${CurrencyFormatter.exact((totalCash).toDouble(), currency: cur)}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Total Card / Digital Sales'))}</div>
      <div class="kpi-val">${CurrencyFormatter.exact((totalCard).toDouble(), currency: cur)}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Total Counted Cash'))}</div>
      <div class="kpi-val">${CurrencyFormatter.exact((totalClosing).toDouble(), currency: cur)}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Net Cash Variance'))}</div>
      <div class="kpi-val">${totalVariance >= 0 ? '+' : ''}${CurrencyFormatter.exact((totalVariance).toDouble(), currency: cur)}</div>
    </div>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width: 50px; text-align: center;">${_escape(tr('Shift #'))}</th>
        <th>${_escape(tr('Cashier Name'))}</th>
        <th style="width: 70px; text-align: center;">${_escape(tr('Status'))}</th>
        <th>${_escape(tr('Shift Opened'))}</th>
        <th>${_escape(tr('Shift Closed'))}</th>
        <th class="text-right">${_escape(tr('Opening Float'))}</th>
        <th class="text-right">${_escape(tr('Cash Sales'))}</th>
        <th class="text-right">${_escape(tr('Card/Other'))}</th>
        <th class="text-right">${_escape(tr('Total Sales'))}</th>
        <th class="text-right">${_escape(tr('Closing Cash'))}</th>
        <th class="text-right">${_escape(tr('Discrepancy'))}</th>
      </tr>
    </thead>
    <tbody>
      ${rowsHtml.toString()}
      <tr class="totals-row">
        <td colspan="5" style="text-align: end;">${_escape(tr('GRAND TOTALS'))}:</td>
        <td class="text-right">${CurrencyFormatter.exact((totalOpening).toDouble(), currency: cur)}</td>
        <td class="text-right">${CurrencyFormatter.exact((totalCash).toDouble(), currency: cur)}</td>
        <td class="text-right">${CurrencyFormatter.exact((totalCard).toDouble(), currency: cur)}</td>
        <td class="text-right">${CurrencyFormatter.exact(((totalCash + totalCard)).toDouble(), currency: cur)}</td>
        <td class="text-right">${CurrencyFormatter.exact((totalClosing).toDouble(), currency: cur)}</td>
        <td class="text-right">${totalVariance >= 0 ? '+' : ''}${CurrencyFormatter.exact((totalVariance).toDouble(), currency: cur)}</td>
      </tr>
    </tbody>
  </table>
</body>
</html>
    ''';
  }

  // ================= 9. STOCK EXPIRY & BATCH AUDIT REPORT =================
  static String generateStockExpiryReportHtml({
    required List<Map<String, dynamic>> expiryItems,
    required BusinessSettings settings,
    String filterLabel = 'All Monitored Stock',
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

    int expiredCount = 0;
    int criticalCount = 0;
    double totalCostRisk = 0.0;

    final rowsHtml = StringBuffer();
    for (int i = 0; i < expiryItems.length; i++) {
      final item = expiryItems[i];
      final sku = _escape((item['sku'] as String?) ?? '-');
      final name = _escape((item['product_name'] as String?) ?? 'Product');
      final category = _escape((item['category_name'] as String?) ?? 'General');
      final batch = _escape((item['batch_number'] as String?) ?? '-');
      final expDate = (item['expiry_date'] as String?) ?? '-';
      final days = item['days_remaining'] as int?;
      final qty = (item['stock_quantity'] as num?)?.toDouble() ?? 0.0;
      final cost = (item['purchase_price'] as num?)?.toDouble() ?? 0.0;
      final costVal =
          (item['stock_value_cost'] as num?)?.toDouble() ?? (qty * cost);

      totalCostRisk += costVal;

      String badge;
      if (days == null) {
        badge = '<span style="color: #333;">${_escape(tr('Not Set'))}</span>';
      } else if (days < 0) {
        expiredCount++;
        badge =
            '<span style="background: #e5e7eb; color: #000; font-weight: 900; padding: 2px 6px; border: 1.5px solid #000;">${_escape(tr('EXPIRED'))} (${-days}d)</span>';
      } else if (days <= 30) {
        criticalCount++;
        badge =
            '<span style="background: #f3f4f6; color: #000; font-weight: bold; padding: 2px 6px; border: 1px solid #000;">${_escape(tr('CRITICAL'))} ($days ${_escape(tr('Days'))})</span>';
      } else if (days <= 60) {
        badge =
            '<span style="background: #fff; color: #000; font-weight: bold; padding: 2px 6px; border: 1px dashed #000;">${_escape(tr('WARNING'))} ($days ${_escape(tr('Days'))})</span>';
      } else {
        badge =
            '<span style="background: #fff; color: #000; font-weight: bold; padding: 2px 6px; border: 1px solid #555;">${_escape(tr('VALID'))} ($days ${_escape(tr('Days'))})</span>';
      }

      rowsHtml.writeln('''
        <tr>
          <td style="font-family: monospace;">$sku</td>
          <td class="bold">$name</td>
          <td>$category</td>
          <td style="font-family: monospace;">$batch</td>
          <td class="bold">${_escape(expDate)}</td>
          <td style="text-align: center;">$badge</td>
          <td class="text-right bold">${qty.toInt()}</td>
          <td class="text-right">${CurrencyFormatter.exact((cost).toDouble(), currency: cur)}</td>
          <td class="text-right bold">${CurrencyFormatter.exact((costVal).toDouble(), currency: cur)}</td>
        </tr>
      ''');
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Stock Expiry & Batch Traceability Report'))} - ${_escape(settings.businessName)}</title>
  <style>
    @page { size: A4 landscape; margin: 10mm; }
    * { box-sizing: border-box; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11px; color: #000; background: #fff; margin: 0; padding: 0; }
    .header { text-align: center; margin-bottom: 14px; border-bottom: 2px solid #000; padding-bottom: 8px; }
    .title { font-size: 18px; font-weight: 900; text-transform: uppercase; color: #000; }
    .subtitle { font-size: 11px; color: #333; margin-top: 3px; }
    .kpi-row { display: flex; gap: 10px; margin-bottom: 14px; }
    .kpi-card { flex: 1; background: #fff; border: 1.5px solid #000; padding: 8px 12px; }
    .kpi-title { font-size: 9.5px; font-weight: bold; color: #333; text-transform: uppercase; }
    .kpi-val { font-size: 15px; font-weight: 900; color: #000; margin-top: 2px; }
    table { width: 100%; border-collapse: collapse; margin-top: 8px; }
    th { background: #f3f4f6; color: #000; border-top: 1.5px solid #000; border-bottom: 1.5px solid #000; padding: 6px 8px; font-size: 10px; font-weight: 800; text-align: start; text-transform: uppercase; }
    td { padding: 6px 8px; border-bottom: 1px solid #d1d5db; color: #000; font-size: 10.5px; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    .totals-row td { background: #f3f4f6; font-weight: 900; border-top: 2px solid #000; border-bottom: 2px solid #000; color: #000; }
    @media print { body { margin: 0; } }
  </style>
  <script>window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });</script>
</head>
<body>
  <div class="header">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 38)}
      <div>
        <div class="title">${_escape(settings.businessName)} - ${_escape(tr('STOCK EXPIRY & BATCH REPORT'))}</div>
        <div class="subtitle">${_escape(tr('Location'))}: ${_escape(settings.branchName)} &bull; ${_escape(tr('Filter'))}: ${_escape(tr(filterLabel))} &bull; ${_escape(tr('Generated'))}: $now</div>
      </div>
    </div>
  </div>

  <div class="kpi-row">
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Total Monitored Items'))}</div>
      <div class="kpi-val">${expiryItems.length} ${_escape(tr('Products'))}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Already Expired Stock'))}</div>
      <div class="kpi-val">$expiredCount ${_escape(tr('Items'))}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Expiring in <= 30 Days'))}</div>
      <div class="kpi-val">$criticalCount ${_escape(tr('Items'))}</div>
    </div>
    <div class="kpi-card">
      <div class="kpi-title">${_escape(tr('Total Cost Value at Risk'))}</div>
      <div class="kpi-val">${CurrencyFormatter.exact((totalCostRisk).toDouble(), currency: cur)}</div>
    </div>
  </div>

  <table>
    <thead>
      <tr>
        <th style="width: 80px;">${_escape(tr('SKU / Code'))}</th>
        <th>${_escape(tr('Product Name'))}</th>
        <th>${_escape(tr('Category'))}</th>
        <th style="width: 80px;">${_escape(tr('Batch #'))}</th>
        <th style="width: 80px;">${_escape(tr('Expiry Date'))}</th>
        <th style="width: 130px; text-align: center;">${_escape(tr('Status / Days'))}</th>
        <th class="text-right" style="width: 60px;">${_escape(tr('Stock'))}</th>
        <th class="text-right" style="width: 80px;">${_escape(tr('Cost Price'))}</th>
        <th class="text-right" style="width: 95px;">${_escape(tr('Cost at Risk'))}</th>
      </tr>
    </thead>
    <tbody>
      ${rowsHtml.toString()}
      <tr class="totals-row">
        <td colspan="6" style="text-align: end;">${_escape(tr('TOTAL RISK VALUE'))}:</td>
        <td class="text-right">${expiryItems.fold<double>(0.0, (acc, item) => acc + ((item['stock_quantity'] as num?)?.toDouble() ?? 0.0)).toInt()}</td>
        <td class="text-right">--</td>
        <td class="text-right">${CurrencyFormatter.exact((totalCostRisk).toDouble(), currency: cur)}</td>
      </tr>
    </tbody>
  </table>
</body>
</html>
    ''';
  }

  // ================= 7B. CASHIER DAILY SALES & HANDOVER SHEET =================
  static String generateCashierDailySalesHtml({
    required Map<String, dynamic> reportData,
    required BusinessSettings settings,
    required String period,
    String cashierLabel = 'All Cashiers',
    String paperSize = 'a4',
    bool hideExpectedCash = false,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
    final normSize = paperSize.trim().toLowerCase();
    final isThermal = normSize == '58mm' || normSize == '80mm';
    final rollWidth = normSize == '58mm' ? '52mm' : '72mm';
    final effCashierLabel = tr(cashierLabel);

    final summary =
        (reportData['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final cashiers = ((reportData['cashiers'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final invoices = ((reportData['invoices'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();

    final invoiceCount = (summary['invoiceCount'] as num?)?.toInt() ?? 0;
    final grossSales = (summary['grossSales'] as num?)?.toDouble() ?? 0.0;
    final cashSales = (summary['cashSales'] as num?)?.toDouble() ?? 0.0;
    final cardBankSales = (summary['cardBankSales'] as num?)?.toDouble() ?? 0.0;
    final khataCash =
        (summary['khataCashCollected'] as num?)?.toDouble() ?? 0.0;
    final khataBank =
        (summary['khataBankCollected'] as num?)?.toDouble() ?? 0.0;
    final creditDue = (summary['creditDue'] as num?)?.toDouble() ?? 0.0;
    final cashRefunds = (summary['cashRefunds'] as num?)?.toDouble() ?? 0.0;
    final cashExpenses = (summary['cashExpenses'] as num?)?.toDouble() ?? 0.0;
    final netCashHandover =
        (summary['netCashHandover'] as num?)?.toDouble() ?? 0.0;
    final totalCollection =
        (summary['totalCollection'] as num?)?.toDouble() ?? 0.0;

    String money(double v) => CurrencyFormatter.exact(v, currency: cur);
    String fmtCust(dynamic raw) {
      final s = '${raw ?? 'Walk-in Customer'}';
      final l = s.trim().toLowerCase();
      return (l == 'walk-in customer' || l == 'walk-in')
          ? tr('Walk-in Customer')
          : s;
    }

    String fmtCashier(dynamic raw) {
      final s = '${raw ?? 'Cashier'}';
      return s.trim().toLowerCase() == 'cashier' ? tr('Cashier') : s;
    }

    if (isThermal) {
      final invLines = StringBuffer();
      for (final inv in invoices.take(120)) {
        final invNo = _escape('${inv['invoice_no'] ?? ''}');
        final cust = _escape(fmtCust(inv['customer_name']));
        final meth =
            _escape(tr('${inv['payment_method'] ?? 'cash'}'.toUpperCase()));
        final tot = (inv['total_amount'] as num?)?.toDouble() ?? 0.0;
        final due = (inv['due_amount'] as num?)?.toDouble() ?? 0.0;
        invLines.writeln('''
          <tr>
            <td style="padding:2px 0; border-bottom:1px dashed #999;">
              <strong>$invNo</strong> ($meth)<br>
              <span style="font-size:9.5px;">$cust${due > 0.01 ? ' | ${_escape(tr('Due'))}: ${money(due)}' : ''}</span>
            </td>
            <td style="padding:2px 0; border-bottom:1px dashed #999; text-align:right; font-weight:bold; white-space:nowrap;">${money(tot)}</td>
          </tr>
        ''');
      }

      return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Cashier Daily Sales'))} - ${_escape(effCashierLabel)}</title>
  <style>
    @page { size: $rollWidth auto; margin: 3mm; }
    * { box-sizing: border-box; }
    body { width: $rollWidth; margin: 0 auto; font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11px; color: #000; background: #fff; }
    .center { text-align: center; }
    .line { border-top: 1px dashed #000; margin: 6px 0; }
    .solid { border-top: 2px solid #000; margin: 6px 0; }
    table { width: 100%; border-collapse: collapse; font-size: 10.5px; }
    .kv td { padding: 2px 0; }
    .kv td:last-child { text-align: end; font-weight: bold; }
    .box { border: 1.5px solid #000; padding: 6px; margin: 6px 0; background: #f3f4f6; }
  </style>
</head>
<body>
  <div class="center">
    ${_htmlLogoTag(settings, size: 36, centered: true, respectReceiptToggle: true)}
    <div style="font-size:14px; font-weight:900;">${_escape(settings.businessName.toUpperCase())}</div>
    <div style="font-size:10px;">${_escape(settings.branchName)}</div>
    <div style="font-size:12px; font-weight:900; margin-top:4px;">${_escape(tr('DAILY SALES SUMMARY'))}</div>
  </div>
  <div class="solid"></div>
  <table class="kv">
    <tr><td>${_escape(tr('Cashier'))}:</td><td>${_escape(effCashierLabel)}</td></tr>
    <tr><td>${_escape(tr('Period'))}:</td><td>${_escape(period)}</td></tr>
    <tr><td>${_escape(tr('Printed'))}:</td><td>$now</td></tr>
  </table>
  <div class="line"></div>
  <table class="kv">
    <tr><td>${_escape(tr('Total Bills'))}:</td><td>$invoiceCount</td></tr>
    <tr><td>${_escape(tr('Gross Sales'))}:</td><td>${money(grossSales)}</td></tr>
    <tr><td>${_escape(tr('Credit / Udhaar Due'))}:</td><td>${money(creditDue)}</td></tr>
    <tr><td>${_escape(tr('Cash Sales Received'))}:</td><td>${hideExpectedCash ? _escape(tr('HIDDEN (Blind)')) : money(cashSales)}</td></tr>
    <tr><td>${_escape(tr('Card / Bank Sales'))}:</td><td>${money(cardBankSales)}</td></tr>
    <tr><td>${_escape(tr('Khata Cash Rec.'))}:</td><td>${hideExpectedCash ? _escape(tr('HIDDEN (Blind)')) : money(khataCash)}</td></tr>
    <tr><td>${_escape(tr('Khata Bank Rec.'))}:</td><td>${money(khataBank)}</td></tr>
    <tr><td>${_escape(tr('Cash Refunds (-)'))}:</td><td>${hideExpectedCash ? _escape(tr('HIDDEN (Blind)')) : money(cashRefunds)}</td></tr>
    <tr><td>${_escape(tr('Cash Expenses (-)'))}:</td><td>${hideExpectedCash ? _escape(tr('HIDDEN (Blind)')) : money(cashExpenses)}</td></tr>
  </table>
  <div class="box">
    <table class="kv">
      <tr>
        <td style="font-weight:900; font-size:12px;">${_escape(tr('NET CASH IN HAND'))}:</td>
        <td style="font-weight:900; font-size:13px;">${hideExpectedCash ? _escape(tr('HIDDEN')) : money(netCashHandover)}</td>
      </tr>
    </table>
  </div>
  ${invoices.isNotEmpty ? '''
  <div style="font-weight:bold; font-size:10.5px; margin-top:6px;">${_escape(tr('BILLS / INVOICES'))} (${invoices.length}):</div>
  <div class="line"></div>
  <table>${invLines.toString()}</table>
  ''' : ''}
  <div style="margin-top:14px; font-size:10px;">
    ${_escape(tr('Cashier Sign'))}: _______________________
  </div>
</body>
</html>
''';
    }

    final cashierRowsHtml = StringBuffer();
    for (final r in cashiers) {
      final name = _escape(fmtCashier(r['cashierName']));
      final cnt = (r['invoiceCount'] as num?)?.toInt() ?? 0;
      final gross = (r['grossSales'] as num?)?.toDouble() ?? 0.0;
      final cSales = (r['cashSales'] as num?)?.toDouble() ?? 0.0;
      final cbSales = ((r['cardSales'] as num?)?.toDouble() ?? 0.0) +
          ((r['bankOtherSales'] as num?)?.toDouble() ?? 0.0);
      final kRec = ((r['khataCashCollected'] as num?)?.toDouble() ?? 0.0) +
          ((r['khataBankCollected'] as num?)?.toDouble() ?? 0.0);
      final due = (r['creditDue'] as num?)?.toDouble() ?? 0.0;
      final refExp = ((r['cashRefunds'] as num?)?.toDouble() ?? 0.0) +
          ((r['cashExpenses'] as num?)?.toDouble() ?? 0.0);
      final handover = (r['netCashHandover'] as num?)?.toDouble() ?? 0.0;
      final hid = _escape(tr('Hidden'));
      cashierRowsHtml.writeln('''
        <tr>
          <td class="bold">$name</td>
          <td class="text-right">$cnt</td>
          <td class="text-right bold">${money(gross)}</td>
          <td class="text-right">${hideExpectedCash ? hid : money(cSales)}</td>
          <td class="text-right">${money(cbSales)}</td>
          <td class="text-right">${money(kRec)}</td>
          <td class="text-right">${money(due)}</td>
          <td class="text-right">${hideExpectedCash ? hid : money(refExp)}</td>
          <td class="text-right bold">${hideExpectedCash ? hid : money(handover)}</td>
        </tr>
      ''');
    }

    final invoiceRowsHtml = StringBuffer();
    final dfTime = DateFormat('dd MMM, hh:mm a');
    for (int i = 0; i < invoices.length; i++) {
      final inv = invoices[i];
      final dt = DateTime.tryParse('${inv['created_at'] ?? ''}');
      final dtLabel = dt != null
          ? dfTime.format(dt)
          : _escape('${inv['created_at'] ?? '-'}');
      final tot = (inv['total_amount'] as num?)?.toDouble() ?? 0.0;
      final paid = (inv['paid_amount'] as num?)?.toDouble() ?? 0.0;
      final due = (inv['due_amount'] as num?)?.toDouble() ?? 0.0;
      invoiceRowsHtml.writeln('''
        <tr>
          <td style="text-align:center;">${i + 1}</td>
          <td style="font-family:monospace;" class="bold">${_escape('${inv['invoice_no'] ?? '-'}')}</td>
          <td>$dtLabel</td>
          <td>${_escape(fmtCust(inv['customer_name']))}</td>
          <td>${_escape(fmtCashier(inv['cashier_name']))}</td>
          <td style="text-align:center;">${_escape(tr('${inv['payment_method'] ?? 'cash'}'.toUpperCase()))}</td>
          <td class="text-right bold">${money(tot)}</td>
          <td class="text-right">${money(paid)}</td>
          <td class="text-right">${due > 0.01 ? money(due) : '-'}</td>
        </tr>
      ''');
    }

    final hidLabel = _escape(tr('Hidden'));

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Cashier Daily Sales & Handover Report'))} - ${_escape(effCashierLabel)}</title>
  <style>
    @page { size: A4 portrait; margin: 12mm; }
    * { box-sizing: border-box; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11px; color: #000; background: #fff; margin: 0; padding: 0; }
    .header { display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 2px solid #000; padding-bottom: 8px; margin-bottom: 12px; }
    .title { font-size: 18px; font-weight: 900; text-transform: uppercase; color: #000; }
    .subtitle { font-size: 11px; color: #333; margin-top: 2px; }
    .kpi-grid { display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; margin-bottom: 14px; }
    .kpi { border: 1.5px solid #000; padding: 7px 9px; background: #fff; }
    .kpi.highlight { background: #f3f4f6; border-width: 2px; }
    .kpi-lbl { font-size: 9px; font-weight: bold; text-transform: uppercase; color: #333; }
    .kpi-val { font-size: 13.5px; font-weight: 900; margin-top: 2px; color: #000; }
    .sec-title { font-size: 12px; font-weight: 900; text-transform: uppercase; margin: 12px 0 6px; border-bottom: 1px solid #000; padding-bottom: 3px; }
    table { width: 100%; border-collapse: collapse; margin-bottom: 12px; }
    th { background: #f3f4f6; color: #000; border: 1px solid #000; padding: 5px 6px; font-size: 9.5px; font-weight: 800; text-align: start; text-transform: uppercase; }
    td { border: 1px solid #bbb; padding: 5px 6px; font-size: 10px; color: #000; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    .totals-row td { background: #f3f4f6; font-weight: 900; border-top: 2px solid #000; border-bottom: 2px solid #000; }
    @media print { body { margin: 0; } }
  </style>
  <script>window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });</script>
</head>
<body>
  <div class="header">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 40)}
      <div>
        <div class="title">${_escape(settings.businessName)}</div>
        <div class="subtitle">${_escape(settings.branchName)} &bull; ${_escape(tr('CASHIER DAILY SALES & HANDOVER SHEET'))}</div>
      </div>
    </div>
    <div style="text-align:end; font-size:10.5px;">
      <div><strong>${_escape(tr('CASHIER'))}:</strong> ${_escape(effCashierLabel)}</div>
      <div><strong>${_escape(tr('PERIOD'))}:</strong> ${_escape(period)}</div>
      <div><strong>${_escape(tr('GENERATED'))}:</strong> $now</div>
    </div>
  </div>

  <div class="kpi-grid">
    <div class="kpi">
      <div class="kpi-lbl">${_escape(tr('Total Bills / Gross Sales'))}</div>
      <div class="kpi-val">${money(grossSales)} ($invoiceCount ${_escape(tr('Bills'))})</div>
    </div>
    <div class="kpi">
      <div class="kpi-lbl">${_escape(tr('Cash + Card/Bank Collected'))}</div>
      <div class="kpi-val">${hideExpectedCash ? _escape(tr('Blind Mode')) : money(totalCollection)}</div>
    </div>
    <div class="kpi">
      <div class="kpi-lbl">${_escape(tr('Credit / Udhaar & Deductions'))}</div>
      <div class="kpi-val">${_escape(tr('Due'))}: ${money(creditDue)} | ${_escape(tr('Ded'))}: ${hideExpectedCash ? hidLabel : money(cashRefunds + cashExpenses)}</div>
    </div>
    <div class="kpi highlight">
      <div class="kpi-lbl">${_escape(tr('NET CASH HANDOVER'))}</div>
      <div class="kpi-val">${hideExpectedCash ? _escape(tr('HIDDEN (Blind Shift)')) : money(netCashHandover)}</div>
    </div>
  </div>

  ${cashiers.isNotEmpty ? '''
  <div class="sec-title">${_escape(tr('Cashier / Counter Summary'))}</div>
  <table>
    <thead>
      <tr>
        <th>${_escape(tr('Cashier Name'))}</th>
        <th class="text-right">${_escape(tr('Bills'))}</th>
        <th class="text-right">${_escape(tr('Gross Sales'))}</th>
        <th class="text-right">${_escape(tr('Cash Sales'))}</th>
        <th class="text-right">${_escape(tr('Card / Bank'))}</th>
        <th class="text-right">${_escape(tr('Khata Rec.'))}</th>
        <th class="text-right">${_escape(tr('Credit Due'))}</th>
        <th class="text-right">${_escape(tr('Ref / Exp (-)'))}</th>
        <th class="text-right">${_escape(tr('Net Cash Handover'))}</th>
      </tr>
    </thead>
    <tbody>
      ${cashierRowsHtml.toString()}
      <tr class="totals-row">
        <td>${_escape(tr('TOTAL'))}</td>
        <td class="text-right">$invoiceCount</td>
        <td class="text-right">${money(grossSales)}</td>
        <td class="text-right">${hideExpectedCash ? hidLabel : money(cashSales)}</td>
        <td class="text-right">${money(cardBankSales)}</td>
        <td class="text-right">${money(khataCash + khataBank)}</td>
        <td class="text-right">${money(creditDue)}</td>
        <td class="text-right">${hideExpectedCash ? hidLabel : money(cashRefunds + cashExpenses)}</td>
        <td class="text-right">${hideExpectedCash ? hidLabel : money(netCashHandover)}</td>
      </tr>
    </tbody>
  </table>
  ''' : ''}

  <div class="sec-title">${_escape(tr('Itemized Sales Bills'))} (${invoices.length})</div>
  ${invoices.isEmpty ? '<p style="font-size:11px; color:#333;">${_escape(tr('No finalized invoices recorded in this period.'))} (${_escape(effCashierLabel)})</p>' : '''
  <table>
    <thead>
      <tr>
        <th style="width:28px; text-align:center;">${_escape(tr('S#'))}</th>
        <th style="width:95px;">${_escape(tr('Invoice #'))}</th>
        <th style="width:110px;">${_escape(tr('Date & Time'))}</th>
        <th>${_escape(tr('Customer'))}</th>
        <th>${_escape(tr('Cashier'))}</th>
        <th style="width:65px; text-align:center;">${_escape(tr('Method'))}</th>
        <th class="text-right">${_escape(tr('Bill Total'))}</th>
        <th class="text-right">${_escape(tr('Paid'))}</th>
        <th class="text-right">${_escape(tr('Due'))}</th>
      </tr>
    </thead>
    <tbody>
      ${invoiceRowsHtml.toString()}
    </tbody>
  </table>
  '''}

  <div style="margin-top:26px; display:flex; justify-content:space-between; font-size:11px; font-weight:bold;">
    <div>${_escape(tr('Cashier Signature'))}: ________________________</div>
    <div>${_escape(tr('Owner / Manager Verified By'))}: ________________________</div>
  </div>
</body>
</html>
''';
  }

  // ================= 7C. SALES & PURCHASE COMPARATIVE REPORT (B&W) =================
  static String generateSalesSummaryReportHtml({
    required BusinessSettings settings,
    required Map<String, dynamic> reportData,
    required Map<String, dynamic> quotationStats,
    required List<Map<String, dynamic>> invoices,
    required String period,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur = settings.currencySymbol;
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
    final totalSales = (reportData['totalSales'] as num?)?.toDouble() ?? 0.0;
    final paidSales = (reportData['totalPaidSales'] as num?)?.toDouble() ?? 0.0;
    final dueSales = (reportData['totalDueSales'] as num?)?.toDouble() ?? 0.0;
    final invCount = (reportData['invoiceCount'] as num?)?.toInt() ?? 0;
    final totalPurchases =
        (reportData['totalPurchases'] as num?)?.toDouble() ?? 0.0;
    final paidPurchases =
        (reportData['totalPaidPurchases'] as num?)?.toDouble() ?? 0.0;
    final duePurchases =
        (reportData['totalDuePurchases'] as num?)?.toDouble() ?? 0.0;
    final poCount = (reportData['poCount'] as num?)?.toInt() ?? 0;

    String money(double v) => CurrencyFormatter.exact(v, currency: cur);
    String fmtCust(dynamic raw) {
      final s = '${raw ?? 'Walk-in Customer'}';
      final l = s.trim().toLowerCase();
      return (l == 'walk-in customer' || l == 'walk-in')
          ? tr('Walk-in Customer')
          : s;
    }

    String fmtCashier(dynamic raw) {
      final s = '${raw ?? 'Cashier'}';
      return s.trim().toLowerCase() == 'cashier' ? tr('Cashier') : s;
    }

    final invRows = StringBuffer();
    final dfTime = DateFormat('dd MMM, hh:mm a');
    for (int i = 0; i < invoices.length; i++) {
      final inv = invoices[i];
      final dt = DateTime.tryParse('${inv['created_at'] ?? ''}');
      final dtLabel = dt != null
          ? dfTime.format(dt)
          : _escape('${inv['created_at'] ?? '-'}');
      invRows.writeln('''
        <tr>
          <td style="text-align:center;">${i + 1}</td>
          <td style="font-family:monospace;" class="bold">${_escape('${inv['invoice_no'] ?? '-'}')}</td>
          <td>$dtLabel</td>
          <td>${_escape(fmtCust(inv['customer_name']))}</td>
          <td>${_escape(fmtCashier(inv['cashier_name']))}</td>
          <td style="text-align:center;">${_escape(tr('${inv['payment_method'] ?? 'cash'}'.toUpperCase()))}</td>
          <td class="text-right bold">${money((inv['total_amount'] as num?)?.toDouble() ?? 0.0)}</td>
          <td class="text-right">${money((inv['paid_amount'] as num?)?.toDouble() ?? 0.0)}</td>
          <td class="text-right">${((inv['due_amount'] as num?)?.toDouble() ?? 0.0) > 0.01 ? money((inv['due_amount'] as num?)?.toDouble() ?? 0.0) : '-'}</td>
        </tr>
      ''');
    }

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Sales & Purchase Report'))} - ${_escape(settings.businessName)}</title>
  <style>
    @page { size: A4 portrait; margin: 12mm; }
    * { box-sizing: border-box; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11px; color: #000; background: #fff; margin: 0; padding: 0; }
    .header { display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 2px solid #000; padding-bottom: 8px; margin-bottom: 14px; }
    .title { font-size: 18px; font-weight: 900; text-transform: uppercase; }
    .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin-bottom: 14px; }
    .card { border: 1.5px solid #000; padding: 10px 12px; }
    .card-h { font-size: 11px; font-weight: 900; text-transform: uppercase; border-bottom: 1px solid #000; padding-bottom: 4px; margin-bottom: 8px; }
    .kv { width: 100%; border-collapse: collapse; }
    .kv td { padding: 3px 0; font-size: 11px; border: none; }
    .kv td:last-child { text-align: end; font-weight: bold; }
    table.list { width: 100%; border-collapse: collapse; margin-top: 8px; }
    table.list th { background: #f3f4f6; color: #000; border: 1px solid #000; padding: 5px 6px; font-size: 9.5px; text-align: start; text-transform: uppercase; }
    table.list td { border: 1px solid #bbb; padding: 5px 6px; font-size: 10px; }
    .text-right { text-align: right; }
    .bold { font-weight: bold; }
    @media print { body { margin: 0; } }
  </style>
</head>
<body>
  <div class="header">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 40)}
      <div>
        <div class="title">${_escape(settings.businessName)}</div>
        <div style="font-size:11px; color:#333;">${_escape(settings.branchName)} &bull; ${_escape(tr('SALES & PURCHASE SUMMARY REPORT'))}</div>
      </div>
    </div>
    <div style="text-align:end; font-size:10.5px;">
      <div><strong>${_escape(tr('PERIOD'))}:</strong> ${_escape(period)}</div>
      <div><strong>${_escape(tr('GENERATED'))}:</strong> $now</div>
    </div>
  </div>
  <div class="grid">
    <div class="card">
      <div class="card-h">${_escape(tr('Sales Breakdown'))} ($invCount ${_escape(tr('Bills'))})</div>
      <table class="kv">
        <tr><td>${_escape(tr('Total Invoiced Sales'))}:</td><td>${money(totalSales)}</td></tr>
        <tr><td>${_escape(tr('Received / Paid Amount'))}:</td><td>${money(paidSales)}</td></tr>
        <tr><td>${_escape(tr('Credit / Udhaar Due'))}:</td><td>${money(dueSales)}</td></tr>
        <tr><td>${_escape(tr('Quotations Converted'))}:</td><td>${quotationStats['convertedQuotations'] ?? 0} / ${quotationStats['totalQuotations'] ?? 0}</td></tr>
      </table>
    </div>
    <div class="card">
      <div class="card-h">${_escape(tr('Purchases Breakdown'))} ($poCount ${_escape(tr('Orders'))})</div>
      <table class="kv">
        <tr><td>${_escape(tr('Total Stock Purchases'))}:</td><td>${money(totalPurchases)}</td></tr>
        <tr><td>${_escape(tr('Paid to Suppliers'))}:</td><td>${money(paidPurchases)}</td></tr>
        <tr><td>${_escape(tr('Supplier Balance Due'))}:</td><td>${money(duePurchases)}</td></tr>
        <tr><td>${_escape(tr('Net Trade Gap (Sales - Purchases)'))}:</td><td>${money(totalSales - totalPurchases)}</td></tr>
      </table>
    </div>
  </div>
  <div style="font-size:12px; font-weight:900; text-transform:uppercase; border-bottom:1px solid #000; padding-bottom:3px; margin-bottom:6px;">
    ${_escape(tr('Sales Invoices in Period'))} (${invoices.length})
  </div>
  ${invoices.isEmpty ? '<p style="font-size:11px; color:#333;">${_escape(tr('No finalized invoices recorded in this period.'))}</p>' : '''
  <table class="list">
    <thead>
      <tr>
        <th style="width:28px; text-align:center;">${_escape(tr('S#'))}</th>
        <th style="width:95px;">${_escape(tr('Invoice #'))}</th>
        <th style="width:110px;">${_escape(tr('Date & Time'))}</th>
        <th>${_escape(tr('Customer'))}</th>
        <th>${_escape(tr('Cashier'))}</th>
        <th style="width:65px; text-align:center;">${_escape(tr('Method'))}</th>
        <th class="text-right">${_escape(tr('Total'))}</th>
        <th class="text-right">${_escape(tr('Paid'))}</th>
        <th class="text-right">${_escape(tr('Due'))}</th>
      </tr>
    </thead>
    <tbody>${invRows.toString()}</tbody>
  </table>
  '''}
</body>
</html>
''';
  }

  // ================= 7D. GENERIC TABULAR B&W REPORT =================
  static String generateTabularReportHtml({
    required BusinessSettings settings,
    required String title,
    required String subtitle,
    Map<String, String> summaryMetrics = const {},
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final now = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
    final kpisHtml = summaryMetrics.entries.map((e) => '''
          <div class="kpi">
            <div class="kpi-lbl">${_escape(tr(e.key))}</div>
            <div class="kpi-val">${_escape(e.value)}</div>
          </div>
        ''').join();
    final thHtml = headers.map((h) => '<th>${_escape(tr(h))}</th>').join();
    final trHtml = rows
        .map((r) =>
            '<tr>${r.map((cell) => '<td>${_escape(cell)}</td>').join()}</tr>')
        .join();

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr(title))} - ${_escape(settings.businessName)}</title>
  <style>
    @page { size: A4 portrait; margin: 12mm; }
    * { box-sizing: border-box; }
    body { font-family: 'Segoe UI', Tahoma, sans-serif; font-size: 11px; color: #000; background: #fff; margin: 0; padding: 0; }
    .header { display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 2px solid #000; padding-bottom: 8px; margin-bottom: 12px; }
    .title { font-size: 17px; font-weight: 900; text-transform: uppercase; }
    .kpi-row { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 12px; }
    .kpi { flex: 1; min-width: 120px; border: 1.5px solid #000; padding: 7px 10px; background: #fff; }
    .kpi-lbl { font-size: 9px; font-weight: bold; text-transform: uppercase; color: #333; }
    .kpi-val { font-size: 13px; font-weight: 900; margin-top: 2px; }
    table { width: 100%; border-collapse: collapse; margin-top: 6px; }
    th { background: #f3f4f6; color: #000; border: 1px solid #000; padding: 6px 7px; font-size: 10px; font-weight: 800; text-align: start; text-transform: uppercase; }
    td { border: 1px solid #bbb; padding: 5px 7px; font-size: 10.5px; color: #000; }
    @media print { body { margin: 0; } }
  </style>
</head>
<body>
  <div class="header">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 40)}
      <div>
        <div class="title">${_escape(settings.businessName)}</div>
        <div style="font-size:11px; font-weight:bold;">${_escape(tr(title))}</div>
        <div style="font-size:10.5px; color:#333;">${_escape(settings.branchName)} &bull; ${_escape(subtitle)}</div>
      </div>
    </div>
    <div style="font-size:10px; text-align:end;">${_escape(tr('GENERATED'))}: $now</div>
  </div>
  ${summaryMetrics.isNotEmpty ? '<div class="kpi-row">$kpisHtml</div>' : ''}
  ${rows.isEmpty ? '<p style="font-size:11px; color:#333;">${_escape(tr('No records found for this period.'))}</p>' : '''
  <table>
    <thead><tr>$thHtml</tr></thead>
    <tbody>$trHtml</tbody>
  </table>
  '''}
</body>
</html>
''';
  }

  // ================= 8. PRODUCT SPECIFICATION & DETAIL SHEET =================
  static String generateProductDetailHtml({
    required Product product,
    required BusinessSettings settings,
    List<ProductVariation> variations = const [],
    double totalSold = 0.0,
    double totalTransferred = 0.0,
    double totalAdjusted = 0.0,
    bool canViewCost = true,
  }) {
    String tr(String key) => PosLocalization.tr(key, settings: settings);
    final cur =
        settings.currencySymbol.isNotEmpty ? settings.currencySymbol : 'Rs';
    final p = product;
    final margin = p.purchasePrice > 0
        ? (((p.sellingPrice - p.purchasePrice) / p.purchasePrice) * 100)
        : 0.0;
    final locationName = settings.businessName.isNotEmpty
        ? settings.businessName
        : 'Main Branch HQ';

    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(tr('Product Details'))} - ${_escape(p.name)}</title>
  <style>
    @page { size: A4 portrait; margin: 12mm; }
    body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; font-size: 12px; color: #1e293b; margin: 0; padding: 0; line-height: 1.4; }
    .header { border-bottom: 2px solid #10b981; padding-bottom: 12px; margin-bottom: 16px; display: flex; justify-content: space-between; align-items: flex-start; }
    .title { font-size: 20px; font-weight: 800; color: #0f172a; margin: 0; }
    .subtitle { font-size: 12px; color: #64748b; margin-top: 4px; }
    .meta-box { display: flex; justify-content: space-between; gap: 20px; margin-bottom: 20px; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 8px; padding: 14px; }
    .meta-col { flex: 1; }
    .meta-row { margin-bottom: 6px; font-size: 12px; }
    .meta-label { font-weight: 700; color: #0f172a; }
    .meta-val { color: #475569; }
    table { width: 100%; border-collapse: collapse; margin-top: 14px; margin-bottom: 22px; }
    th { background: #10b981; color: #ffffff; padding: 8px 10px; font-size: 11px; text-align: start; font-weight: 700; }
    td { padding: 8px 10px; border: 1px solid #e2e8f0; font-size: 11.5px; }
    .section-title { font-size: 14px; font-weight: 700; color: #0f172a; margin-top: 16px; margin-bottom: 6px; }
    .text-right { text-align: right; }
    .bold { font-weight: 700; }
    @media print { body { margin: 0; } }
  </style>
  <script>
    window.addEventListener('load', function() { setTimeout(function() { window.print(); }, 250); });
  </script>
</head>
<body>
  <div class="header">
    <div style="display: flex; align-items: center;">
      ${_htmlLogoTag(settings, size: 42)}
      <div>
        <h1 class="title">${_escape(p.name)}</h1>
        <div class="subtitle">${_escape(settings.businessName)} &bull; ${_escape(tr('Product Specification Sheet'))}</div>
      </div>
    </div>
    <div style="text-align: end; font-size: 11px; color: #64748b;">
      <div>${_escape(tr('Printed'))}: ${DateFormat('dd/MM/yyyy hh:mm a').format(DateTime.now())}</div>
      <div>${_escape(tr('Status'))}: ${_escape(tr('Active'))}</div>
    </div>
  </div>

  <div class="meta-box">
    <div class="meta-col">
      <div class="meta-row"><span class="meta-label">${_escape(tr('SKU'))}:</span> <span class="meta-val">${_escape(p.sku)}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Brand'))}:</span> <span class="meta-val">${_escape(p.brandName.isNotEmpty ? p.brandName : tr('Standard'))}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Unit'))}:</span> <span class="meta-val">${_escape(p.unit)}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Barcode Type'))}:</span> <span class="meta-val">${_escape(p.barcodeType)}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Available in locations'))}:</span> <span class="meta-val">${_escape(locationName)}</span></div>
    </div>
    <div class="meta-col">
      <div class="meta-row"><span class="meta-label">${_escape(tr('Category'))}:</span> <span class="meta-val">${_escape(p.categoryName)}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Sub category'))}:</span> <span class="meta-val">${_escape(tr('None'))}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Manage Stock?'))}:</span> <span class="meta-val">${p.manageStock ? _escape(tr('Yes')) : _escape(tr('No'))}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Alert quantity'))}:</span> <span class="meta-val">${p.alertQuantity.toStringAsFixed(4)}</span></div>
    </div>
    <div class="meta-col">
      <div class="meta-row"><span class="meta-label">${_escape(tr('Expires in'))}:</span> <span class="meta-val">${_escape(p.expiryDate?.isNotEmpty == true ? p.expiryDate! : tr('Not Applicable'))}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Applicable Tax'))}:</span> <span class="meta-val">${_escape(tr('None'))}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Selling Price Tax Type'))}:</span> <span class="meta-val">${_escape(tr('Exclusive'))}</span></div>
      <div class="meta-row"><span class="meta-label">${_escape(tr('Product Type'))}:</span> <span class="meta-val">${p.isVariable ? _escape(tr('Variable')) : _escape(tr('Single'))}</span></div>
    </div>
  </div>

  <div class="section-title">${_escape(tr('Pricing & Margins'))}</div>
  <table>
    <thead>
      <tr>
        <th>${_escape(tr('Default Purchase Price (Exc. tax)'))}</th>
        <th>${_escape(tr('Default Purchase Price (Inc. tax)'))}</th>
        <th>${_escape(tr('Margin (%)'))}</th>
        <th>${_escape(tr('Default Selling Price (Exc. tax)'))}</th>
        <th>${_escape(tr('Default Selling Price (Inc. tax)'))}</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td>${canViewCost ? CurrencyFormatter.exact((p.purchasePrice).toDouble(), currency: cur) : '••••••'}</td>
        <td>${canViewCost ? CurrencyFormatter.exact((p.purchasePrice).toDouble(), currency: cur) : '••••••'}</td>
        <td>${canViewCost ? '${margin.toStringAsFixed(2)}%' : '••••••'}</td>
        <td class="bold">${CurrencyFormatter.exact((p.sellingPrice).toDouble(), currency: cur)}</td>
        <td class="bold">${CurrencyFormatter.exact((p.sellingPrice).toDouble(), currency: cur)}</td>
      </tr>
      ${variations.map((v) {
      final vMargin = v.purchasePrice > 0
          ? (((v.sellingPrice - v.purchasePrice) / v.purchasePrice) * 100)
          : 0.0;
      return '''
        <tr>
          <td>${canViewCost ? CurrencyFormatter.exact((v.purchasePrice).toDouble(), currency: cur) : '••••••'}</td>
          <td>${canViewCost ? CurrencyFormatter.exact((v.purchasePrice).toDouble(), currency: cur) : '••••••'}</td>
          <td>${canViewCost ? '${vMargin.toStringAsFixed(2)}%' : '••••••'}</td>
          <td class="bold">${CurrencyFormatter.exact((v.sellingPrice).toDouble(), currency: cur)}</td>
          <td class="bold">${CurrencyFormatter.exact((v.sellingPrice).toDouble(), currency: cur)}</td>
        </tr>
        ''';
    }).join()}
    </tbody>
  </table>

  <div class="section-title">${_escape(tr('Product Stock Details'))}</div>
  <table>
    <thead>
      <tr>
        <th>${_escape(tr('SKU'))}</th>
        <th>${_escape(tr('Product'))}</th>
        <th>${_escape(tr('Location'))}</th>
        <th>${_escape(tr('Unit Price'))}</th>
        <th>${_escape(tr('Current stock'))}</th>
        <th>${_escape(tr('Current Stock Value'))}</th>
        <th>${_escape(tr('Total unit sold'))}</th>
        <th>${_escape(tr('Total Unit Transfered'))}</th>
        <th>${_escape(tr('Total Unit Adjusted'))}</th>
      </tr>
    </thead>
    <tbody>
      <tr>
        <td>${_escape(p.sku)}</td>
        <td class="bold">${_escape(p.name)}</td>
        <td>${_escape(locationName)}</td>
        <td>${CurrencyFormatter.exact((p.sellingPrice).toDouble(), currency: cur)}</td>
        <td class="bold">${p.stockQuantity.toStringAsFixed(2)} ${p.unit}</td>
        <td class="bold">${CurrencyFormatter.exact(((p.stockQuantity * p.sellingPrice)).toDouble(), currency: cur)}</td>
        <td>${totalSold.toStringAsFixed(2)} ${p.unit}</td>
        <td>${totalTransferred.toStringAsFixed(2)} ${p.unit}</td>
        <td>${totalAdjusted.toStringAsFixed(2)} ${p.unit}</td>
      </tr>
      ${variations.map((v) {
      return '''
        <tr>
          <td>${_escape(v.subSku)}</td>
          <td class="bold">${_escape(p.name)} - ${_escape(v.name)}</td>
          <td>${_escape(locationName)}</td>
          <td>${CurrencyFormatter.exact((v.sellingPrice).toDouble(), currency: cur)}</td>
          <td class="bold">${v.stockQuantity.toStringAsFixed(2)} ${p.unit}</td>
          <td class="bold">${CurrencyFormatter.exact(((v.stockQuantity * v.sellingPrice)).toDouble(), currency: cur)}</td>
          <td>—</td>
          <td>—</td>
          <td>—</td>
        </tr>
        ''';
    }).join()}
    </tbody>
  </table>
</body>
</html>
''';
  }

  static String _escape(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String _formatDateTime(String? raw, [BusinessSettings? settings]) {
    final activeSettings = settings ?? PosLocalization.currentSettings;
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now();
      return activeSettings != null
          ? activeSettings.formatDateTime(now)
          : DateFormat('dd/MM/yyyy, hh:mm a').format(now);
    }
    try {
      final normalized =
          raw.contains('T') ? raw : raw.trim().replaceFirst(' ', 'T');
      final dt = DateTime.parse(normalized);
      return activeSettings != null
          ? activeSettings.formatDateTime(dt)
          : DateFormat('dd/MM/yyyy, hh:mm a').format(dt);
    } catch (e, st) {
      AppLogger.warning('PrintService',
          'Invalid date format "$raw", rendering raw string', e, st);
      return raw;
    }
  }

  static String _localizedLedgerLabel(
    String key, {
    required bool enableSecondary,
    required String secondaryLanguage,
    String? primaryLanguage,
  }) {
    final primary = (primaryLanguage ?? 'en').toLowerCase().trim();
    if (primary != 'en') {
      // Primary is NOT English: return purely the primary translation without English
      switch (primary) {
        case 'ur':
          switch (key) {
            case 'prev_balance':
              return 'سابقہ بقایا';
            case 'current_invoice':
              return 'موجودہ بل';
            case 'received_today':
              return 'آج وصولی';
            case 'net_closing':
              return 'کل واجب الادا کھاتہ';
            case 'customer':
              return 'کسٹمر';
            case 'supplier':
              return 'سپلائر';
            case 'account_status':
              return 'کھاتہ کی صورتحال';
            case 'opening_balance':
              return 'ابتدائی بقایا';
            case 'total_invoices':
              return 'کل بلز (ڈاک)';
            case 'total_purchases':
              return 'کل خریداری (جمع)';
            case 'total_received':
              return 'کل وصولی (جمع)';
            case 'total_payments':
              return 'کل ادائیگیاں (ڈاک)';
            case 'net_balance':
              return 'کل واجب الادا بیلنس';
            case 'date_time':
              return 'تاریخ و وقت';
            case 'ref':
              return 'سند نمبر';
            case 'type':
              return 'قسم';
            case 'narration':
              return 'تفصیلات و اندراج';
            case 'debit':
              return 'بنام (Dr)';
            case 'credit':
              return 'جمع (Cr)';
            case 'balance':
              return 'بقایا';
            case 'totals':
              return 'میزان کل:';
            case 'prepared_by':
              return 'تیار کنندہ';
            case 'audited_by':
              return 'تصدیق کنندہ';
            case 'party_sign':
              return 'دستخط گاہک / پارٹی';
            default:
              return key;
          }
        case 'fa':
          switch (key) {
            case 'prev_balance':
              return 'مانده قبلی';
            case 'current_invoice':
              return 'فاکتور جاری';
            case 'received_today':
              return 'دریافتی امروز';
            case 'net_closing':
              return 'مانده نهایی حساب';
            case 'customer':
              return 'مشتری';
            case 'supplier':
              return 'تامین‌کننده';
            case 'account_status':
              return 'وضعیت حساب';
            case 'opening_balance':
              return 'مانده پیشین';
            case 'total_invoices':
              return 'کل فاکتورها (بدهکار)';
            case 'total_purchases':
              return 'کل خریدها (بستانکار)';
            case 'total_received':
              return 'کل دریافتی (بستانکار)';
            case 'total_payments':
              return 'کل پرداختی (بدهکار)';
            case 'net_balance':
              return 'مانده پایانی';
            case 'date_time':
              return 'تاریخ و زمان';
            case 'ref':
              return 'شماره سند';
            case 'type':
              return 'نوع سند';
            case 'narration':
              return 'شرح سند';
            case 'debit':
              return 'بدهکار (Dr)';
            case 'credit':
              return 'بستانکار (Cr)';
            case 'balance':
              return 'مانده';
            case 'totals':
              return 'جمع کل:';
            case 'prepared_by':
              return 'تنظیم‌کننده';
            case 'audited_by':
              return 'تأییدکننده';
            case 'party_sign':
              return 'امضای طرف حساب';
            default:
              return key;
          }
        case 'ar':
          switch (key) {
            case 'prev_balance':
              return 'الرصيد السابق';
            case 'current_invoice':
              return 'الفاتورة الحالية';
            case 'received_today':
              return 'المستلم اليوم';
            case 'net_closing':
              return 'الرصيد النهائي';
            case 'customer':
              return 'العميل';
            case 'supplier':
              return 'المورد';
            case 'account_status':
              return 'حالة الحساب';
            case 'opening_balance':
              return 'الرصيد الافتتاحي';
            case 'total_invoices':
              return 'إجمالي الفواتير (مدين)';
            case 'total_purchases':
              return 'إجمالي المشتريات (دائن)';
            case 'total_received':
              return 'إجمالي المقبوضات (دائن)';
            case 'total_payments':
              return 'إجمالي المدفوعات (مدين)';
            case 'net_balance':
              return 'الرصيد الختامي';
            case 'date_time':
              return 'التاريخ والوقت';
            case 'ref':
              return 'رقم السند';
            case 'type':
              return 'النوع';
            case 'narration':
              return 'البيان والتفاصيل';
            case 'debit':
              return 'مدين (Dr)';
            case 'credit':
              return 'دائن (Cr)';
            case 'balance':
              return 'الرصيد';
            case 'totals':
              return 'الإجمالي:';
            case 'prepared_by':
              return 'إعداد بواسطة';
            case 'audited_by':
              return 'مراجعة وتدقيق';
            case 'party_sign':
              return 'توقيع العميل / الطرف';
            default:
              return key;
          }
        default:
          return PosLocalization.tr(key, primaryOverride: primary);
      }
    }

    if (!enableSecondary) {
      switch (key) {
        case 'prev_balance':
          return 'PREVIOUS BALANCE';
        case 'current_invoice':
          return 'CURRENT INVOICE';
        case 'received_today':
          return 'RECEIVED TODAY';
        case 'net_closing':
          return 'NET CLOSING KHATA';
        case 'customer':
          return 'CUSTOMER';
        case 'supplier':
          return 'SUPPLIER';
        case 'account_status':
          return 'ACCOUNT STATUS';
        case 'opening_balance':
          return 'Opening Balance';
        case 'total_invoices':
          return 'Total Invoices (Dr)';
        case 'total_purchases':
          return 'Total Purchases (Cr)';
        case 'total_received':
          return 'Total Received (Cr)';
        case 'total_payments':
          return 'Total Payments (Dr)';
        case 'net_balance':
          return 'Net Closing Balance';
        case 'date_time':
          return 'Date & Time';
        case 'ref':
          return 'Ref #';
        case 'type':
          return 'Type';
        case 'narration':
          return 'Narration & Details';
        case 'debit':
          return 'Debit (Dr)';
        case 'credit':
          return 'Credit (Cr)';
        case 'balance':
          return 'Balance';
        case 'totals':
          return 'TOTALS:';
        case 'prepared_by':
          return 'Prepared By';
        case 'audited_by':
          return 'Audited & Verified By';
        case 'party_sign':
          return 'Customer / Party Signature';
        default:
          return key;
      }
    }
    final sec = secondaryLanguage.toLowerCase().trim();
    if (sec == 'fa') {
      switch (key) {
        case 'prev_balance':
          return 'PREVIOUS BALANCE (مانده قبلی)';
        case 'current_invoice':
          return 'CURRENT INVOICE (فاکتور جاری)';
        case 'received_today':
          return 'RECEIVED TODAY (دریافتی امروز)';
        case 'net_closing':
          return 'NET CLOSING KHATA (مانده نهایی)';
        case 'customer':
          return 'CUSTOMER / مشتری';
        case 'supplier':
          return 'SUPPLIER / تامین‌کننده';
        case 'account_status':
          return 'ACCOUNT STATUS • وضعیت حساب';
        case 'opening_balance':
          return 'Opening Balance / مانده پیشین';
        case 'total_invoices':
          return 'Total Invoices (Dr) / کل فاکتورها';
        case 'total_purchases':
          return 'Total Purchases (Cr) / کل خریدها';
        case 'total_received':
          return 'Total Received (Cr) / کل دریافتی';
        case 'total_payments':
          return 'Total Payments (Dr) / کل پرداختی';
        case 'net_balance':
          return 'Net Closing Balance / مانده پایانی';
        case 'date_time':
          return 'Date & Time / تاریخ';
        case 'ref':
          return 'Ref # / شماره سند';
        case 'type':
          return 'Type / نوع';
        case 'narration':
          return 'Narration & Details / شرح سند';
        case 'debit':
          return 'Debit (Dr) / بدهکار';
        case 'credit':
          return 'Credit (Cr) / بستانکار';
        case 'balance':
          return 'Balance / مانده';
        case 'totals':
          return 'TOTALS / جمع کل:';
        case 'prepared_by':
          return 'Prepared By (تنظیم کننده)';
        case 'audited_by':
          return 'Audited & Verified By (تأیید کننده)';
        case 'party_sign':
          return 'Customer / Party Signature (امضای طرف حساب)';
        default:
          return key;
      }
    } else if (sec == 'ps') {
      switch (key) {
        case 'prev_balance':
          return 'PREVIOUS BALANCE (پخوانی باقی)';
        case 'current_invoice':
          return 'CURRENT INVOICE (اوسنی بل)';
        case 'received_today':
          return 'RECEIVED TODAY (نن ترلاسه شوی)';
        case 'net_closing':
          return 'NET CLOSING KHATA (ټول واجب الادا)';
        case 'customer':
          return 'CUSTOMER / پېرودونکی';
        case 'supplier':
          return 'SUPPLIER / درمل پلورونکی';
        case 'account_status':
          return 'ACCOUNT STATUS • د حساب حالت';
        case 'opening_balance':
          return 'Opening Balance / پخوانی بیلانس';
        case 'total_invoices':
          return 'Total Invoices (Dr) / ټول بلونه';
        case 'total_purchases':
          return 'Total Purchases (Cr) / ټولې پېرودنې';
        case 'total_received':
          return 'Total Received (Cr) / ټول ترلاسه شوي';
        case 'total_payments':
          return 'Total Payments (Dr) / ټولې تادیات';
        case 'net_balance':
          return 'Net Closing Balance / خالص باقی';
        case 'date_time':
          return 'Date & Time / نېټه';
        case 'ref':
          return 'Ref # / سند نمبر';
        case 'type':
          return 'Type / ډول';
        case 'narration':
          return 'Narration & Details / د توکو تفصیل';
        case 'debit':
          return 'Debit (Dr) / نام';
        case 'credit':
          return 'Credit (Cr) / جمع';
        case 'balance':
          return 'Balance / باقی';
        case 'totals':
          return 'TOTALS / ټول میزان:';
        case 'prepared_by':
          return 'Prepared By (جوړوونکی)';
        case 'audited_by':
          return 'Audited & Verified By (تصدیق کوونکی)';
        case 'party_sign':
          return 'Customer / Party Signature (د پېرودونکي لاسلیک)';
        default:
          return key;
      }
    } else if (sec == 'es') {
      switch (key) {
        case 'prev_balance':
          return 'PREVIOUS BALANCE (Saldo Anterior)';
        case 'current_invoice':
          return 'CURRENT INVOICE (Factura Actual)';
        case 'received_today':
          return 'RECEIVED TODAY (Cobrado Hoy)';
        case 'net_closing':
          return 'NET CLOSING KHATA (Saldo Final)';
        case 'customer':
          return 'CUSTOMER / Cliente';
        case 'supplier':
          return 'SUPPLIER / Proveedor';
        case 'account_status':
          return 'ACCOUNT STATUS • Estado de Cuenta';
        case 'opening_balance':
          return 'Opening Balance / Saldo Inicial';
        case 'total_invoices':
          return 'Total Invoices (Dr) / Total Facturas';
        case 'total_purchases':
          return 'Total Purchases (Cr) / Total Compras';
        case 'total_received':
          return 'Total Received (Cr) / Total Cobrado';
        case 'total_payments':
          return 'Total Payments (Dr) / Total Pagado';
        case 'net_balance':
          return 'Net Closing Balance / Saldo Neto';
        case 'date_time':
          return 'Date & Time / Fecha y Hora';
        case 'ref':
          return 'Ref # / N° Ref';
        case 'type':
          return 'Type / Tipo';
        case 'narration':
          return 'Narration & Details / Detalle';
        case 'debit':
          return 'Debit (Dr) / Débito';
        case 'credit':
          return 'Credit (Cr) / Crédito';
        case 'balance':
          return 'Balance / Saldo';
        case 'totals':
          return 'TOTALS / Totales:';
        case 'prepared_by':
          return 'Prepared By (Elaborado Por)';
        case 'audited_by':
          return 'Audited & Verified By (Auditado Por)';
        case 'party_sign':
          return 'Customer / Party Signature (Firma del Cliente)';
        default:
          return key;
      }
    } else if (sec == 'nl') {
      switch (key) {
        case 'prev_balance':
          return 'PREVIOUS BALANCE (Vorig Saldo)';
        case 'current_invoice':
          return 'CURRENT INVOICE (Huidige Factuur)';
        case 'received_today':
          return 'RECEIVED TODAY (Vandaag Ontvangen)';
        case 'net_closing':
          return 'NET CLOSING KHATA (Eindsaldo)';
        case 'customer':
          return 'CUSTOMER / Klant';
        case 'supplier':
          return 'SUPPLIER / Leverancier';
        case 'account_status':
          return 'ACCOUNT STATUS • Rekeningstatus';
        case 'opening_balance':
          return 'Opening Balance / Beginsaldo';
        case 'total_invoices':
          return 'Total Invoices (Dr) / Totaal Facturen';
        case 'total_purchases':
          return 'Total Purchases (Cr) / Totaal Inkopen';
        case 'total_received':
          return 'Total Received (Cr) / Totaal Ontvangen';
        case 'total_payments':
          return 'Total Payments (Dr) / Totaal Betaald';
        case 'net_balance':
          return 'Net Closing Balance / Netto Eindsaldo';
        case 'date_time':
          return 'Date & Time / Datum & Tijd';
        case 'ref':
          return 'Ref # / Ref Nr';
        case 'type':
          return 'Type / Type';
        case 'narration':
          return 'Narration & Details / Omschrijving';
        case 'debit':
          return 'Debit (Dr) / Debet';
        case 'credit':
          return 'Credit (Cr) / Credit';
        case 'balance':
          return 'Balance / Saldo';
        case 'totals':
          return 'TOTALS / Totalen:';
        case 'prepared_by':
          return 'Prepared By (Opgesteld Door)';
        case 'audited_by':
          return 'Audited & Verified By (Gecontroleerd Door)';
        case 'party_sign':
          return 'Customer / Party Signature (Handtekening Klant)';
        default:
          return key;
      }
    }
    // Default: Urdu
    switch (key) {
      case 'prev_balance':
        return 'PREVIOUS BALANCE (پچھلا بقایا)';
      case 'current_invoice':
        return 'CURRENT INVOICE (موجودہ بل)';
      case 'received_today':
        return 'RECEIVED TODAY (آج وصولی)';
      case 'net_closing':
        return 'NET CLOSING KHATA (کل واجب الادا)';
      case 'customer':
        return 'CUSTOMER / کھاتہ دار گاہک';
      case 'supplier':
        return 'SUPPLIER / وینڈر یا سپلائر';
      case 'account_status':
        return 'ACCOUNT STATUS • کھاتہ کی حیثیت';
      case 'opening_balance':
        return 'Opening Balance / سابقہ بقایا';
      case 'total_invoices':
        return 'Total Invoices (Dr) / بنام کل مال';
      case 'total_purchases':
        return 'Total Purchases (Cr) / کل خریداری';
      case 'total_received':
        return 'Total Received (Cr) / جمع کل وصولی';
      case 'total_payments':
        return 'Total Payments (Dr) / کل ادا شدہ';
      case 'net_balance':
        return 'Net Closing Balance / خالص بقایا رقم';
      case 'date_time':
        return 'Date & Time / تاریخ';
      case 'ref':
        return 'Ref # / واؤچر';
      case 'type':
        return 'Type / قسم';
      case 'narration':
        return 'Narration & Details / مال کی تفصیل';
      case 'debit':
        return 'Debit (Dr) / بنام';
      case 'credit':
        return 'Credit (Cr) / جمع';
      case 'balance':
        return 'Balance / بقایا';
      case 'totals':
        return 'TOTALS / کل میزان:';
      case 'prepared_by':
        return 'Prepared By (تیار کنندہ / اکاؤنٹنٹ)';
      case 'audited_by':
        return 'Audited & Verified By (تصدیق کنندہ)';
      case 'party_sign':
        return 'Customer / Party Signature (دستخط کھاتہ دار)';
      default:
        return key;
    }
  }

  /// Sample Purchase Voucher / PO HTML for the Document Customization Studio.
  static String generatePurchaseVoucherPreviewHtml({
    required BusinessSettings settings,
    String? paperSizeOverride,
  }) {
    final cfg = settings.printConfig;
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final cur = settings.currencySymbol;
    final heading = cfg.headingFor(PrintableDocType.purchase, settings);
    final footer = cfg.footerFor(PrintableDocType.purchase, settings);
    final paper = (paperSizeOverride ??
            cfg.paperSizeFor(PrintableDocType.purchase, settings))
        .toLowerCase();
    final pageSpec = paper == 'a5' ? 'A5 portrait' : 'A4 portrait';
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(heading)}</title>
  <style>
    @page { size: $pageSpec; margin: ${cfg.marginMm.toStringAsFixed(1)}mm; }
    body { font-family: $cssFont; font-size: ${cfg.baseFontSize.toStringAsFixed(1)}pt; color: #0f172a; margin: 0; }
    table { width: 100%; border-collapse: collapse; margin-top: 12px; }
    th { background: ${cfg.accentColorHex}; color: #fff; padding: 6px; font-size: 9.5pt; text-align: left; }
    td { padding: 6px; border-bottom: 1px solid #cbd5e1; }
  </style>
</head>
<body>
  <div style="text-align: ${cfg.headerAlignment}; border-bottom: 2px solid ${cfg.accentColorHex}; padding-bottom: 10px;">
    ${_htmlLogoTag(settings, size: cfg.logoHeightPx, centered: cfg.headerAlignment == 'center', respectReceiptToggle: true)}
    <h2 style="margin: 4px 0; color: ${cfg.accentColorHex};">${_escape(settings.businessName)}</h2>
    <div style="font-weight: 800; letter-spacing: 0.8px;">${_escape(heading)}</div>
    ${cfg.showStoreAddress ? '<div style="font-size: 9pt; color: #475569;">${_escape(settings.branchName)} &bull; ${_escape(settings.address)}</div>' : ''}
    ${cfg.showStorePhone && settings.phone.isNotEmpty ? '<div style="font-size: 9pt;">${_escape(PosLocalization.tr('Ph', settings: settings))}: ${_escape(settings.phone)}</div>' : ''}
  </div>
  <div style="margin-top: 10px; padding: 8px; background: #f8fafc; border: 1px solid #cbd5e1;">
    <strong>${_escape(PosLocalization.tr('Supplier', settings: settings))}:</strong> Apex Wholesale Traders &nbsp;|&nbsp; <strong>${_escape(PosLocalization.tr('PO / Ref No', settings: settings))}:</strong> PO-2026-108
    ${cfg.showRepresentativeName ? '<br><strong>${_escape(PosLocalization.tr('DELIVERED BY', settings: settings))}:</strong> Imran (Driver / Supplier Rep)' : ''}
  </div>
  <table>
    <thead><tr><th>#</th><th>${_escape(PosLocalization.tr('Item Description', settings: settings))}</th><th>${_escape(PosLocalization.tr('Qty', settings: settings))}</th><th style="text-align:right;">${_escape(PosLocalization.tr('Unit Cost', settings: settings))}</th><th style="text-align:right;">${_escape(PosLocalization.tr('Total', settings: settings))}</th></tr></thead>
    <tbody>
      <tr><td>1</td><td>Inverex Nitrox 5KW Hybrid Inverter</td><td>2</td><td style="text-align:right;">${CurrencyFormatter.exact(185000, currency: cur)}</td><td style="text-align:right;">${CurrencyFormatter.exact(370000, currency: cur)}</td></tr>
      <tr><td>2</td><td>Longi Hi-MO6 580W Solar Panel</td><td>10</td><td style="text-align:right;">${CurrencyFormatter.exact(21500, currency: cur)}</td><td style="text-align:right;">${CurrencyFormatter.exact(215000, currency: cur)}</td></tr>
    </tbody>
  </table>
  <div style="text-align:right; font-weight: 900; font-size: 12pt; margin-top: 10px;">${_escape(PosLocalization.tr('NET PAYABLE', settings: settings))}: ${CurrencyFormatter.exact(585000, currency: cur)}</div>
  <div style="margin-top: 18px; font-size: 9.5pt; color: #475569;">${_escape(footer)}</div>
  ${cfg.showSignatureLine ? '<div style="margin-top: 28px; display:flex; justify-content:space-between;"><div style="border-top:1px solid #000; width:180px; text-align:center; padding-top:4px; font-size:9pt;">${_escape(cfg.signatureLabel)}</div><div style="border-top:1px solid #000; width:180px; text-align:center; padding-top:4px; font-size:9pt;">${_escape(PosLocalization.tr('Store Officer', settings: settings))}</div></div>' : ''}
</body>
</html>
''';
  }

  /// Sample Payment / Khata Recovery Receipt HTML for the Document Customization Studio.
  static String generatePaymentReceiptPreviewHtml({
    required BusinessSettings settings,
    String? paperSizeOverride,
  }) {
    final cfg = settings.printConfig;
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final cur = settings.currencySymbol;
    final heading = cfg.headingFor(PrintableDocType.paymentReceipt, settings);
    final footer = cfg.footerFor(PrintableDocType.paymentReceipt, settings);
    final paper = (paperSizeOverride ??
            cfg.paperSizeFor(PrintableDocType.paymentReceipt, settings))
        .toLowerCase();
    final isThermal = paper.contains('80') || paper.contains('58');
    final maxW = paper.contains('58') ? '54mm' : (isThermal ? '76mm' : '180mm');
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(heading)}</title>
  <style>
    body { font-family: $cssFont; font-size: ${cfg.baseFontSize.toStringAsFixed(1)}pt; color: #0f172a; margin: 0; }
    .wrap { max-width: $maxW; margin: 0 auto; padding: 8px; border: 1px dashed #94a3b8; }
  </style>
</head>
<body>
  <div class="wrap">
    <div style="text-align: ${cfg.headerAlignment}; border-bottom: 1px dashed #64748b; padding-bottom: 6px;">
      ${_htmlLogoTag(settings, size: cfg.logoHeightPx, centered: cfg.headerAlignment == 'center', respectReceiptToggle: true)}
      <div style="font-weight: 900; font-size: 13pt; color: ${cfg.accentColorHex};">${_escape(settings.businessName)}</div>
      <div style="font-weight: 800; color: ${cfg.accentColorHex};">${_escape(heading)}</div>
      ${cfg.showStorePhone && settings.phone.isNotEmpty ? '<div style="font-size: 9pt;">${_escape(PosLocalization.tr('Ph', settings: settings))}: ${_escape(settings.phone)}</div>' : ''}
    </div>
    <div style="margin-top: 8px; font-size: 9.5pt;">
      <div><strong>${_escape(PosLocalization.tr('Receipt #', settings: settings))}:</strong> PAY-2026-091</div>
      <div><strong>${_escape(PosLocalization.tr('Party', settings: settings))}:</strong> Al-Madina Traders</div>
      ${cfg.showPartyPhone ? '<div><strong>${_escape(PosLocalization.tr('Phone', settings: settings))}:</strong> 0300-1234567</div>' : ''}
      ${cfg.showRepresentativeName ? '<div><strong>${_escape(PosLocalization.tr('Salesman / Handover', settings: settings))}:</strong> Tariq Mehmood</div>' : ''}
      ${cfg.showPaymentDetails ? '<div><strong>${_escape(PosLocalization.tr('Method', settings: settings))}:</strong> Cash Drawer</div>' : ''}
    </div>
    <div style="margin: 10px 0; padding: 8px; background: #f8fafc; border: 1px solid ${cfg.accentColorHex}; text-align: center;">
      <div style="font-size: 9pt; color: #475569;">${_escape(PosLocalization.tr('AMOUNT RECEIVED', settings: settings))}</div>
      <div style="font-size: 14pt; font-weight: 900; color: ${cfg.accentColorHex};">${CurrencyFormatter.exact(25000, currency: cur)}</div>
      <div style="font-size: 9pt;">${_escape(PosLocalization.tr('Remaining Khata Due', settings: settings))}: ${CurrencyFormatter.exact(14500, currency: cur)}</div>
    </div>
    <div style="text-align:center; font-size: 9pt; color: #475569;">${_escape(footer)}</div>
    ${cfg.showSignatureLine ? '<div style="margin-top: 18px; border-top: 1px dashed #334155; padding-top: 4px; text-align: center; font-size: 9pt;">${_escape(cfg.signatureLabel)}</div>' : ''}
  </div>
</body>
</html>
''';
  }

  /// Sample Return / Credit-Debit Note HTML for the Document Customization Studio.
  static String generateReturnNotePreviewHtml({
    required BusinessSettings settings,
    String? paperSizeOverride,
  }) {
    final cfg = settings.printConfig;
    final cssFont = UrduFontService.cssFontFamilyFor(settings);
    final cur = settings.currencySymbol;
    final heading = cfg.headingFor(PrintableDocType.returnNote, settings);
    final footer = cfg.footerFor(PrintableDocType.returnNote, settings);
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>${_escape(heading)}</title>
  <style>
    body { font-family: $cssFont; font-size: ${cfg.baseFontSize.toStringAsFixed(1)}pt; color: #0f172a; margin: 12px; }
    table { width: 100%; border-collapse: collapse; margin-top: 10px; }
    th { background: ${cfg.accentColorHex}; color: #fff; padding: 6px; text-align: left; }
    td { padding: 6px; border-bottom: 1px solid #cbd5e1; }
  </style>
</head>
<body>
  <div style="text-align: ${cfg.headerAlignment}; border-bottom: 2px solid ${cfg.accentColorHex}; padding-bottom: 8px;">
    ${_htmlLogoTag(settings, size: cfg.logoHeightPx, centered: cfg.headerAlignment == 'center', respectReceiptToggle: true)}
    <h2 style="margin: 2px 0; color: ${cfg.accentColorHex};">${_escape(settings.businessName)}</h2>
    <div style="font-weight: 800;">${_escape(heading)}</div>
  </div>
  <div style="margin-top: 10px;"><strong>${_escape(PosLocalization.tr('Return Ref', settings: settings))}:</strong> RET-2026-019 &nbsp;|&nbsp; <strong>${_escape(PosLocalization.tr('Party', settings: settings))}:</strong> Al-Noor Electronics</div>
  <table>
    <thead><tr><th>${_escape(PosLocalization.tr('Returned Item', settings: settings))}</th><th>${_escape(PosLocalization.tr('Qty', settings: settings))}</th><th style="text-align:right;">${_escape(PosLocalization.tr('Unit Price', settings: settings))}</th><th style="text-align:right;">${_escape(PosLocalization.tr('Refund / Credit', settings: settings))}</th></tr></thead>
    <tbody>
      <tr><td>DC Circuit Breaker 63A</td><td>2</td><td style="text-align:right;">${CurrencyFormatter.exact(1250, currency: cur)}</td><td style="text-align:right;">${CurrencyFormatter.exact(2500, currency: cur)}</td></tr>
    </tbody>
  </table>
  <div style="text-align: right; font-weight: 900; margin-top: 10px;">${_escape(PosLocalization.tr('TOTAL CREDIT VALUE', settings: settings))}: ${CurrencyFormatter.exact(2500, currency: cur)}</div>
  <div style="margin-top: 14px; font-size: 9.5pt; color: #475569;">${_escape(footer)}</div>
  ${cfg.showSignatureLine ? '<div style="margin-top: 26px; border-top: 1px solid #000; width: 200px; padding-top: 4px; font-size: 9pt;">${_escape(cfg.signatureLabel)}</div>' : ''}
</body>
</html>
''';
  }
}
