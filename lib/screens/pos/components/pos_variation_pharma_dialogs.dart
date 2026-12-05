import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/product_thumbnail.dart';
import '../../../widgets/universal_print_preview_dialog.dart';
import '../../../utils/currency_formatter.dart';

/// Controlled-drug prescription / DRAP register dialogs, variation picker,
/// and FEFO batch selector modals for PosTerminalScreen.
class PosVariationPharmaDialogs {
  static bool isControlledDrug(dynamic item) {
    final name = (item is CartItem
            ? item.product.name
            : (item is Product ? item.name : ''))
        .toLowerCase();
    final cat = (item is CartItem
            ? item.product.categoryName
            : (item is Product ? item.categoryName : ''))
        .toLowerCase();
    return cat.contains('narcotic') ||
        cat.contains('controlled') ||
        cat.contains('sedative') ||
        cat.contains('psychotropic') ||
        name.contains('alprazolam') ||
        name.contains('diazepam') ||
        name.contains('morphine') ||
        name.contains('tramadol') ||
        name.contains('lorazepam') ||
        name.contains('clonazepam') ||
        name.contains('xanax') ||
        name.contains('lexotanil') ||
        name.contains('codeine');
  }

  static Future<Map<String, dynamic>?> showNarcoticPrescription(
    BuildContext context, {
    required List<CartItem> controlledItems,
    required bool isCurrentCustomerWalkIn,
    required Contact? selectedCustomer,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final docNameCtrl = TextEditingController();
    final docLicCtrl = TextEditingController();
    final clinicCtrl = TextEditingController();
    final patientNameCtrl = TextEditingController(
      text: !isCurrentCustomerWalkIn ? (selectedCustomer?.name ?? '') : '',
    );
    final patientCnicCtrl = TextEditingController();
    final patientPhoneCtrl = TextEditingController(
      text: !isCurrentCustomerWalkIn ? (selectedCustomer?.phone ?? '') : '',
    );
    final prescDateCtrl = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );

    return await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.security_rounded,
                  color: Color(0xFFDC2626), size: 24),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Prescription Required (Controlled Drug)',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFDC2626)),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr(
                            'Under DRAP & Pharmacy Narcotic Control Rules, recording prescribing physician & patient identification is mandatory for dispensing the following controlled items:'),
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF991B1B)),
                      ),
                      const SizedBox(height: 6),
                      ...controlledItems.map((c) => Text(
                          '• ${c.quantity.toInt()}x ${c.displayName}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13))),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: docNameCtrl,
                        decoration: InputDecoration(
                          labelText:
                              PosLocalization.tr('Prescribing Doctor Name *'),
                          hintText: PosLocalization.tr('e.g. Dr. Aamir Khan'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: docLicCtrl,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('PMDC / Medical Reg #'),
                          hintText: 'e.g. PMDC-48291',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: clinicCtrl,
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Clinic / Hospital Name'),
                    hintText:
                        PosLocalization.tr('e.g. Shifa Hospital / City Clinic'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: patientNameCtrl,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Patient Full Name *'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: patientCnicCtrl,
                        decoration: InputDecoration(
                          labelText:
                              PosLocalization.tr('Patient CNIC / National ID'),
                          hintText: 'e.g. 37405-1234567-1',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: patientPhoneCtrl,
                        decoration: InputDecoration(
                          labelText:
                              PosLocalization.tr('Patient Contact Phone'),
                          hintText: 'e.g. +92 300 1234567',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: prescDateCtrl,
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Prescription Date'),
                          hintText: 'YYYY-MM-DD',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: Text(PosLocalization.tr('Cancel Sale')),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.verified_user_rounded, size: 16),
            label: Text(PosLocalization.tr('Authorize & Dispense')),
            onPressed: () {
              if (docNameCtrl.text.trim().isEmpty ||
                  patientNameCtrl.text.trim().isEmpty) {
                AppToast.of(context).showSnackBar(
                  SnackBar(
                    content: Text(PosLocalization.tr(
                        'Doctor Name and Patient Name are required!')),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              Navigator.pop(ctx, {
                'doctor_name': docNameCtrl.text.trim(),
                'doctor_license_no': docLicCtrl.text.trim(),
                'clinic_hospital': clinicCtrl.text.trim(),
                'patient_name': patientNameCtrl.text.trim(),
                'patient_cnic': patientCnicCtrl.text.trim(),
                'patient_phone': patientPhoneCtrl.text.trim(),
                'prescription_date': prescDateCtrl.text.trim(),
              });
            },
          ),
        ],
      ),
    );
  }

  static Future<void> showNarcoticRegister(
    BuildContext context, {
    required BusinessSettings settings,
  }) async {
    final db = await DatabaseService.initialize();
    final records = await db.getNarcoticPrescriptions(limit: 200);
    if (!context.mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        String filter = '';
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final displayed = records.where((r) {
              if (filter.isEmpty) return true;
              final q = filter.toLowerCase();
              return (r['patient_name'] ?? '')
                      .toString()
                      .toLowerCase()
                      .contains(q) ||
                  (r['doctor_name'] ?? '')
                      .toString()
                      .toLowerCase()
                      .contains(q) ||
                  (r['product_name'] ?? '')
                      .toString()
                      .toLowerCase()
                      .contains(q) ||
                  (r['invoice_no'] ?? '').toString().toLowerCase().contains(q);
            }).toList();

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.menu_book_rounded,
                        color: Color(0xFFDC2626), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Narcotic & Controlled Drug Register',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Text(
                            'Official Drug Inspection & Dispensation Audit Trail (${displayed.length} records)',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.print_rounded, size: 16),
                    label: Text(PosLocalization.tr('Export / Print Report')),
                    onPressed: displayed.isEmpty
                        ? null
                        : () {
                            String esc(Object? v) => (v ?? '')
                                .toString()
                                .replaceAll('&', '&amp;')
                                .replaceAll('<', '&lt;')
                                .replaceAll('>', '&gt;')
                                .replaceAll('"', '&quot;')
                                .replaceAll("'", '&#39;');
                            final html = StringBuffer();
                            html.writeln(
                                '<h2>Narcotic &amp; Controlled Substances Dispensation Register</h2>');
                            html.writeln(
                                '<p>Pharmacy: ${esc(settings.businessName)} &bull; Drug License: ${esc(settings.drugLicenseNo)}</p>');
                            html.writeln(
                                '<table border="1" cellspacing="0" cellpadding="6" width="100%">');
                            html.writeln(
                                '<tr><th>Date</th><th>Invoice #</th><th>Medicine / Qty</th><th>Patient &amp; CNIC</th><th>Prescribing Doctor</th><th>Hospital / Clinic</th></tr>');
                            for (final r in displayed) {
                              final rawDisp =
                                  (r['dispensed_at'] ?? '').toString();
                              final dispDate = rawDisp.length >= 10
                                  ? rawDisp.substring(0, 10)
                                  : rawDisp;
                              html.writeln('<tr>'
                                  '<td>${esc(dispDate)}</td>'
                                  '<td>${esc(r['invoice_no'])}</td>'
                                  '<td><strong>${esc(r['product_name'])}</strong> (${esc(r['quantity'])})</td>'
                                  '<td>${esc(r['patient_name'])} &bull; ${esc(r['patient_cnic'])}</td>'
                                  '<td>${esc(r['doctor_name'])} (${esc(r['doctor_license_no'])})</td>'
                                  '<td>${esc(r['clinic_hospital'])}</td>'
                                  '</tr>');
                            }
                            html.writeln('</table>');
                            showDialog(
                              context: context,
                              builder: (_) => UniversalPrintPreviewDialog(
                                title: 'Narcotic Register Audit Report',
                                htmlContent: html.toString(),
                                defaultPaperSize: 'a4',
                                settings: settings,
                              ),
                            );
                          },
                  ),
                ],
              ),
              content: SizedBox(
                width: 900,
                height: 500,
                child: Column(
                  children: [
                    TextField(
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr(
                            'Search by Patient, Doctor, Medicine or Invoice #'),
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        isDense: true,
                      ),
                      onChanged: (val) => setDlgState(() => filter = val),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: displayed.isEmpty
                          ? Center(
                              child: Text(
                                  PosLocalization.tr(
                                      'No controlled drug dispensations recorded yet.'),
                                  style: const TextStyle(color: Colors.grey)))
                          : SingleChildScrollView(
                              scrollDirection: Axis.vertical,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  columns: [
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Date & Time'))),
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Invoice #'))),
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Drug / Qty'))),
                                    DataColumn(
                                        label: Text(PosLocalization.tr(
                                            'Patient Name & CNIC'))),
                                    DataColumn(
                                        label: Text(PosLocalization.tr(
                                            'Doctor Name & Reg #'))),
                                    DataColumn(
                                        label: Text(PosLocalization.tr(
                                            'Clinic / Hospital'))),
                                  ],
                                  rows: displayed.map((r) {
                                    return DataRow(
                                      cells: [
                                        DataCell(Text((r['dispensed_at'] ?? '')
                                                    .toString()
                                                    .length >=
                                                16
                                            ? (r['dispensed_at'] ?? '')
                                                .toString()
                                                .substring(0, 16)
                                            : (r['dispensed_at'] ?? '')
                                                .toString())),
                                        DataCell(Text(r['invoice_no'] ?? '',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold))),
                                        DataCell(Text(
                                            '${r['product_name']} (${r['quantity']})',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFFDC2626)))),
                                        DataCell(Text(
                                            '${r['patient_name']}\n${r['patient_cnic'] ?? ''}',
                                            style:
                                                const TextStyle(fontSize: 12))),
                                        DataCell(Text(
                                            '${r['doctor_name']}\n${r['doctor_license_no'] ?? ''}',
                                            style:
                                                const TextStyle(fontSize: 12))),
                                        DataCell(Text(
                                            r['clinic_hospital'] ?? '',
                                            style:
                                                const TextStyle(fontSize: 12))),
                                      ],
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Future<ProductVariation?> showVariationSelector(
    BuildContext context, {
    required Product product,
    required List<ProductVariation> variations,
    required BusinessSettings settings,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = settings.currencySymbol;
    return showDialog<ProductVariation>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            ProductThumbnail(
              imagePath: product.resolvedImagePath,
              imageColor: product.imageColor,
              size: 44,
              borderRadius: 8,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Select Variation • SKU: ${product.sku}',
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
        content: SizedBox(
          width: 440,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: variations.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final v = variations[idx];
                final outOfStock = v.stockQuantity <= 0;
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (outOfStock) {
                      AppToast.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text(
                              '${product.name} (${v.name}) is OUT OF STOCK!'),
                          backgroundColor: const Color(0xFFEF4444),
                          duration: const Duration(seconds: 1),
                        ),
                      );
                      return;
                    }
                    Navigator.pop(ctx, v);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: outOfStock
                          ? (isDark
                              ? const Color(0xFF450A0A).withValues(alpha: 0.35)
                              : const Color(0xFFFEF2F2))
                          : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: outOfStock
                            ? const Color(0xFFFCA5A5)
                            : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'SKU: ${v.subSku} • Stock: ${v.stockQuantity % 1 == 0 ? v.stockQuantity.toInt() : v.stockQuantity.toStringAsFixed(1)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: outOfStock
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF16A34A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF4F46E5).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            CurrencyFormatter.exact((v.sellingPrice).toDouble(),
                                currency: currency),
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              color: Color(0xFF4F46E5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  static Future<ProductSerialBatch?> showFefoBatchSelector(
    BuildContext context, {
    required Product product,
    required List<ProductSerialBatch> batches,
    required BusinessSettings settings,
    required int? Function(String? expiryDate) getDaysUntilExpiry,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency =
        settings.currencySymbol.isNotEmpty ? settings.currencySymbol : 'Rs';
    return showDialog<ProductSerialBatch>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.medication_rounded,
                  color: Color(0xFF10B981), size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select Batch (FEFO Pick)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    '${product.name} • First-Expiry-First-Out',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: batches.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final b = batches[idx];
                final isFirst = idx == 0;
                final expDays = getDaysUntilExpiry(b.expiryDate);
                final isExpired = expDays != null && expDays < 0;
                final isNearExpiry =
                    expDays != null && expDays <= 60 && !isExpired;

                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (isExpired) {
                      AppToast.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text(
                              'Warning: Batch ${b.batchNumber} is EXPIRED (${b.expiryDate})!'),
                          backgroundColor: const Color(0xFFEF4444),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                    Navigator.pop(ctx, b);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: isFirst
                          ? (isDark
                              ? const Color(0xFF064E3B).withValues(alpha: 0.3)
                              : const Color(0xFFECFDF5))
                          : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isFirst
                            ? const Color(0xFF10B981)
                            : isExpired
                                ? const Color(0xFFEF4444)
                                : (isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                        width: isFirst ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    b.batchNumber.isNotEmpty
                                        ? b.batchNumber
                                        : 'Batch #${b.id}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isFirst)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'FEFO RECOMMENDED',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 9),
                                      ),
                                    ),
                                  if (isExpired)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF4444),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'EXPIRED',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 9),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(Icons.event_outlined,
                                      size: 13,
                                      color: isExpired
                                          ? const Color(0xFFEF4444)
                                          : isNearExpiry
                                              ? const Color(0xFFF59E0B)
                                              : const Color(0xFF64748B)),
                                  const SizedBox(width: 4),
                                  Text(
                                    b.expiryDate.isNotEmpty
                                        ? 'Expiry: ${b.expiryDate}'
                                        : 'No Expiry Set',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isExpired
                                          ? const Color(0xFFEF4444)
                                          : isNearExpiry
                                              ? const Color(0xFFF59E0B)
                                              : const Color(0xFF64748B),
                                    ),
                                  ),
                                  if (expDays != null && !isExpired) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      '($expDays days left)',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: isNearExpiry
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (b.sellingPrice > 0)
                          Text(
                            CurrencyFormatter.exact((b.sellingPrice).toDouble(),
                                currency: currency),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Auto-Pick Earliest (FEFO)'),
          ),
        ],
      ),
    );
  }
}
