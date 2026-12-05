import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/localization_service.dart';
import '../../../services/number_to_words_service.dart';
import '../../../services/qulop_service.dart';
import '../../../services/urdu_font_service.dart';
import '../../../widgets/smart_menu_dropdown.dart';
import '../printer_management_section.dart';
import 'receipt_preview_panel.dart';
import 'receipt_settings_controller.dart';
import 'settings_ui_cards.dart';

/// Quick invoice layout presets, column visibility toggles, and bilingual
/// printing section embedded in Tab 3 (InvoiceSchemesTab).
class InvoiceLayoutsSection extends StatelessWidget {
  final ReceiptSettingsController controller;
  final BusinessSettings settings;
  final BusinessSettings Function() buildFullSnapshot;
  final Function(BusinessSettings) onSettingsUpdated;
  final String currencySymbol;
  final String currencyCode;

  const InvoiceLayoutsSection({
    super.key,
    required this.controller,
    required this.settings,
    required this.buildFullSnapshot,
    required this.onSettingsUpdated,
    required this.currencySymbol,
    required this.currencyCode,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor =
        isDark ? const Color(0xFF818CF8) : const Color(0xFF0038B8);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) =>
          _buildInvoiceLayoutsSection(context, isDark, primaryColor),
    );
  }

  Widget _buildInvoiceLayoutsSection(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black26 : const Color(0x04000000),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.design_services_rounded,
                          color: Color(0xFF4F46E5), size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr(
                                'Invoice Layouts & Print Designs',
                                settings: settings),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            PosLocalization.tr(
                                'Select layout format and configure columns for Batch No., Expiry Date, Khata balance & Warranties.',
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
              Row(
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.preview_rounded, size: 16),
                    label: Text(
                        PosLocalization.tr('Live A4 Preview',
                            settings: settings),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    onPressed: () => controller.openUniversalPreviewDialog(
                        context, settings),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.print_outlined, size: 16),
                    label: Text(
                        PosLocalization.tr('Test Print', settings: settings),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    onPressed: () =>
                        controller.testPrintSampleReceipt(context, settings),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.save_rounded, size: 16),
                    label: Text(
                        controller.isSaving
                            ? PosLocalization.tr('Saving...',
                                settings: settings)
                            : PosLocalization.tr('Save Layout',
                                settings: settings),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                    onPressed: controller.isSaving
                        ? null
                        : () => controller.save(context,
                            buildFullSnapshot: buildFullSnapshot,
                            onSettingsUpdated: onSettingsUpdated),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 16),

          // 1. Template Design Picker (Ultimate POS Style)
          Text(
            PosLocalization.tr('Invoice Template Design', settings: settings),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            PosLocalization.tr(
                'Choose your layout style. Detailed A4 includes Batch & Expiry columns recommended for Medicine, Pharmacy & Wholesale agencies.',
                settings: settings),
            style: TextStyle(
                fontSize: 11.5,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _buildLayoutDesignCard(
                title: PosLocalization.tr('Detailed A4 (Agency & Expiry)',
                    settings: settings),
                badge: PosLocalization.tr('Recommended', settings: settings),
                badgeColor: const Color(0xFF10B981),
                desc: PosLocalization.tr(
                    'Full-feature 9-column invoice with Batch No., Expiry Date, Bonus, Rate, Discount, Khata Due & Drug Act 1976 Form 2A Warranty.',
                    settings: settings),
                icon: Icons.local_hospital_rounded,
                selected: controller.paperSize == 'a4' &&
                    controller.invoiceLayoutDesign == 'detailed',
                onTap: () {
                  controller.update(() {
                    controller.paperSize = 'a4';
                    controller.invoiceLayoutDesign = 'detailed';
                    controller.showBatchOnInvoice = true;
                    controller.showExpiryOnInvoice = true;
                    controller.showWarrantyOnInvoice = true;
                  });
                },
                isDark: isDark,
              ),
              const SizedBox(width: 12),
              _buildLayoutDesignCard(
                title: PosLocalization.tr('Classic A4 (Standard Retail)',
                    settings: settings),
                badge:
                    PosLocalization.tr('General Trading', settings: settings),
                badgeColor: const Color(0xFF0284C7),
                desc: PosLocalization.tr(
                    'Clean corporate layout without batch/expiry columns for general retail, electronics, garments & supermarkets.',
                    settings: settings),
                icon: Icons.description_rounded,
                selected: controller.paperSize == 'a4' &&
                    controller.invoiceLayoutDesign == 'classic',
                onTap: () {
                  controller.update(() {
                    controller.paperSize = 'a4';
                    controller.invoiceLayoutDesign = 'classic';
                    controller.showBatchOnInvoice = false;
                    controller.showExpiryOnInvoice = false;
                  });
                },
                isDark: isDark,
              ),
              const SizedBox(width: 12),
              _buildLayoutDesignCard(
                title: PosLocalization.tr('80mm Thermal Slip (POS)',
                    settings: settings),
                badge: PosLocalization.tr('Counter Roll', settings: settings),
                badgeColor: const Color(0xFF7C3AED),
                desc: PosLocalization.tr(
                    'Standard thermal receipt roll for rapid checkout, customer slips, and thermal POS printers.',
                    settings: settings),
                icon: Icons.receipt_long_rounded,
                selected: controller.paperSize == '80mm',
                onTap: () {
                  controller.update(() => controller.paperSize = '80mm');
                },
                isDark: isDark,
              ),
              const SizedBox(width: 12),
              _buildLayoutDesignCard(
                title:
                    PosLocalization.tr('58mm Mini Thermal', settings: settings),
                badge:
                    PosLocalization.tr('Mobile Bluetooth', settings: settings),
                badgeColor: const Color(0xFFD97706),
                desc: PosLocalization.tr(
                    'Compact mobile slip for handheld Bluetooth and delivery printers.',
                    settings: settings),
                icon: Icons.receipt_rounded,
                selected: controller.paperSize == '58mm',
                onTap: () {
                  controller.update(() => controller.paperSize = '58mm');
                },
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Divider(height: 1),
          const SizedBox(height: 16),

          // 2. Product Columns & Elements Visibility
          Text(
            PosLocalization.tr('Product Columns & Print Elements',
                settings: settings),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            PosLocalization.tr(
                'Enable or disable specific columns on the invoice table. Perfect for customizing medicine expiry details, brands, and customer ledger dues.',
                settings: settings),
            style: TextStyle(
                fontSize: 11.5,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),

          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _buildCheckboxChip(
                label: PosLocalization.tr('Show Product Expiry Date',
                    settings: settings),
                value: controller.showExpiryOnInvoice,
                icon: Icons.event_available_rounded,
                onChanged: (val) => controller
                    .update(() => controller.showExpiryOnInvoice = val),
                isDark: isDark,
              ),
              _buildCheckboxChip(
                label: PosLocalization.tr('Show Batch / Lot Number',
                    settings: settings),
                value: controller.showBatchOnInvoice,
                icon: Icons.qr_code_scanner_rounded,
                onChanged: (val) => controller
                    .update(() => controller.showBatchOnInvoice = val),
                isDark: isDark,
              ),
              _buildCheckboxChip(
                label: PosLocalization.tr('Show Product Brand',
                    settings: settings),
                value: controller.showBrandOnInvoice,
                icon: Icons.branding_watermark_rounded,
                onChanged: (val) => controller
                    .update(() => controller.showBrandOnInvoice = val),
                isDark: isDark,
              ),
              _buildCheckboxChip(
                label: PosLocalization.tr('Show SKU / Product Code',
                    settings: settings),
                value: controller.showSkuOnInvoice,
                icon: Icons.barcode_reader,
                onChanged: (val) =>
                    controller.update(() => controller.showSkuOnInvoice = val),
                isDark: isDark,
              ),
              _buildCheckboxChip(
                label: PosLocalization.tr('Show Customer Khata Balance',
                    settings: settings),
                value: controller.showCustomerBalanceOnReceipt,
                icon: Icons.account_balance_wallet_rounded,
                onChanged: (val) => controller.update(
                    () => controller.showCustomerBalanceOnReceipt = val),
                isDark: isDark,
              ),
              _buildCheckboxChip(
                label: PosLocalization.tr('Show Drug Act Legal Warranty',
                    settings: settings),
                value: controller.showWarrantyOnInvoice,
                icon: Icons.verified_user_rounded,
                onChanged: (val) => controller
                    .update(() => controller.showWarrantyOnInvoice = val),
                isDark: isDark,
              ),
              _buildCheckboxChip(
                label: PosLocalization.tr('Show Amount in Words',
                    settings: settings),
                value: controller.showTotalInWords,
                icon: Icons.spellcheck_rounded,
                onChanged: (val) =>
                    controller.update(() => controller.showTotalInWords = val),
                isDark: isDark,
              ),
              if (settings
                  .isModuleEnabled(BusinessSettings.moduleFiscalTax)) ...[
                _buildCheckboxChip(
                  label: PosLocalization.tr('Show FBR / Digital QR Code',
                      settings: settings),
                  value: controller.showQrOnReceipt,
                  icon: Icons.qr_code_2_rounded,
                  onChanged: (val) =>
                      controller.update(() => controller.showQrOnReceipt = val),
                  isDark: isDark,
                ),
                _buildCheckboxChip(
                  label: PosLocalization.tr('Show Tax Breakdown (GST / NTN)',
                      settings: settings),
                  value: controller.showTaxBreakdownOnReceipt,
                  icon: Icons.percent_rounded,
                  onChanged: (val) => controller
                      .update(() => controller.showTaxBreakdownOnReceipt = val),
                  isDark: isDark,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Builder(
            builder: (context) {
              final lic = QulopService.qulopNotifier.value;
              final allowsMultiLang = lic?.allowsMultiLanguage ?? true;
              final activeLang = PosLocalization.supportedLanguages.firstWhere(
                (l) => l.code == controller.primaryLanguage,
                orElse: () => PosLocalization.supportedLanguages.first,
              );
              if (!allowsMultiLang) {
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.language,
                            size: 20, color: Color(0xFF10B981)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Software Language: ${activeLang.name} (${activeLang.nativeName})',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              'Single-language license active — Multi-Language & Secondary Language are disabled.',
                              style: TextStyle(
                                  fontSize: 11,
                                  color:
                                      isDark ? Colors.white60 : Colors.black54),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'LICENSED',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF10B981)),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Row 1: Primary Language Selection
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.language,
                              size: 20, color: Color(0xFF10B981)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                PosLocalization.tr(
                                  'Primary Language',
                                  primaryOverride: controller.primaryLanguage,
                                  secondaryOverride:
                                      controller.secondaryLanguage,
                                  enableSecondaryOverride:
                                      controller.enableSecondaryLanguage,
                                ),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              Text(
                                controller.primaryLanguage == 'en'
                                    ? PosLocalization.tr(
                                        'Default system language. Secondary language can optionally be enabled.',
                                        primaryOverride:
                                            controller.primaryLanguage,
                                        secondaryOverride:
                                            controller.secondaryLanguage,
                                        enableSecondaryOverride:
                                            controller.enableSecondaryLanguage,
                                      )
                                    : PosLocalization.tr(
                                        'Pure single-language mode: 100% of menus, screens, and receipts run in this language.',
                                        primaryOverride:
                                            controller.primaryLanguage,
                                        secondaryOverride:
                                            controller.secondaryLanguage,
                                        enableSecondaryOverride:
                                            controller.enableSecondaryLanguage,
                                      ),
                                style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.white60
                                        : Colors.black54),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SmartMenuDropdown<String>(
                          value: controller.primaryLanguage,
                          items: PosLocalization.supportedLanguages
                              .map((l) => l.code)
                              .toList(),
                          compact: true,
                          isExpanded: false,
                          menuMinWidth: 210,
                          textStyle: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                          labelBuilder: (code) {
                            final l = PosLocalization.supportedLanguages
                                .firstWhere((e) => e.code == code,
                                    orElse: () => PosLocalization
                                        .supportedLanguages.first);
                            return '${l.name} (${l.nativeName})';
                          },
                          onChanged: (val) {
                            controller.update(() {
                              controller.primaryLanguage = val;
                              controller.totalInWordsLanguage = val;
                              if (controller.primaryLanguage != 'en') {
                                controller.enableSecondaryLanguage = false;
                              }
                            });
                            controller.save(context,
                                buildFullSnapshot: buildFullSnapshot,
                                onSettingsUpdated: onSettingsUpdated,
                                showSnackbar: true);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 10),

                    // Row 2: Secondary Language (Only active when Primary is English)
                    if (controller.primaryLanguage != 'en') ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A).withValues(alpha: 0.5)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 16,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                PosLocalization.trParams(
                                  'Secondary language is not needed because Primary Language is set to {lang}. The entire software runs purely in this language.',
                                  {
                                    'lang':
                                        controller.primaryLanguage.toUpperCase()
                                  },
                                  settings: settings.copyWith(
                                    primaryLanguage: controller.primaryLanguage,
                                    secondaryLanguage:
                                        controller.secondaryLanguage,
                                    enableSecondaryLanguage:
                                        controller.enableSecondaryLanguage,
                                  ),
                                ),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontStyle: FontStyle.italic,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Checkbox(
                            value: controller.enableSecondaryLanguage,
                            activeColor: const Color(0xFF4F46E5),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4)),
                            onChanged: (val) {
                              controller.update(() => controller
                                  .enableSecondaryLanguage = val ?? false);
                              controller.save(context,
                                  buildFullSnapshot: buildFullSnapshot,
                                  onSettingsUpdated: onSettingsUpdated,
                                  showSnackbar: true);
                            },
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                controller.update(() =>
                                    controller.enableSecondaryLanguage =
                                        !controller.enableSecondaryLanguage);
                                controller.save(context,
                                    buildFullSnapshot: buildFullSnapshot,
                                    onSettingsUpdated: onSettingsUpdated,
                                    showSnackbar: true);
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Text(
                                        'Enable Secondary Language (Optional)',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: controller
                                                  .enableSecondaryLanguage
                                              ? const Color(0xFF4F46E5)
                                                  .withValues(alpha: 0.12)
                                              : (isDark
                                                  ? Colors.white10
                                                  : const Color(0xFFF1F5F9)),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          controller.enableSecondaryLanguage
                                              ? 'Active'
                                              : 'Disabled (Clean UI)',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: controller
                                                    .enableSecondaryLanguage
                                                ? const Color(0xFF4F46E5)
                                                : (isDark
                                                    ? Colors.white54
                                                    : Colors.black45),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    controller.enableSecondaryLanguage
                                        ? 'Show bilingual subtitles on navigation sidebar and secondary receipt translations'
                                        : 'When disabled, only primary language is displayed across the entire app with zero clutter',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? Colors.white60
                                            : Colors.black54),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (controller.enableSecondaryLanguage) ...[
                            const SizedBox(width: 12),
                            SmartMenuDropdown<String>(
                              value: controller.secondaryLanguage != 'en'
                                  ? controller.secondaryLanguage
                                  : 'ur',
                              items: PosLocalization.secondaryLanguageOptions
                                  .map((l) => l.code)
                                  .toList(),
                              compact: true,
                              isExpanded: false,
                              menuMinWidth: 210,
                              textStyle: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                              labelBuilder: (code) {
                                final l = PosLocalization
                                    .secondaryLanguageOptions
                                    .firstWhere((e) => e.code == code,
                                        orElse: () => PosLocalization
                                            .secondaryLanguageOptions.first);
                                return '${l.name} (${l.nativeName})';
                              },
                              onChanged: (val) {
                                controller.update(
                                    () => controller.secondaryLanguage = val);
                                controller.save(context,
                                    buildFullSnapshot: buildFullSnapshot,
                                    onSettingsUpdated: onSettingsUpdated,
                                    showSnackbar: true);
                              },
                            ),
                          ],
                        ],
                      ),
                    ],

                    // Row 2b: Urdu Font, Auto Urdu Keyboard & Secondary Font Size
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 310,
                          child: SmartMenuDropdown<String>(
                            value: UrduFontService.options.any(
                                    (o) => o.id == controller.urduFontFamily)
                                ? controller.urduFontFamily
                                : 'system',
                            items: UrduFontService.options
                                .map((o) => o.id)
                                .toList(),
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr(
                                  'Urdu / Arabic Script Font Family',
                                  settings: settings),
                              prefixIcon: const Icon(
                                  Icons.font_download_rounded,
                                  size: 18,
                                  color: Color(0xFF6366F1)),
                              isDense: true,
                            ),
                            labelBuilder: (id) {
                              final opt = UrduFontService.optionById(id);
                              final installed =
                                  UrduFontService.isFontAvailableOnDevice(id);
                              final tag = id == 'system'
                                  ? ''
                                  : (installed
                                      ? ' (${PosLocalization.tr('Installed', settings: settings)})'
                                      : ' (${PosLocalization.tr('Not Found', settings: settings)})');
                              return '${opt.label}$tag';
                            },
                            onChanged: (val) async {
                              controller.update(
                                  () => controller.urduFontFamily = val);
                              await UrduFontService.ensureFontLoaded(val);
                              if (!context.mounted) return;
                              await controller.save(context,
                                  buildFullSnapshot: buildFullSnapshot,
                                  onSettingsUpdated: onSettingsUpdated,
                                  showSnackbar: false);
                            },
                          ),
                        ),
                        if (controller.primaryLanguage == 'ur')
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: controller.autoUrduKeyboard
                                    ? const Color(0xFF10B981)
                                    : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFCBD5E1)),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Checkbox(
                                  value: controller.autoUrduKeyboard,
                                  activeColor: const Color(0xFF10B981),
                                  onChanged: (val) {
                                    controller.update(() => controller
                                        .autoUrduKeyboard = val ?? false);
                                    controller.save(context,
                                        buildFullSnapshot: buildFullSnapshot,
                                        onSettingsUpdated: onSettingsUpdated,
                                        showSnackbar: false);
                                  },
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      PosLocalization.tr(
                                          'Automatic Urdu Typing Keyboard',
                                          settings: settings),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12),
                                    ),
                                    Text(
                                      PosLocalization.tr(
                                          'Auto-type Urdu in product & party title fields',
                                          settings: settings),
                                      style: const TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF64748B)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        if (controller.primaryLanguage == 'en' &&
                            controller.enableSecondaryLanguage)
                          Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${PosLocalization.tr('Secondary Font Size', settings: settings)}:',
                                style: const TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                              for (final opt in const [
                                (0.75, '75%'),
                                (0.82, '82%'),
                                (0.90, '90%'),
                              ])
                                ChoiceChip(
                                  label: Text(opt.$2),
                                  selected:
                                      (controller.secondaryFontScale - opt.$1)
                                              .abs() <
                                          0.03,
                                  onSelected: (_) {
                                    controller.update(() =>
                                        controller.secondaryFontScale = opt.$1);
                                    controller.save(context,
                                        buildFullSnapshot: buildFullSnapshot,
                                        onSettingsUpdated: onSettingsUpdated,
                                        showSnackbar: false);
                                  },
                                ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.format_size_rounded,
                                  size: 16, color: Color(0xFF6366F1)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  PosLocalization.tr('UI Font Size',
                                      settings: settings),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6366F1)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${(controller.uiFontScale * 100).round()}%',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                              ),
                              if ((controller.uiFontScale - 1.0).abs() >=
                                  0.01) ...[
                                const SizedBox(width: 8),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () {
                                    controller.update(
                                        () => controller.uiFontScale = 1.0);
                                    controller.save(context,
                                        buildFullSnapshot: buildFullSnapshot,
                                        onSettingsUpdated: onSettingsUpdated,
                                        showSnackbar: false);
                                  },
                                  child: Text(
                                    PosLocalization.tr('Reset',
                                        settings: settings),
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Adjust interface text size across menus, tables & forms',
                                settings: settings),
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Text('A', style: TextStyle(fontSize: 11)),
                              Expanded(
                                child: Slider(
                                  value: controller.uiFontScale
                                      .clamp(0.75, 1.35)
                                      .toDouble(),
                                  min: 0.75,
                                  max: 1.35,
                                  divisions: 12,
                                  activeColor: const Color(0xFF6366F1),
                                  label:
                                      '${(controller.uiFontScale * 100).round()}%',
                                  onChanged: (val) => controller.update(
                                      () => controller.uiFontScale = val),
                                  onChangeEnd: (_) {
                                    controller.save(context,
                                        buildFullSnapshot: buildFullSnapshot,
                                        onSettingsUpdated: onSettingsUpdated,
                                        showSnackbar: false);
                                  },
                                ),
                              ),
                              const Text('A',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(width: 8),
                              Wrap(
                                spacing: 6,
                                children: [
                                  for (final opt in const [
                                    (0.90, '90%'),
                                    (1.00, '100%'),
                                    (1.10, '110%'),
                                    (1.20, '120%'),
                                  ])
                                    ChoiceChip(
                                      label: Text(opt.$2,
                                          style: const TextStyle(fontSize: 11)),
                                      visualDensity: VisualDensity.compact,
                                      selected:
                                          (controller.uiFontScale - opt.$1)
                                                  .abs() <
                                              0.025,
                                      onSelected: (_) {
                                        controller.update(() =>
                                            controller.uiFontScale = opt.$1);
                                        controller.save(context,
                                            buildFullSnapshot:
                                                buildFullSnapshot,
                                            onSettingsUpdated:
                                                onSettingsUpdated,
                                            showSnackbar: false);
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            PosLocalization.tr('Font Preview Sample',
                                settings: settings),
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF6366F1)),
                          ),
                          Text(
                            'ٹیکس انوائس • کل رقم: 3,650.00 • خوش آمدید',
                            textDirection: TextDirection.rtl,
                            textScaler: TextScaler.noScaling,
                            style: (UrduFontService.urduTextStyle(
                                      settings.copyWith(
                                        urduFontFamily:
                                            controller.urduFontFamily,
                                        uiFontScale: controller.uiFontScale,
                                      ),
                                      fontSize: 14,
                                    ) ??
                                    const TextStyle(fontSize: 14))
                                .copyWith(
                              fontWeight: FontWeight.w600,
                              fontFamilyFallback:
                                  UrduFontService.resolvedFallbackFamilies(
                                      settings.copyWith(
                                          urduFontFamily:
                                              controller.urduFontFamily)),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Row 3: Live Preview Banner (when Show Amount in Words is enabled)
                    if (controller.showTotalInWords) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: isDark
                                  ? const Color(0xFF1E3A8A)
                                  : const Color(0xFFBFDBFE)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.preview_rounded,
                                    size: 14, color: Color(0xFF3B82F6)),
                                const SizedBox(width: 6),
                                Text(
                                  'Live Words Preview (${currencySymbol.isNotEmpty ? currencySymbol : "Rs"} 3,650.00):',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF3B82F6)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Primary (${controller.primaryLanguage.toUpperCase()}): ${NumberToWordsService.convert(3650.0, language: controller.primaryLanguage, currencySymbol: currencySymbol, currencyCode: currencyCode)}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Colors.white70
                                      : const Color(0xFF1E293B)),
                            ),
                            if (controller.enableSecondaryLanguage) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Secondary (${controller.secondaryLanguage.toUpperCase()}): ${NumberToWordsService.convert(3650.0, language: controller.secondaryLanguage, currencySymbol: currencySymbol, currencyCode: currencyCode)}',
                                style: TextStyle(
                                    fontSize:
                                        (12.0 * controller.secondaryFontScale)
                                            .clamp(8.5, 11.5),
                                    fontFamilyFallback: UrduFontService
                                        .resolvedFallbackFamilies(settings),
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFF059669)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 10),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                            elevation: 0,
                          ),
                          icon:
                              const Icon(Icons.check_circle_rounded, size: 16),
                          label: Text(
                            controller.isSaving
                                ? PosLocalization.tr('Saving...',
                                    settings: settings)
                                : PosLocalization.tr(
                                    'Save Language & Invoice Settings',
                                    settings: settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12),
                          ),
                          onPressed: controller.isSaving
                              ? null
                              : () => controller.save(context,
                                  buildFullSnapshot: buildFullSnapshot,
                                  onSettingsUpdated: onSettingsUpdated,
                                  showSnackbar: true),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 16),

          // 3. Invoice Header Title & Customization
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: controller.invoiceHeadingCtrl,
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr(
                        'Invoice Heading / Title (e.g. TAX INVOICE, COMMERCIAL INVOICE)',
                        settings: settings),
                    prefixIcon: const Icon(Icons.title_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextFormField(
                  controller: controller.taglineCtrl,
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr(
                        'Header Sub-title / Agency License (e.g. Drug License # / NTN)',
                        settings: settings),
                    prefixIcon: const Icon(Icons.subtitles_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLayoutDesignCard({
    required String title,
    required String badge,
    required Color badgeColor,
    required String desc,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
    required bool isDark,
  }) =>
      SettingsLayoutDesignCard(
        title: title,
        badge: badge,
        badgeColor: badgeColor,
        desc: desc,
        icon: icon,
        selected: selected,
        onTap: onTap,
        isDark: isDark,
      );

  Widget _buildCheckboxChip({
    required String label,
    required bool value,
    required IconData icon,
    required ValueChanged<bool> onChanged,
    required bool isDark,
  }) =>
      SettingsCheckboxChip(
        label: label,
        value: value,
        icon: icon,
        onChanged: onChanged,
        isDark: isDark,
      );
}

/// Thermal bill and A4 invoice customization tab (Tab 7 in SettingsScreen).
class BillCustomizationTab extends StatelessWidget {
  final ReceiptSettingsController controller;
  final BusinessSettings settings;
  final BusinessSettings Function() buildFullSnapshot;
  final Function(BusinessSettings) onSettingsUpdated;
  final String currencySymbol;

  const BillCustomizationTab({
    super.key,
    required this.controller,
    required this.settings,
    required this.buildFullSnapshot,
    required this.onSettingsUpdated,
    required this.currencySymbol,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor =
        isDark ? const Color(0xFF818CF8) : const Color(0xFF0038B8);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) =>
          _buildBillCustomizationTab(context, isDark, primaryColor),
    );
  }

  Widget _buildBillCustomizationTab(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ESC/POS Thermal Printer & Auto-Print Setup (Phase 4.1)
          PrinterManagementSection(
            settings: settings,
            onSettingsUpdated: onSettingsUpdated,
          ),
          const SizedBox(height: 24),

          // Header Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: isDark ? Colors.black26 : const Color(0x04000000),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child:
                      Icon(Icons.print_rounded, color: primaryColor, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr(
                            'Bill Printing & Receipt Customization Setup',
                            settings: settings),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Configure your thermal slip layout (80mm/58mm/A4), return policy, barcodes, verification QR code, and customer balance.',
                            settings: settings),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryColor,
                    side: BorderSide(color: primaryColor),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.preview_rounded, size: 18),
                  label: Text(
                      PosLocalization.tr('Live Preview', settings: settings),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () =>
                      controller.openUniversalPreviewDialog(context, settings),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: Text(
                      PosLocalization.tr('Test Print', settings: settings),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () =>
                      controller.testPrintSampleReceipt(context, settings),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: Text(
                      PosLocalization.tr(
                          controller.isSaving ? 'Saving...' : 'Save Settings',
                          settings: settings),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: controller.isSaving
                      ? null
                      : () => controller.save(context,
                          buildFullSnapshot: buildFullSnapshot,
                          onSettingsUpdated: onSettingsUpdated),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Two-column layout: Left Controls, Right Live Preview
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isWide = constraints.maxWidth >= 900;
              final leftControls =
                  _buildReceiptConfigControls(context, isDark, primaryColor);
              final rightPreview = _buildLiveReceiptPreview(isDark);

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: leftControls),
                    const SizedBox(width: 24),
                    SizedBox(width: 380, child: rightPreview),
                  ],
                );
              } else {
                return Column(
                  children: [
                    leftControls,
                    const SizedBox(height: 24),
                    rightPreview,
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildReceiptConfigControls(
    BuildContext context,
    bool isDark,
    Color primaryColor,
  ) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Complete Printable Documents Customization Studio: Document Type Tabs
          Text(
            PosLocalization.tr('Printable Documents Studio',
                settings: settings),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            PosLocalization.tr(
                'Select any printable document below to customize its paper size, title, footer, typography, margins, and fields.',
                settings: settings),
            style: TextStyle(
                fontSize: 12,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final doc in PrintableDocType.values)
                ChoiceChip(
                  label: Text(
                    PosLocalization.tr(doc.label, settings: settings),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  selected: controller.selectedDocType == doc,
                  onSelected: (_) => controller.selectDocType(doc, settings),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: controller.docHeadingCtrl,
                  onChanged: (_) => controller.update(
                      () => controller.commitDocTextControllers(settings)),
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Document Heading Title',
                        settings: settings),
                    hintText: controller.selectedDocType.defaultHeading,
                    prefixIcon: const Icon(Icons.title_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: controller.docFooterCtrl,
                  onChanged: (_) => controller.update(
                      () => controller.commitDocTextControllers(settings)),
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Document Footer Message',
                        settings: settings),
                    hintText: 'Thank you for your business!',
                    prefixIcon: const Icon(Icons.short_text_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Per-Document Paper Size
          Text(
            PosLocalization.tr('Paper Size for Selected Document',
                settings: settings),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildPaperSizeOption(
                label: PosLocalization.tr('80mm Thermal', settings: settings),
                desc: PosLocalization.tr('Standard Counter Roll',
                    settings: settings),
                icon: Icons.receipt_long,
                value: '80mm',
                isDark: isDark,
              ),
              const SizedBox(width: 10),
              _buildPaperSizeOption(
                label: PosLocalization.tr('58mm Mini', settings: settings),
                desc: PosLocalization.tr('Mobile Bluetooth / USB',
                    settings: settings),
                icon: Icons.receipt,
                value: '58mm',
                isDark: isDark,
              ),
              const SizedBox(width: 10),
              _buildPaperSizeOption(
                label: PosLocalization.tr('A5 Sheet', settings: settings),
                desc:
                    PosLocalization.tr('Half-Page Voucher', settings: settings),
                icon: Icons.article_outlined,
                value: 'a5',
                isDark: isDark,
              ),
              const SizedBox(width: 10),
              _buildPaperSizeOption(
                label: PosLocalization.tr('A4 Standard', settings: settings),
                desc: PosLocalization.tr('Wholesale / Laser Page',
                    settings: settings),
                icon: Icons.description_rounded,
                value: 'a4',
                isDark: isDark,
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 16),
          Text(
            PosLocalization.tr('Typography, Margins & Theme Style',
                settings: settings),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${PosLocalization.tr('Font Size', settings: settings)}: ${controller.printConfig.baseFontSize.toStringAsFixed(0)} pt',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    Slider(
                      value:
                          controller.printConfig.baseFontSize.clamp(8.0, 14.0),
                      min: 8.0,
                      max: 14.0,
                      divisions: 6,
                      onChanged: (v) => controller.update(() =>
                          controller.printConfig =
                              controller.printConfig.copyWith(baseFontSize: v)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${PosLocalization.tr('Page Margins', settings: settings)}: ${controller.printConfig.marginMm.toStringAsFixed(0)} mm',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    Slider(
                      value: controller.printConfig.marginMm.clamp(4.0, 18.0),
                      min: 4.0,
                      max: 18.0,
                      divisions: 7,
                      onChanged: (v) => controller.update(() =>
                          controller.printConfig =
                              controller.printConfig.copyWith(marginMm: v)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${PosLocalization.tr('Header Align', settings: settings)}: ',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  for (final align in const ['left', 'center', 'right'])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        label: Text(PosLocalization.tr(align.toUpperCase(),
                            settings: settings)),
                        selected:
                            controller.printConfig.headerAlignment == align,
                        onSelected: (_) => controller.update(() =>
                            controller.printConfig = controller.printConfig
                                .copyWith(headerAlignment: align)),
                      ),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${PosLocalization.tr('Logo Size', settings: settings)}: ',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  for (final sz in const ['small', 'medium', 'large'])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        label: Text(PosLocalization.tr(sz.toUpperCase(),
                            settings: settings)),
                        selected: controller.printConfig.logoSize == sz,
                        onSelected: (_) => controller.update(() =>
                            controller.printConfig =
                                controller.printConfig.copyWith(logoSize: sz)),
                      ),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${PosLocalization.tr('Accent Color:', settings: settings)} ',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  for (final hex in const [
                    '#0F172A',
                    '#4F46E5',
                    '#0284C7',
                    '#059669',
                    '#B91C1C',
                    '#7C3AED',
                  ])
                    GestureDetector(
                      onTap: () => controller.update(() => controller
                              .printConfig =
                          controller.printConfig.copyWith(accentColorHex: hex)),
                      child: Container(
                        width: 24,
                        height: 24,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: Color(0xFF000000 |
                              int.parse(hex.substring(1), radix: 16)),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: controller.printConfig.accentColorHex == hex
                                ? Colors.amber
                                : Colors.white,
                            width: controller.printConfig.accentColorHex == hex
                                ? 2.5
                                : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Divider(height: 1),
          const SizedBox(height: 20),

          // Header Text Inputs
          Text(
              PosLocalization.tr('Receipt Header & Sub-title',
                  settings: settings),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextFormField(
            controller: controller.taglineCtrl,
            onChanged: (_) => controller.update(() {}),
            decoration: InputDecoration(
              labelText: PosLocalization.tr('Header Tagline / Business Slogan',
                  settings: settings),
              hintText: PosLocalization.tr(
                  'e.g. Wholesale & Retail Distributor',
                  settings: settings),
              prefixIcon: const Icon(Icons.subtitles_rounded, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: controller.noteCtrl,
            onChanged: (_) => controller.update(() {}),
            decoration: InputDecoration(
              labelText: PosLocalization.tr('Header Greeting / Welcome Note',
                  settings: settings),
              hintText: PosLocalization.tr('e.g. Welcome to our store!',
                  settings: settings),
              prefixIcon: const Icon(Icons.waving_hand_rounded, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 24),
          const Divider(height: 1),
          const SizedBox(height: 20),

          // Return Policy & Copies
          Text(
              PosLocalization.tr('Footer Terms & Print Copies',
                  settings: settings),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextFormField(
            controller: controller.returnPolicyCtrl,
            maxLines: 2,
            onChanged: (_) => controller.update(() {}),
            decoration: InputDecoration(
              labelText: PosLocalization.tr(
                  'Return & Exchange Policy / Warranty Terms',
                  settings: settings),
              hintText: PosLocalization.tr(
                  'e.g. Goods once sold can only be exchanged within 7 days with original receipt.',
                  settings: settings),
              prefixIcon: const Icon(Icons.policy_rounded, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SmartMenuDropdown<int>(
                  value: controller.invoicePrintCopies,
                  items: const [1, 2, 3],
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Number of Print Copies',
                        settings: settings),
                    prefixIcon:
                        const Icon(Icons.content_copy_rounded, size: 18),
                    isDense: true,
                  ),
                  labelBuilder: (val) => switch (val) {
                    2 => PosLocalization.tr('2 Copies (Customer + Store Copy)',
                        settings: settings),
                    3 => PosLocalization.tr(
                        '3 Copies (Customer + Store + Accounts)',
                        settings: settings),
                    _ => PosLocalization.tr('1 Copy (Customer Receipt)',
                        settings: settings),
                  },
                  onChanged: (val) => controller
                      .update(() => controller.invoicePrintCopies = val),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Divider(height: 1),
          const SizedBox(height: 20),

          // Toggles Section
          Text(
              PosLocalization.tr('Print Elements & Visibility Toggles',
                  settings: settings),
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            PosLocalization.tr(
                'Turn sections ON or OFF to match your preferred thermal receipt length and detail level.',
                settings: settings),
            style: TextStyle(
                fontSize: 12,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          _buildToggleRow(
            title: PosLocalization.tr('Show Store Logo & Title',
                settings: settings),
            desc: PosLocalization.tr(
                'Prints business name and visual logo at receipt apex',
                settings: settings),
            value: controller.showLogoOnReceipt,
            onChanged: (val) =>
                controller.update(() => controller.showLogoOnReceipt = val),
            isDark: isDark,
          ),
          _buildToggleRow(
            title:
                PosLocalization.tr('Show Code128 Barcode', settings: settings),
            desc: PosLocalization.tr(
                'Prints scannable barcode for instant returns and lookup',
                settings: settings),
            value: controller.showBarcodeOnReceipt,
            onChanged: (val) =>
                controller.update(() => controller.showBarcodeOnReceipt = val),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Verification QR Code',
                settings: settings),
            desc: PosLocalization.tr(
                'Prints QR code for digital validation and electronic invoicing',
                settings: settings),
            value: controller.showQrOnReceipt,
            onChanged: (val) =>
                controller.update(() => controller.showQrOnReceipt = val),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Customer Khata / Previous Dues',
                settings: settings),
            desc: PosLocalization.tr(
                'Displays previous outstanding balance and current total dues',
                settings: settings),
            value: controller.showCustomerBalanceOnReceipt,
            onChanged: (val) => controller
                .update(() => controller.showCustomerBalanceOnReceipt = val),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Tax Breakdown (GST / VAT)',
                settings: settings),
            desc: PosLocalization.tr(
                'Displays itemized tax calculations and store NTN/STRN',
                settings: settings),
            value: controller.showTaxBreakdownOnReceipt,
            onChanged: (val) => controller
                .update(() => controller.showTaxBreakdownOnReceipt = val),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Cashier / Operator Name',
                settings: settings),
            desc: PosLocalization.tr(
                'Displays the name of the cashier who billed the transaction',
                settings: settings),
            value: controller.showCashierNameOnReceipt,
            onChanged: (val) => controller
                .update(() => controller.showCashierNameOnReceipt = val),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Salesman / Handover Name',
                settings: settings),
            desc: PosLocalization.tr(
                'Prints party representative or salesman on bills and vouchers',
                settings: settings),
            value: controller.printConfig.showRepresentativeName,
            onChanged: (val) => controller.update(() => controller.printConfig =
                controller.printConfig.copyWith(showRepresentativeName: val)),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Payment Method & Details',
                settings: settings),
            desc: PosLocalization.tr(
                'Prints payment mode, tender and bank/cheque reference',
                settings: settings),
            value: controller.printConfig.showPaymentDetails,
            onChanged: (val) => controller.update(() => controller.printConfig =
                controller.printConfig.copyWith(showPaymentDetails: val)),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Store Phone & Email',
                settings: settings),
            desc: PosLocalization.tr(
                'Prints contact phone and email address in document header',
                settings: settings),
            value: controller.printConfig.showStorePhone,
            onChanged: (val) => controller.update(() => controller.printConfig =
                controller.printConfig
                    .copyWith(showStorePhone: val, showStoreEmail: val)),
            isDark: isDark,
          ),
          _buildToggleRow(
            title: PosLocalization.tr('Show Signature Stamp Block',
                settings: settings),
            desc: PosLocalization.tr(
                'Adds customizable signature line at the bottom of documents',
                settings: settings),
            value: controller.printConfig.showSignatureLine,
            onChanged: (val) => controller.update(() => controller.printConfig =
                controller.printConfig.copyWith(showSignatureLine: val)),
            isDark: isDark,
          ),
          if (controller.printConfig.showSignatureLine) ...[
            const SizedBox(height: 8),
            TextFormField(
              controller: controller.signatureLabelCtrl,
              onChanged: (_) => controller
                  .update(() => controller.commitDocTextControllers(settings)),
              decoration: InputDecoration(
                labelText: PosLocalization.tr('Signature Line Label',
                    settings: settings),
                hintText: 'Authorized Signature',
                prefixIcon: const Icon(Icons.draw_rounded, size: 18),
                isDense: true,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPaperSizeOption({
    required String label,
    required String desc,
    required IconData icon,
    required String value,
    required bool isDark,
  }) {
    final activePaper = controller.printConfig
        .paperSizeFor(controller.selectedDocType, settings);
    return SettingsPaperSizeOption(
      label: label,
      desc: desc,
      icon: icon,
      isSelected: activePaper == value,
      isDark: isDark,
      onTap: () => controller.updateDocPaperSize(value, settings),
    );
  }

  Widget _buildToggleRow({
    required String title,
    required String desc,
    required bool value,
    required ValueChanged<bool> onChanged,
    required bool isDark,
  }) =>
      SettingsToggleRow(
        title: title,
        desc: desc,
        value: value,
        onChanged: onChanged,
        isDark: isDark,
      );

  Widget _buildLiveReceiptPreview(bool isDark) => ReceiptPreviewPanel(
        isDark: isDark,
        paperSize: controller.printConfig
            .paperSizeFor(controller.selectedDocType, settings),
        settings: settings,
        tagline: controller.taglineCtrl.text.trim(),
        note: controller.noteCtrl.text.trim(),
        returnPolicy: controller.returnPolicyCtrl.text.trim(),
        invoiceHeading: controller.invoiceHeadingCtrl.text.trim(),
        primaryLanguage: controller.primaryLanguage,
        currencyText: currencySymbol,
        showLogoOnReceipt: controller.showLogoOnReceipt,
        showCashierNameOnReceipt: controller.showCashierNameOnReceipt,
        showTaxBreakdownOnReceipt: controller.showTaxBreakdownOnReceipt,
        showCustomerBalanceOnReceipt: controller.showCustomerBalanceOnReceipt,
        showBarcodeOnReceipt: controller.showBarcodeOnReceipt,
        showQrOnReceipt: controller.showQrOnReceipt,
        showBatchOnInvoice: controller.showBatchOnInvoice,
        showExpiryOnInvoice: controller.showExpiryOnInvoice,
        showTotalInWords: controller.showTotalInWords,
        showWarrantyOnInvoice: controller.showWarrantyOnInvoice,
        docType: controller.selectedDocType,
        printConfig: controller.printConfig,
        customDocHeading: controller.docHeadingCtrl.text.trim(),
        customDocFooter: controller.docFooterCtrl.text.trim(),
      );
}
