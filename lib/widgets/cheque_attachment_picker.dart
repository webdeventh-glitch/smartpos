import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/models.dart';
import '../services/localization_service.dart';
import '../services/pdf_export_service.dart';
import '../services/regional_data_service.dart';
import 'app_toast.dart';

/// Returns true when [path] points to a supported raster image extension.
bool isChequeImagePath(String path) {
  final ext = p.extension(path).toLowerCase();
  return ext == '.png' ||
      ext == '.jpg' ||
      ext == '.jpeg' ||
      ext == '.webp' ||
      ext == '.bmp' ||
      ext == '.gif';
}

/// Opens a zoomable image preview or external-file launcher dialog for an attached cheque/document.
Future<void> showChequeAttachmentPreviewDialog(
  BuildContext context, {
  required String documentPath,
  BusinessSettings? settings,
  String title = '',
}) async {
  final cleanPath = documentPath.trim();
  if (cleanPath.isEmpty) return;
  final file = File(cleanPath);
  final exists = file.existsSync();
  final isImage = isChequeImagePath(cleanPath);
  final fileName = p.basename(cleanPath);
  final isDark = Theme.of(context).brightness == Brightness.dark;

  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    isImage ? Icons.image_outlined : Icons.description_outlined,
                    color: const Color(0xFF0038B8),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.isNotEmpty
                              ? title
                              : PosLocalization.tr(
                                  'Payment / Cheque Attachment',
                                  settings: settings),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          fileName,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: PosLocalization.tr('Close', settings: settings),
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: !exists
                    ? Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.broken_image_outlined,
                                size: 42, color: Colors.orange),
                            const SizedBox(height: 10),
                            Text(
                              PosLocalization.tr(
                                'Attachment file not found on this device.',
                                settings: settings,
                              ),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              cleanPath,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    : isImage
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF1F5F9),
                              child: InteractiveViewer(
                                minScale: 0.5,
                                maxScale: 4.0,
                                child: Image.file(
                                  file,
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ),
                          )
                        : Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.picture_as_pdf_outlined,
                                    size: 48, color: Color(0xFF0038B8)),
                                const SizedBox(height: 10),
                                Text(
                                  fileName,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (exists)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await PdfExportService.openPdfFile(file);
                        if (!ok && ctx.mounted) {
                          AppToast.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(PosLocalization.tr(
                                'Could not open attachment file.',
                                settings: settings,
                              )),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(
                          PosLocalization.tr('Open File', settings: settings)),
                    ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child:
                        Text(PosLocalization.tr('Close', settings: settings)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Optional cheque photo/scan picker with inline thumbnail & preview modal trigger.
class ChequeAttachmentPicker extends StatelessWidget {
  final String documentPath;
  final ValueChanged<String> onChanged;
  final BusinessSettings? settings;
  final String buttonLabel;
  final String previewTooltip;

  const ChequeAttachmentPicker({
    super.key,
    required this.documentPath,
    required this.onChanged,
    this.settings,
    this.buttonLabel = 'Attach Cheque Photo / Scan (Optional)',
    this.previewTooltip = 'Preview Cheque',
  });

  Future<void> _pickFile() async {
    final picked = await NativeFileHelper.pickPaymentDocument();
    if (picked != null && picked.trim().isNotEmpty) {
      onChanged(picked.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cleanPath = documentPath.trim();
    final hasFile = cleanPath.isNotEmpty;
    final file = hasFile ? File(cleanPath) : null;
    final exists = file != null && file.existsSync();
    final isImg = hasFile && isChequeImagePath(cleanPath);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: _pickFile,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              visualDensity: VisualDensity.compact,
              side: BorderSide(
                color:
                    isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8),
              ),
            ),
            icon: const Icon(Icons.add_a_photo_outlined, size: 15),
            label: Text(
              PosLocalization.tr(
                buttonLabel,
                settings: settings,
              ),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: !hasFile
                ? Text(
                    PosLocalization.tr('No file chosen', settings: settings),
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                    overflow: TextOverflow.ellipsis,
                  )
                : Row(
                    children: [
                      if (isImg && exists)
                        InkWell(
                          onTap: () => showChequeAttachmentPreviewDialog(
                            context,
                            documentPath: cleanPath,
                            settings: settings,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.file(
                              file,
                              width: 34,
                              height: 34,
                              fit: BoxFit.cover,
                            ),
                          ),
                        )
                      else
                        const Icon(Icons.attach_file_rounded,
                            size: 18, color: Color(0xFF059669)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p.basename(cleanPath),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color:
                                isDark ? Colors.white : const Color(0xFF065F46),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: PosLocalization.tr(previewTooltip,
                            settings: settings),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showChequeAttachmentPreviewDialog(
                          context,
                          documentPath: cleanPath,
                          settings: settings,
                        ),
                        icon: const Icon(Icons.visibility_outlined,
                            size: 18, color: Color(0xFF0038B8)),
                      ),
                      IconButton(
                        tooltip:
                            PosLocalization.tr('Remove', settings: settings),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => onChanged(''),
                        icon: const Icon(Icons.close_rounded,
                            size: 16, color: Colors.redAccent),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
