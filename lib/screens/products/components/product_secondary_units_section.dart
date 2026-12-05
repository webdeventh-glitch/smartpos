import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/smart_menu_dropdown.dart';

/// Product-wise Secondary Units configuration widget for Add/Edit Product
/// forms. Allows selecting or creating secondary units and configuring custom
/// hierarchical counts relative to the product's Base Unit or another
/// secondary unit (e.g., Biscuit: 1 Pack = 24 Pc; Solar Panel: 1 Pack = 36 Pc,
/// 1 Container = 6 Pack = 216 Pc).
class ProductSecondaryUnitsSection extends StatelessWidget {
  final String baseUnitLabel;
  final List<Unit> dbUnits;
  final List<ProductSecondaryUnit> secondaryUnits;
  final ValueChanged<List<ProductSecondaryUnit>> onChanged;
  final VoidCallback? onCustomUnitCreated;

  const ProductSecondaryUnitsSection({
    super.key,
    required this.baseUnitLabel,
    required this.dbUnits,
    required this.secondaryUnits,
    required this.onChanged,
    this.onCustomUnitCreated,
  });

  String get _baseShort {
    final trimmed = baseUnitLabel.trim();
    if (trimmed.contains('(') && trimmed.contains(')')) {
      return trimmed.split('(').last.replaceAll(')', '').trim();
    }
    return trimmed.isNotEmpty ? trimmed : 'Pc';
  }

  String get _baseCategory =>
      UnitCatalogPresets.resolveCategory(baseUnitLabel, dbUnits: dbUnits);

  List<UnitPreset> _availableSecondaryCatalog() =>
      UnitCatalogPresets.compatibleSecondaryOptionsFor(
        baseUnitLabel,
        dbUnits: dbUnits,
      );

  static bool wouldCreateCycle(
    List<ProductSecondaryUnit> secondaryUnits,
    String unitName,
    String? candidateParent,
    int? editIndex,
  ) {
    final parent = candidateParent?.trim() ?? '';
    if (parent.isEmpty) return false;
    final targetLower = unitName.trim().toLowerCase();
    var cursor = parent.toLowerCase();
    final visited = <String>{targetLower};
    while (cursor.isNotEmpty) {
      if (visited.contains(cursor)) return true;
      visited.add(cursor);
      String? nextParent;
      for (int i = 0; i < secondaryUnits.length; i++) {
        if (i == editIndex) continue;
        final u = secondaryUnits[i];
        if (u.unitName.trim().toLowerCase() == cursor ||
            u.shortName.trim().toLowerCase() == cursor) {
          nextParent = u.parentUnitName?.trim();
          break;
        }
      }
      cursor = nextParent?.toLowerCase() ?? '';
    }
    return false;
  }

