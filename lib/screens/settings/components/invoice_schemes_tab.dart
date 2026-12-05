import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/smart_menu_dropdown.dart';
import '../invoice_layouts_manager.dart';
import 'bill_customization_tab.dart';
import 'receipt_settings_controller.dart';

/// Invoice sequence schemes, multi-template invoice layouts manager, and
/// quick invoice layout design toggles tab (Tab 3 in SettingsScreen).
class InvoiceSchemesTab extends StatelessWidget {
  final BusinessSettings settings;
  final List<InvoiceScheme> schemes;
  final bool isLoading;
  final ReceiptSettingsController receiptController;
  final BusinessSettings Function() buildFullSnapshot;
  final Function(BusinessSettings) onSettingsUpdated;
  final VoidCallback onSchemesChanged;
  final String currencySymbol;
  final String currencyCode;

  const InvoiceSchemesTab({
    super.key,
    required this.settings,
    required this.schemes,
    required this.isLoading,
    required this.receiptController,
    required this.buildFullSnapshot,
    required this.onSettingsUpdated,
    required this.onSchemesChanged,
    required this.currencySymbol,
    required this.currencyCode,
  });

  Future<void> _showSchemeDialog(
    BuildContext context, {
    InvoiceScheme? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final prefixCtrl = TextEditingController(text: existing?.prefix ?? 'INV-');
    final startNumCtrl = TextEditingController(
      text: (existing?.startNumber ?? 1001).toString(),
    );
    final digitsCtrl = TextEditingController(
      text: (existing?.totalDigits ?? 4).toString(),
    );
    String schemeType = existing?.schemeType ?? 'blank';
    bool isDefault = existing?.isDefault ?? schemes.isEmpty;
    bool isSubmitting = false;
    String? nameError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Row(
            children: [
              const Icon(Icons.receipt_long, color: Color(0xFF0038B8)),
              const SizedBox(width: 8),
              Text(
                PosLocalization.tr(
                  existing == null
                      ? 'Add Invoice Scheme'
                      : 'Edit Invoice Scheme',
                  settings: settings,
                ),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  onChanged: (_) {
                    if (nameError != null) {
                      setDlgState(() => nameError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText:
                        PosLocalization.tr('Scheme Name *', settings: settings),
                    isDense: true,
                    errorText: nameError,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: prefixCtrl,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Prefix (e.g. INV-)',
                              settings: settings),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SmartMenuDropdown<String>(
                        value: schemeType,
                        items: const ['blank', 'year'],
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Numbering Type',
                              settings: settings),
                          isDense: true,
                        ),
                        labelBuilder: (val) => val == 'year'
                            ? '${PosLocalization.tr('Year-based', settings: settings)} (INV-${DateTime.now().year}-0001)'
                            : '${PosLocalization.tr('Sequential', settings: settings)} (INV-0001)',
                        onChanged: (val) => setDlgState(() => schemeType = val),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startNumCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Start Number',
                              settings: settings),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: digitsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Total Digits',
                              settings: settings),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  value: isDefault,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(PosLocalization.tr(
                      'Set as default invoice scheme',
                      settings: settings)),
                  onChanged: (v) => setDlgState(() => isDefault = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: Text(PosLocalization.tr('Cancel', settings: settings)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0038B8),
                foregroundColor: Colors.white,
              ),
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) {
                        setDlgState(
                            () => nameError = 'Scheme name is required');
                        return;
                      }
                      setDlgState(() => isSubmitting = true);
                      try {
                        final sc = InvoiceScheme(
                          id: existing?.id,
                          name: nameCtrl.text.trim(),
                          prefix: prefixCtrl.text.trim(),
                          schemeType: schemeType,
                          startNumber:
                              int.tryParse(startNumCtrl.text.trim()) ?? 1,
                          totalDigits:
                              (int.tryParse(digitsCtrl.text.trim()) ?? 4)
                                  .clamp(1, 10),
                          invoiceCount: existing?.invoiceCount ?? 0,
                          isDefault: isDefault,
                        );
                        final db = await DatabaseService.initialize();
                        if (existing == null) {
                          await db.addInvoiceScheme(sc);
                        } else {
                          await db.updateInvoiceScheme(sc);
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        onSchemesChanged();
                      } finally {
                        if (ctx.mounted) {
                          setDlgState(() => isSubmitting = false);
                        }
                      }
                    },
              child: Text(existing == null ? 'Save Scheme' : 'Update Scheme'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Invoice Schemes & Numbering Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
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
                              color: const Color(0xFF0038B8)
                                  .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.format_list_numbered_rounded,
                              color: Color(0xFF0038B8),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  PosLocalization.tr(
                                      'Invoice Schemes & Sequence Numbering',
                                      settings: settings),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  PosLocalization.tr(
                                      'Define prefix and starting sequence for invoices (e.g. INV-1001, POS-5001)',
                                      settings: settings),
                                  style: TextStyle(
                                    fontSize: 12,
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
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0038B8),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                          PosLocalization.tr('Add Scheme', settings: settings)),
                      onPressed: () => _showSchemeDialog(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else ...[
                  for (final sc in schemes)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      child: ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0038B8).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.tag_rounded,
                            color: Color(0xFF0038B8),
                            size: 20,
                          ),
                        ),
                        title: Text(
                          sc.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          PosLocalization.trParams(
                            'Preview: {preview} • Start: {start} • Total Invoices: {count}',
                            {
                              'preview': sc.previewExample,
                              'start': '${sc.startNumber}',
                              'count': '${sc.invoiceCount}',
                            },
                            settings: settings,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (sc.isDefault)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDBEAFE),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  PosLocalization.tr('Default Scheme',
                                      settings: settings),
                                  style: const TextStyle(
                                    color: Color(0xFF1D4ED8),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                  ),
                                ),
                              )
                            else if (sc.id != null)
                              TextButton.icon(
                                onPressed: () async {
                                  final db = await DatabaseService.initialize();
                                  await db.setDefaultInvoiceScheme(sc.id!);
                                  onSchemesChanged();
                                },
                                icon: const Icon(
                                  Icons.star_outline_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  PosLocalization.tr('Set Default',
                                      settings: settings),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            IconButton(
                              tooltip: PosLocalization.tr('Edit Scheme',
                                  settings: settings),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () =>
                                  _showSchemeDialog(context, existing: sc),
                            ),
                            if (sc.id != null && !sc.isDefault)
                              IconButton(
                                tooltip: PosLocalization.tr('Delete Scheme',
                                    settings: settings),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: Colors.redAccent,
                                ),
                                onPressed: () async {
                                  final db = await DatabaseService.initialize();
                                  await db.deleteInvoiceScheme(sc.id!);
                                  onSchemesChanged();
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 2. Saved Multi-Template Invoice Layouts Manager (Phase 4.3)
          InvoiceLayoutsManager(
            settings: settings,
            onSettingsUpdated: onSettingsUpdated,
          ),
          const SizedBox(height: 24),

          // 3. Quick Layout Toggles & Design Presets (Ultimate POS Style)
          InvoiceLayoutsSection(
            controller: receiptController,
            settings: settings,
            buildFullSnapshot: buildFullSnapshot,
            onSettingsUpdated: onSettingsUpdated,
            currencySymbol: currencySymbol,
            currencyCode: currencyCode,
          ),
        ],
      ),
    );
  }
}
