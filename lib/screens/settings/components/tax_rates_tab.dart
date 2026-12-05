import 'package:flutter/material.dart';
import '../../../widgets/app_toast.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../utils/input_validators.dart';
import '../../../widgets/smart_menu_dropdown.dart';

/// Tax rates, compound tax groups, fiscal e-invoicing compliance, and Meta
/// WhatsApp Cloud API configuration tab (Tab 2 in SettingsScreen).
class TaxRatesTab extends StatefulWidget {
  final BusinessSettings settings;
  final List<TaxRate> taxRates;
  final List<TaxGroup> taxGroups;
  final bool isLoading;
  final VoidCallback onTaxesChanged;
  final Function(BusinessSettings) onSettingsUpdated;

  const TaxRatesTab({
    super.key,
    required this.settings,
    required this.taxRates,
    required this.taxGroups,
    required this.isLoading,
    required this.onTaxesChanged,
    required this.onSettingsUpdated,
  });

  @override
  State<TaxRatesTab> createState() => _TaxRatesTabState();
}

class _TaxRatesTabState extends State<TaxRatesTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late String _fiscalComplianceMode;
  late TextEditingController _fbrPosIdCtrl;
  late TextEditingController _zatcaVatCtrl;
  late TextEditingController _waCloudTokenCtrl;
  late TextEditingController _waPhoneIdCtrl;
  late bool _autoSendWhatsAppReceipt;
  bool _isSavingFiscal = false;

  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    _fiscalComplianceMode = s.fiscalComplianceMode;
    _fbrPosIdCtrl = TextEditingController(text: s.fbrPosId);
    _zatcaVatCtrl = TextEditingController(text: s.zatcaVatNumber);
    _waCloudTokenCtrl = TextEditingController(text: s.whatsappCloudToken);
    _waPhoneIdCtrl = TextEditingController(text: s.whatsappPhoneNumberId);
    _autoSendWhatsAppReceipt = s.autoSendWhatsAppReceipt;
  }

  @override
  void didUpdateWidget(covariant TaxRatesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      final s = widget.settings;
      _fiscalComplianceMode = s.fiscalComplianceMode;
      _fbrPosIdCtrl.text = s.fbrPosId;
      _zatcaVatCtrl.text = s.zatcaVatNumber;
      _waCloudTokenCtrl.text = s.whatsappCloudToken;
      _waPhoneIdCtrl.text = s.whatsappPhoneNumberId;
      _autoSendWhatsAppReceipt = s.autoSendWhatsAppReceipt;
    }
  }

  @override
  void dispose() {
    _fbrPosIdCtrl.dispose();
    _zatcaVatCtrl.dispose();
    _waCloudTokenCtrl.dispose();
    _waPhoneIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveFiscalSettings() async {
    if (_isSavingFiscal) return;
    setState(() => _isSavingFiscal = true);
    try {
      final updated = widget.settings.copyWith(
        fiscalComplianceMode: _fiscalComplianceMode,
        fbrPosId: _fbrPosIdCtrl.text.trim(),
        zatcaVatNumber: _zatcaVatCtrl.text.trim(),
        whatsappCloudToken: _waCloudTokenCtrl.text.trim(),
        whatsappPhoneNumberId: _waPhoneIdCtrl.text.trim(),
        autoSendWhatsAppReceipt: _autoSendWhatsAppReceipt,
      );
      final db = await DatabaseService.initialize();
      await db.updateBusinessSettings(updated);
      widget.onSettingsUpdated(updated);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.tr('Settings saved successfully!',
                settings: widget.settings)),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save settings: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingFiscal = false);
    }
  }

  void _showAddTaxDialog() {
    final nameCtrl = TextEditingController();
    final rateCtrl = TextEditingController();
    String? nameError;
    String? rateError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Row(
            children: [
              const Icon(Icons.percent, color: Color(0xFF0038B8)),
              const SizedBox(width: 8),
              Text(
                PosLocalization.tr('Add Tax Rate', settings: widget.settings),
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                    labelText: PosLocalization.tr('Tax Name (e.g. VAT 10%) *',
                        settings: widget.settings),
                    isDense: true,
                    errorText: nameError,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rateCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: InputValidators.decimalFormatters,
                  onChanged: (_) {
                    if (rateError != null) {
                      setDlgState(() => rateError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Rate Percentage (%) *',
                        settings: widget.settings),
                    isDense: true,
                    errorText: rateError,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:
                  Text(PosLocalization.tr('Cancel', settings: widget.settings)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0038B8),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final rate =
                    double.tryParse(rateCtrl.text.trim().replaceAll(',', ''));
                final badRate =
                    rate == null || !rate.isFinite || rate < 0 || rate > 100;
                if (name.isEmpty || badRate) {
                  setDlgState(() {
                    nameError = name.isEmpty ? 'Tax name is required' : null;
                    rateError = badRate
                        ? 'Enter a valid rate between 0% and 100%'
                        : null;
                  });
                  return;
                }
                try {
                  final tax = TaxRate(name: name, amount: rate);
                  final db = await DatabaseService.initialize();
                  await db.addTaxRate(tax);
                  if (ctx.mounted) Navigator.pop(ctx);
                  widget.onTaxesChanged();
                } catch (e) {
                  if (mounted) {
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Failed to save tax rate: $e'),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                }
              },
              child: Text(PosLocalization.tr('Save Tax Rate',
                  settings: widget.settings)),
            ),
          ],
        ),
      ),
    );
  }

  void _showTaxGroupDialog([TaxGroup? existing]) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final selectedIds = List<int>.from(existing?.subTaxIds ?? []);
    bool isCompound = existing?.isCompound ?? false;
    String? nameError;
    String? subTaxError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final preview = TaxGroup(
            name: nameCtrl.text.trim(),
            subTaxIds: selectedIds,
            isCompound: isCompound,
          );
          final effective = preview.computeEffectiveRate(widget.taxRates);
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            title: Row(
              children: [
                const Icon(Icons.layers_rounded, color: Color(0xFF4F46E5)),
                const SizedBox(width: 8),
                Text(
                  existing == null
                      ? PosLocalization.tr('Create Tax Group',
                          settings: widget.settings)
                      : PosLocalization.tr('Edit Tax Group',
                          settings: widget.settings),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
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
                        labelText: PosLocalization.tr(
                            'Tax Group Name (e.g. GST + PST Compound) *',
                            settings: widget.settings),
                        isDense: true,
                        errorText: nameError,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        PosLocalization.tr('Compound Calculation (Tax on Tax)',
                            settings: widget.settings),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        isCompound
                            ? PosLocalization.tr(
                                'Sequential: each subsequent tax applies on (base + previous tax)',
                                settings: widget.settings)
                            : PosLocalization.tr(
                                'Additive: sub-tax percentages sum independently on base',
                                settings: widget.settings),
                        style: const TextStyle(fontSize: 11),
                      ),
                      value: isCompound,
                      onChanged: (v) => setDlgState(() => isCompound = v),
                    ),
                    const Divider(),
                    Text(
                      PosLocalization.tr(
                          'Select Component Sub-Taxes (in calculation order):',
                          settings: widget.settings),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (widget.taxRates.isEmpty)
                      Text(
                        PosLocalization.tr(
                            'No tax rates defined yet. Add individual tax rates first.',
                            settings: widget.settings),
                        style:
                            const TextStyle(fontSize: 12, color: Colors.orange),
                      )
                    else
                      ...widget.taxRates.where((r) => r.id != null).map((r) {
                        final checked = selectedIds.contains(r.id);
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: checked,
                          title: Text(
                            '${r.name} (${r.amount.toStringAsFixed(2)}%)',
                            style: const TextStyle(fontSize: 13),
                          ),
                          onChanged: (v) {
                            setDlgState(() {
                              subTaxError = null;
                              if (v == true) {
                                if (!selectedIds.contains(r.id!)) {
                                  selectedIds.add(r.id!);
                                }
                              } else {
                                selectedIds.remove(r.id!);
                              }
                            });
                          },
                        );
                      }),
                    if (subTaxError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          subTaxError!,
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFC7D2FE)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            PosLocalization.tr('Effective Combined Rate:',
                                settings: widget.settings),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF3730A3),
                            ),
                          ),
                          Text(
                            '${effective.toStringAsFixed(3)}%',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF4F46E5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                    PosLocalization.tr('Cancel', settings: widget.settings)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final cleanName = nameCtrl.text.trim();
                  if (cleanName.isEmpty || selectedIds.isEmpty) {
                    setDlgState(() {
                      nameError = cleanName.isEmpty
                          ? 'Tax group name is required'
                          : null;
                      subTaxError = selectedIds.isEmpty
                          ? 'Select at least one component sub-tax'
                          : null;
                    });
                    return;
                  }
                  final messenger = AppToast.of(context);
                  final group = TaxGroup(
                    id: existing?.id,
                    name: nameCtrl.text.trim(),
                    subTaxIds: selectedIds,
                    isCompound: isCompound,
                    effectiveRate: effective,
                  );
                  final db = await DatabaseService.initialize();
                  if (existing?.id != null) {
                    await db.updateTaxGroup(group);
                  } else {
                    await db.addTaxGroup(group);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  widget.onTaxesChanged();
                  if (mounted) {
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Tax Group "${group.name}" saved (${effective.toStringAsFixed(2)}%).',
                        ),
                        backgroundColor: const Color(0xFF10B981),
                      ),
                    );
                  }
                },
                child: Text(PosLocalization.tr('Save Group',
                    settings: widget.settings)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final taxLicensed = BusinessSettings.isLicenseFeaturePermitted(
        BusinessSettings.moduleFiscalTax);
    final messagingLicensed = BusinessSettings.isLicenseFeaturePermitted(
        BusinessSettings.moduleMessaging);
    final taxEnabled = taxLicensed && widget.settings.isTaxEnabled;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!taxEnabled) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF451A03).withValues(alpha: 0.4)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded,
                      color: Color(0xFFD97706), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      !taxLicensed
                          ? PosLocalization.tr(
                              'Fiscal Tax / GST module is disabled in your active license. Tax controls are turned off across POS, Purchases, and Bills.',
                              settings: widget.settings)
                          : PosLocalization.tr(
                              'Tax / GST is currently disabled in Business Settings. Tax controls are hidden across POS, Purchases, and Bills.',
                              settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                  if (taxLicensed)
                    TextButton(
                      onPressed: () async {
                        final messenger = AppToast.of(context);
                        try {
                          final updated =
                              widget.settings.copyWith(enableTax: true);
                          await DatabaseService.instance
                              .updateBusinessSettings(updated);
                          widget.onSettingsUpdated(updated);
                        } catch (e) {
                          if (mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Failed to save settings: $e'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      },
                      child: Text(PosLocalization.tr('Enable Tax',
                          settings: widget.settings)),
                    ),
                ],
              ),
            ),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                PosLocalization.tr('Tax Rates & Tax Groups',
                    settings: widget.settings),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.layers_rounded, size: 18),
                    label: Text(PosLocalization.tr('Add Tax Group (Compound)',
                        settings: widget.settings)),
                    onPressed: taxEnabled ? () => _showTaxGroupDialog() : null,
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0038B8),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(PosLocalization.tr('Add Tax Rate',
                        settings: widget.settings)),
                    onPressed: taxEnabled ? _showAddTaxDialog : null,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Fiscal E-Invoicing & WhatsApp Cloud Card (Only when Tax or Messaging is licensed)
          if (taxLicensed || messagingLicensed)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (taxLicensed) ...[
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0284C7).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.account_balance_rounded,
                            color: Color(0xFF0284C7),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            PosLocalization.tr(
                                'Fiscal E-Invoicing Compliance (Saudi ZATCA / Pakistan FBR)',
                                settings: widget.settings),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.save_rounded, size: 16),
                          label: Text(PosLocalization.tr('Save Fiscal Settings',
                              settings: widget.settings)),
                          onPressed:
                              _isSavingFiscal ? null : _saveFiscalSettings,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: SmartMenuDropdown<String>(
                            value: _fiscalComplianceMode,
                            items: const ['none', 'zatca', 'fbr'],
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr(
                                  'Fiscal Compliance Mode',
                                  settings: widget.settings),
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            labelBuilder: (val) => switch (val) {
                              'zatca' => PosLocalization.tr(
                                  'Saudi Arabia — ZATCA Fatoorah (Phase 1 & 2 TLV)',
                                  settings: widget.settings),
                              'fbr' => PosLocalization.tr(
                                  'Pakistan — FBR Digital Invoicing (USIN & QR)',
                                  settings: widget.settings),
                              _ => PosLocalization.tr(
                                  'Standard POS (No Fiscal Authority QR)',
                                  settings: widget.settings),
                            },
                            onChanged: (val) =>
                                setState(() => _fiscalComplianceMode = val),
                          ),
                        ),
                        if (_fiscalComplianceMode == 'fbr') ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _fbrPosIdCtrl,
                              decoration: InputDecoration(
                                labelText: PosLocalization.tr(
                                    'FBR Registered POS ID',
                                    settings: widget.settings),
                                hintText: 'e.g. 100001',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                        if (_fiscalComplianceMode == 'zatca') ...[
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _zatcaVatCtrl,
                              decoration: InputDecoration(
                                labelText: PosLocalization.tr(
                                    'ZATCA VAT Reg # (15 digits)',
                                    settings: widget.settings),
                                hintText: '300000000000003',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (messagingLicensed) ...[
                      const SizedBox(height: 14),
                      const Divider(height: 1),
                      const SizedBox(height: 14),
                    ],
                  ],
                  if (messagingLicensed) ...[
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.cloud_upload_rounded,
                            color: Color(0xFF10B981),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            PosLocalization.tr(
                                'Meta WhatsApp Cloud API (Automated Background Receipts)',
                                settings: widget.settings),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (!taxLicensed)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.save_rounded, size: 16),
                            label: Text(PosLocalization.tr(
                                'Save WhatsApp Settings',
                                settings: widget.settings)),
                            onPressed:
                                _isSavingFiscal ? null : _saveFiscalSettings,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _waPhoneIdCtrl,
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr(
                                  'WhatsApp Phone Number ID',
                                  settings: widget.settings),
                              hintText: 'e.g. 104829103859182',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _waCloudTokenCtrl,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr(
                                  'Meta Graph Access Token (Bearer)',
                                  settings: widget.settings),
                              hintText: 'EAAG...',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Checkbox(
                          value: _autoSendWhatsAppReceipt,
                          onChanged: (v) => setState(
                            () => _autoSendWhatsAppReceipt = v ?? false,
                          ),
                        ),
                        Text(
                          PosLocalization.tr('Auto-Send Receipt',
                              settings: widget.settings),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          Expanded(
            child: widget.isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    children: [
                      ...widget.taxRates.map(
                        (tax) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                            child: ListTile(
                              leading: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Center(
                                  child: Text(
                                    '%',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFFD97706),
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                tax.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              subtitle: Text(
                                PosLocalization.trParams('Percentage: {rate}%',
                                    {'rate': tax.amount.toStringAsFixed(1)},
                                    settings: widget.settings),
                              ),
                              trailing: IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                ),
                                onPressed: () async {
                                  if (tax.id != null) {
                                    try {
                                      final db =
                                          await DatabaseService.initialize();
                                      await db.deleteTaxRate(tax.id!);
                                      widget.onTaxesChanged();
                                    } catch (e) {
                                      if (context.mounted) {
                                        AppToast.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('$e'),
                                            backgroundColor:
                                                const Color(0xFFEF4444),
                                          ),
                                        );
                                      }
                                    }
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              PosLocalization.tr(
                                  'Compound & Multi-Component Tax Groups',
                                  settings: widget.settings),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            PosLocalization.trParams('{count} group(s)',
                                {'count': '${widget.taxGroups.length}'},
                                settings: widget.settings),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (widget.taxGroups.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Text(
                            PosLocalization.tr(
                                'No Tax Groups configured. Click "Add Tax Group (Compound)" to combine rates like GST 5% + PST 3%.',
                                settings: widget.settings),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        )
                      else
                        ...widget.taxGroups.map((group) {
                          final byId = {
                            for (final r in widget.taxRates)
                              if (r.id != null)
                                r.id!: '${r.name} (${r.amount}%)',
                          };
                          final componentsLabel = group.subTaxIds
                              .map((id) => byId[id] ?? '#$id')
                              .join(' + ');
                          final eff =
                              group.computeEffectiveRate(widget.taxRates);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: const BorderSide(
                                  color: Color(0xFFC7D2FE),
                                ),
                              ),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: const Color(0xFF4F46E5)
                                      .withValues(alpha: 0.1),
                                  child: const Icon(
                                    Icons.layers_rounded,
                                    color: Color(0xFF4F46E5),
                                    size: 20,
                                  ),
                                ),
                                title: Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      group.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: group.isCompound
                                            ? const Color(0xFFFEF3C7)
                                            : const Color(0xFFE0E7FF),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        group.isCompound
                                            ? PosLocalization.tr('COMPOUND',
                                                settings: widget.settings)
                                            : PosLocalization.tr('ADDITIVE',
                                                settings: widget.settings),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: group.isCompound
                                              ? const Color(0xFFB45309)
                                              : const Color(0xFF3730A3),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Text(
                                  PosLocalization.trParams(
                                      'Sub-taxes: {items} • Effective: {eff}%',
                                      {
                                        'items': componentsLabel.isEmpty
                                            ? PosLocalization.tr('None',
                                                settings: widget.settings)
                                            : componentsLabel,
                                        'eff': eff.toStringAsFixed(2),
                                      },
                                      settings: widget.settings),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        color: Color(0xFF4F46E5),
                                      ),
                                      tooltip: PosLocalization.tr(
                                          'Edit Tax Group',
                                          settings: widget.settings),
                                      onPressed: () =>
                                          _showTaxGroupDialog(group),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.redAccent,
                                      ),
                                      tooltip: PosLocalization.tr(
                                          'Delete Tax Group',
                                          settings: widget.settings),
                                      onPressed: () async {
                                        if (group.id != null) {
                                          final db = await DatabaseService
                                              .initialize();
                                          await db.deleteTaxGroup(group.id!);
                                          widget.onTaxesChanged();
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