  Future<void> _openAddOrEditDialog(
    BuildContext context, {
    int? editIndex,
  }) async {
    final catalog = _availableSecondaryCatalog();
    final baseCategory = _baseCategory;
    await showDialog<void>(
      context: context,
      builder: (_) => _AddOrEditSecondaryUnitDialog(
        baseUnitLabel: baseUnitLabel,
        baseShort: _baseShort,
        baseCategory: baseCategory,
        catalog: catalog,
        dbUnits: dbUnits,
        secondaryUnits: secondaryUnits,
        editIndex: editIndex,
        onChanged: onChanged,
        onCustomUnitCreated: onCustomUnitCreated,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor =
        isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.layers_rounded,
                    size: 18,
                    color: Color(0xFF4F46E5),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr(
                              'Secondary Units (Product-Wise Packaging & Hierarchy)'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          PosLocalization.trParams(
                              'Base Unit: {unit} (1x) • Set custom counts per product (e.g. Pack = 24 Pc, Container = 6 Pack)',
                              {'unit': baseUnitLabel}),
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4F46E5),
                  side: const BorderSide(color: Color(0xFF4F46E5)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(
                  PosLocalization.tr('Add Secondary Unit'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12),
                ),
                onPressed: () => _openAddOrEditDialog(context),
              ),
            ],
          ),
          if (secondaryUnits.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...List.generate(secondaryUnits.length, (i) {
              final sec = secondaryUnits[i];
              final eff = ProductSecondaryUnit.formatQty(
                sec.resolveBaseMultiplier(secondaryUnits),
              );
              final hasParent =
                  (sec.parentUnitName?.trim().isNotEmpty ?? false);
              final conversionSummary = hasParent
                  ? '${ProductSecondaryUnit.formatQty(sec.quantityPerParent)} ${sec.resolveParentShortName(secondaryUnits, _baseShort)} (= $eff $_baseShort total)'
                  : '$eff $_baseShort';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        sec.shortName.isNotEmpty ? sec.shortName : sec.unitName,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF4F46E5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '1 ${sec.unitName} = $conversionSummary',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: PosLocalization.tr('Edit secondary unit'),
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: Color(0xFF0284C7),
                      ),
                      onPressed: () =>
                          _openAddOrEditDialog(context, editIndex: i),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      tooltip: PosLocalization.tr('Remove secondary unit'),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: Color(0xFFEF4444),
                      ),
                      onPressed: () {
                        final next =
                            List<ProductSecondaryUnit>.from(secondaryUnits);
                        final removedName = next[i].unitName.toLowerCase();
                        next.removeAt(i);
                        // If any child referenced the removed unit, re-point it to Base Unit
                        for (int j = 0; j < next.length; j++) {
                          if ((next[j].parentUnitName?.trim().toLowerCase() ??
                                  '') ==
                              removedName) {
                            next[j] = next[j].copyWith(clearParentUnit: true);
                          }
                        }
                        onChanged(next);
                      },
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              );
            }),
          ] else ...[
            const SizedBox(height: 8),
            Text(
              PosLocalization.trParams(
                  'No product-specific secondary units added yet. Product will sell in {unit}.',
                  {'unit': baseUnitLabel}),
              style: TextStyle(fontSize: 11.5, color: textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddOrEditSecondaryUnitDialog extends StatefulWidget {
  final String baseUnitLabel;
  final String baseShort;
  final String baseCategory;
  final List<UnitPreset> catalog;
  final List<Unit> dbUnits;
  final List<ProductSecondaryUnit> secondaryUnits;
  final int? editIndex;
  final ValueChanged<List<ProductSecondaryUnit>> onChanged;
  final VoidCallback? onCustomUnitCreated;

  const _AddOrEditSecondaryUnitDialog({
    required this.baseUnitLabel,
    required this.baseShort,
    required this.baseCategory,
    required this.catalog,
    required this.dbUnits,
    required this.secondaryUnits,
    required this.editIndex,
    required this.onChanged,
    this.onCustomUnitCreated,
  });

  @override
  State<_AddOrEditSecondaryUnitDialog> createState() =>
      _AddOrEditSecondaryUnitDialogState();
}

class _AddOrEditSecondaryUnitDialogState
    extends State<_AddOrEditSecondaryUnitDialog> {
  late bool _isCreatingCustom;
  late String _selectedPresetKey;
  late final TextEditingController _customNameCtrl;
  late final TextEditingController _customShortCtrl;
  late final TextEditingController _qtyCtrl;
  String? _selectedParent;
  late bool _allowDecimal;
  bool _saveToGlobalCatalog = true;
  String? _errorMsg;
  String? _lastAutoQty;

  void _applyPresetDefaults(UnitPreset? preset, {bool forceAllowDec = true}) {
    if (preset == null) return;
    final suggested = UnitCatalogPresets.suggestedMultiplier(
      preset.actualName,
      widget.baseUnitLabel,
      dbUnits: widget.dbUnits,
    );
    final current = _qtyCtrl.text.trim();
    if (suggested != null &&
        suggested > 0 &&
        (current.isEmpty || current == _lastAutoQty)) {
      final formatted = ProductSecondaryUnit.formatQty(suggested);
      _qtyCtrl.text = formatted;
      _lastAutoQty = formatted;
    } else if (suggested == null && current == _lastAutoQty) {
      _qtyCtrl.clear();
      _lastAutoQty = null;
    }
    if (forceAllowDec) {
      _allowDecimal = preset.allowDecimal;
    }
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.editIndex != null
        ? widget.secondaryUnits[widget.editIndex!]
        : null;
    final catalog = widget.catalog;

    _isCreatingCustom = existing != null &&
        !catalog.any(
          (p) =>
              p.actualName.toLowerCase() == existing.unitName.toLowerCase() ||
              p.shortName.toLowerCase() == existing.shortName.toLowerCase(),
        );

    final existingLowerNames = widget.secondaryUnits
        .map((u) => u.unitName.trim().toLowerCase())
        .toSet();
    final firstUnusedPreset = catalog.cast<UnitPreset?>().firstWhere(
          (p) => !existingLowerNames.contains(p!.actualName.toLowerCase()),
          orElse: () => catalog.isNotEmpty ? catalog.first : null,
        );

    _selectedPresetKey = existing != null
        ? (catalog
                .cast<UnitPreset?>()
                .firstWhere(
                  (p) =>
                      p!.actualName.toLowerCase() ==
                          existing.unitName.toLowerCase() ||
                      p.shortName.toLowerCase() ==
                          existing.shortName.toLowerCase(),
                  orElse: () => null,
                )
                ?.actualName ??
            (firstUnusedPreset?.actualName ?? ''))
        : (firstUnusedPreset?.actualName ?? '');

    _customNameCtrl = TextEditingController(text: existing?.unitName ?? '');
    _customShortCtrl = TextEditingController(text: existing?.shortName ?? '');
    _qtyCtrl = TextEditingController(
      text: existing != null
          ? ProductSecondaryUnit.formatQty(existing.quantityPerParent)
          : '',
    );
    _selectedParent = (existing?.parentUnitName?.trim().isNotEmpty ?? false)
        ? existing!.parentUnitName!.trim()
        : null;
    _allowDecimal =
        existing?.allowDecimal ?? (firstUnusedPreset?.allowDecimal ?? false);
    if (existing == null && !_isCreatingCustom) {
      final match = catalog.cast<UnitPreset?>().firstWhere(
            (p) => p!.actualName == _selectedPresetKey,
            orElse: () => null,
          );
      _applyPresetDefaults(match);
    }
  }

  @override
  void dispose() {
    _customNameCtrl.dispose();
    _customShortCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.editIndex != null
        ? widget.secondaryUnits[widget.editIndex!]
        : null;
    final catalog = widget.catalog;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseDisplay = widget.baseUnitLabel.trim().isNotEmpty
        ? widget.baseUnitLabel.trim()
        : 'Piece (Pc)';

    final selectedPreset = catalog.cast<UnitPreset?>().firstWhere(
          (p) => p!.actualName == _selectedPresetKey,
          orElse: () => catalog.isNotEmpty ? catalog.first : null,
        );
    final unitName = _isCreatingCustom
        ? _customNameCtrl.text.trim()
        : (selectedPreset?.actualName ?? '');
    final shortName = _isCreatingCustom
        ? (_customShortCtrl.text.trim().isNotEmpty
            ? _customShortCtrl.text.trim()
            : unitName)
        : (selectedPreset?.shortName ?? '');
    final parsedQty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;

    final parentOptions = <String?>[
      null,
      for (int i = 0; i < widget.secondaryUnits.length; i++)
        if (i != widget.editIndex &&
            !ProductSecondaryUnitsSection.wouldCreateCycle(
              widget.secondaryUnits,
              unitName,
              widget.secondaryUnits[i].unitName,
              widget.editIndex,
            ))
          widget.secondaryUnits[i].unitName,
    ];
    final effectiveParent =
        (_selectedParent != null && parentOptions.contains(_selectedParent))
            ? _selectedParent
            : null;

    final draftList = List<ProductSecondaryUnit>.from(widget.secondaryUnits);
    final draftItem = ProductSecondaryUnit(
      unitName: unitName.isNotEmpty ? unitName : 'Secondary Unit',
      shortName: shortName.isNotEmpty ? shortName : 'Unit',
      quantityPerParent: parsedQty > 0 ? parsedQty : 1.0,
      parentUnitName: effectiveParent,
      allowDecimal: _allowDecimal,
    );
    if (widget.editIndex != null && widget.editIndex! < draftList.length) {
      draftList[widget.editIndex!] = draftItem;
    } else {
      draftList.add(draftItem);
    }
    final effBase = draftItem.resolveBaseMultiplier(draftList);
    final parentShort =
        draftItem.resolveParentShortName(draftList, widget.baseShort);

    return AlertDialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.layers_rounded,
              color: Color(0xFF4F46E5),
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.editIndex == null
                  ? PosLocalization.tr('Add Secondary Unit (Product-Wise)')
                  : PosLocalization.trParams('Edit Secondary Unit: {name}',
                      {'name': existing!.unitName}),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 470,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_errorMsg != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _errorMsg!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFDC2626),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.straighten_rounded,
                      size: 16,
                      color: Color(0xFF4F46E5),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.trParams(
                                'Product Base Unit: {unit}',
                                {'unit': baseDisplay}),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.trParams(
                                'Smart Filter: {cat} — only related units shown',
                                {
                                  'cat': PosLocalization.tr(
                                      UnitCatalogPresets.categoryLabel(
                                          widget.baseCategory))
                                }),
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    selected: !_isCreatingCustom,
                    label: Text(PosLocalization.tr('Select Secondary Unit')),
                    onSelected: (_) => setState(() {
                      _isCreatingCustom = false;
                      final match = catalog.cast<UnitPreset?>().firstWhere(
                            (p) => p!.actualName == _selectedPresetKey,
                            orElse: () => null,
                          );
                      _applyPresetDefaults(match,
                          forceAllowDec: widget.editIndex == null);
                    }),
                  ),
                  ChoiceChip(
                    selected: _isCreatingCustom,
                    label: Text(PosLocalization.tr('+ Create New Unit')),
                    onSelected: (_) => setState(() {
                      _isCreatingCustom = true;
                      if (_qtyCtrl.text.trim() == _lastAutoQty) {
                        _qtyCtrl.clear();
                        _lastAutoQty = null;
                      }
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!_isCreatingCustom) ...[
                SmartMenuDropdown<String>(
                  value: _selectedPresetKey,
                  items: catalog.map((p) => p.actualName).toList(),
                  labelBuilder: (name) {
                    final match = catalog.cast<UnitPreset?>().firstWhere(
                          (p) => p!.actualName == name,
                          orElse: () => null,
                        );
                    if (match == null) return name;
                    final roleTag = match.unitRole == UnitRole.base
                        ? ' • ${PosLocalization.tr('Unit')}'
                        : '';
                    return '${match.actualName} (${match.shortName})$roleTag';
                  },
                  decoration: InputDecoration(
                    labelText: PosLocalization.tr('Secondary Unit *'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (val) => setState(() {
                    _selectedPresetKey = val;
                    _errorMsg = null;
                    final match = catalog.cast<UnitPreset?>().firstWhere(
                          (p) => p!.actualName == val,
                          orElse: () => null,
                        );
                    if (widget.editIndex == null) {
                      _applyPresetDefaults(match);
                    }
                  }),
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _customNameCtrl,
                        onChanged: (_) => setState(() => _errorMsg = null),
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr(
                              'Unit Name (e.g. Container) *'),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _customShortCtrl,
                        onChanged: (_) => setState(() => _errorMsg = null),
                        decoration: InputDecoration(
                          labelText: PosLocalization.tr('Short Code *'),
                          hintText: 'Cnt',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: _saveToGlobalCatalog,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    PosLocalization.tr(
                        'Also save to Secondary Units catalog for future products'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onChanged: (v) =>
                      setState(() => _saveToGlobalCatalog = v ?? true),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qtyCtrl,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() => _errorMsg = null),
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Count / Quantity *'),
                        hintText: 'e.g. 24, 36, 6',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: SmartMenuDropdown<String?>(
                      value: effectiveParent,
                      items: parentOptions,
                      labelBuilder: (opt) => opt == null
                          ? PosLocalization.trParams(
                              '{base} (Base Unit)', {'base': baseDisplay})
                          : PosLocalization.trParams(
                              '{unit} (Secondary)', {'unit': opt}),
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Based On Unit *'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) => setState(() => _selectedParent = val),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                value: _allowDecimal,
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  PosLocalization.tr(
                      'Allow decimal quantities on POS for this secondary unit'),
                  style: const TextStyle(fontSize: 12),
                ),
                onChanged: (v) => setState(() => _allowDecimal = v ?? false),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  parsedQty > 0 && unitName.isNotEmpty
                      ? (effectiveParent == null
                          ? PosLocalization.trParams(
                              'Conversion: 1 {unit} ({short}) = {eff} {base}', {
                              'unit': unitName,
                              'short': shortName,
                              'eff': ProductSecondaryUnit.formatQty(effBase),
                              'base': widget.baseShort,
                            })
                          : PosLocalization.trParams(
                              'Conversion: 1 {unit} ({short}) = {qty} {parent} (= {eff} {base} total)',
                              {
                                  'unit': unitName,
                                  'short': shortName,
                                  'qty':
                                      ProductSecondaryUnit.formatQty(parsedQty),
                                  'parent': parentShort,
                                  'eff':
                                      ProductSecondaryUnit.formatQty(effBase),
                                  'base': widget.baseShort,
                                }))
                      : PosLocalization.tr(
                          'Enter count (e.g. 24 or 36) to preview base unit total.'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(PosLocalization.tr('Cancel')),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF4F46E5),
            foregroundColor: Colors.white,
          ),
          onPressed: () async {
            if (unitName.isEmpty) {
              setState(() => _errorMsg =
                  PosLocalization.tr('Secondary unit name is required.'));
              return;
            }
            if (unitName.toLowerCase() == widget.baseShort.toLowerCase() ||
                unitName.toLowerCase() ==
                    widget.baseUnitLabel
                        .split('(')
                        .first
                        .trim()
                        .toLowerCase()) {
              setState(() => _errorMsg = PosLocalization.tr(
                  'Secondary unit cannot be the same as Base Unit.'));
              return;
            }
            if (parsedQty <= 0) {
              setState(() => _errorMsg =
                  PosLocalization.tr('Please enter a valid count > 0.'));
              return;
            }
            final dupIdx = widget.secondaryUnits.indexWhere(
              (u) => u.unitName.trim().toLowerCase() == unitName.toLowerCase(),
            );
            if (dupIdx != -1 && dupIdx != widget.editIndex) {
              setState(
                () => _errorMsg = PosLocalization.trParams(
                    '"{name}" is already added for this product.',
                    {'name': unitName}),
              );
              return;
            }
            if (ProductSecondaryUnitsSection.wouldCreateCycle(
              widget.secondaryUnits,
              unitName,
              effectiveParent,
              widget.editIndex,
            )) {
              setState(
                () => _errorMsg = PosLocalization.tr(
                    'Circular parent chain detected. Choose a lower unit.'),
              );
              return;
            }

            if (_isCreatingCustom && _saveToGlobalCatalog) {
              final existsInDb = widget.dbUnits.any(
                (u) =>
                    u.actualName.trim().toLowerCase() == unitName.toLowerCase(),
              );
              if (!existsInDb) {
                final db = await DatabaseService.initialize();
                await db.addUnit(
                  Unit(
                    actualName: unitName,
                    shortName: shortName,
                    allowDecimal: _allowDecimal,
                    unitRole: UnitRole.secondary,
                    category: widget.baseCategory,
                  ),
                );
                widget.onCustomUnitCreated?.call();
              }
            }

            final entry = ProductSecondaryUnit(
              unitName: unitName,
              shortName: shortName,
              quantityPerParent: parsedQty,
              parentUnitName: effectiveParent,
              allowDecimal: _allowDecimal,
            );
            final next = List<ProductSecondaryUnit>.from(widget.secondaryUnits);
            if (widget.editIndex != null) {
              next[widget.editIndex!] = entry;
            } else {
              next.add(entry);
            }
            widget.onChanged(next);
            if (context.mounted) Navigator.pop(context);
          },
          child: Text(widget.editIndex == null
              ? PosLocalization.tr('Add Unit')
              : PosLocalization.tr('Save Changes')),
        ),
      ],
    );
  }
}
