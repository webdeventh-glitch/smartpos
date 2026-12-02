import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../widgets/data_table_pagination_bar.dart';

class VariationTemplatesScreen extends StatefulWidget {
  final BusinessSettings settings;

  const VariationTemplatesScreen({super.key, required this.settings});

  @override
  State<VariationTemplatesScreen> createState() =>
      _VariationTemplatesScreenState();
}

class _VariationTemplatesScreenState extends State<VariationTemplatesScreen> {
  List<VariationTemplate> _templates = [];
  String _search = '';
  bool _loading = true;
  int _currentPage = 1;
  int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await DatabaseService.initialize();
    final list = await db.getVariationTemplates();
    if (mounted) {
      setState(() {
        _templates = list;
        _loading = false;
      });
    }
  }

  void _openTemplateDialog([VariationTemplate? toEdit]) {
    final nameCtrl = TextEditingController(text: toEdit?.name ?? '');
    final valCtrl = TextEditingController();
    List<String> values = List.from(toEdit?.values ?? []);
    String? nameError;
    String? valuesError;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            surfaceTintColor: Colors.transparent,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          toEdit == null
                              ? PosLocalization.tr('Add Variation Template',
                                  settings: widget.settings)
                              : PosLocalization.tr('Edit Variation Template',
                                  settings: widget.settings),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color:
                                isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close,
                              size: 20,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B)),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _fieldLabel(
                        PosLocalization.tr(
                            'Variation Name * (e.g. Size, Color, Capacity)',
                            settings: widget.settings),
                        isDark: isDark),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      onChanged: (_) {
                        if (nameError != null) {
                          setDlgState(() => nameError = null);
                        }
                      },
                      style: TextStyle(
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A)),
                      decoration: _inputDeco(
                              PosLocalization.tr('e.g. Size',
                                  settings: widget.settings),
                              isDark: isDark)
                          .copyWith(errorText: nameError),
                    ),
                    const SizedBox(height: 16),
                    _fieldLabel(
                        PosLocalization.tr(
                            'Add Variation Values (e.g. Small, Medium, Large)',
                            settings: widget.settings),
                        isDark: isDark),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: valCtrl,
                            onChanged: (_) {
                              if (valuesError != null) {
                                setDlgState(() => valuesError = null);
                              }
                            },
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                            decoration: _inputDeco(
                                    PosLocalization.tr(
                                        'Type a value and click Add',
                                        settings: widget.settings),
                                    isDark: isDark)
                                .copyWith(errorText: valuesError),
                            onSubmitted: (text) {
                              final val = text.trim();
                              if (val.isEmpty) {
                                setDlgState(() =>
                                    valuesError = 'Enter a variation value');
                                return;
                              }
                              if (!values.contains(val)) {
                                setDlgState(() {
                                  values.add(val);
                                  valuesError = null;
                                });
                                valCtrl.clear();
                              } else {
                                setDlgState(
                                    () => valuesError = 'Value already added');
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDark
                                ? const Color(0xFF312E81).withValues(alpha: 0.5)
                                : const Color(0xFFEEF2FF),
                            foregroundColor: isDark
                                ? const Color(0xFF818CF8)
                                : const Color(0xFF4F46E5),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: Text(PosLocalization.tr('Add Value',
                              settings: widget.settings)),
                          onPressed: () {
                            final val = valCtrl.text.trim();
                            if (val.isEmpty) {
                              setDlgState(() =>
                                  valuesError = 'Enter a variation value');
                              return;
                            }
                            if (!values.contains(val)) {
                              setDlgState(() {
                                values.add(val);
                                valuesError = null;
                              });
                              valCtrl.clear();
                            } else {
                              setDlgState(
                                  () => valuesError = 'Value already added');
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Values Tags Container
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      constraints: const BoxConstraints(minHeight: 60),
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
                      child: values.isEmpty
                          ? Center(
                              child: Text(
                                PosLocalization.tr(
                                    'No values added yet. Add at least 1 value.',
                                    settings: widget.settings),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? const Color(0xFF64748B)
                                        : const Color(0xFF94A3B8)),
                              ),
                            )
                          : Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: values
                                  .map(
                                    (v) => Chip(
                                      label: Text(v,
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A))),
                                      backgroundColor: isDark
                                          ? const Color(0xFF1E293B)
                                          : Colors.white,
                                      side: BorderSide(
                                          color: isDark
                                              ? const Color(0xFF334155)
                                              : const Color(0xFFC7D2FE)),
                                      deleteIcon: Icon(Icons.close,
                                          size: 14,
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF64748B)),
                                      onDeleted: () =>
                                          setDlgState(() => values.remove(v)),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text('Cancel',
                              style: TextStyle(
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B))),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            final pendingVal = valCtrl.text.trim();
                            if (pendingVal.isNotEmpty &&
                                !values.contains(pendingVal)) {
                              values.add(pendingVal);
                              valCtrl.clear();
                            }
                            if (name.isEmpty || values.isEmpty) {
                              setDlgState(() {
                                nameError = name.isEmpty
                                    ? 'Variation name is required'
                                    : null;
                                valuesError = values.isEmpty
                                    ? 'Add at least one variation value'
                                    : null;
                              });
                              return;
                            }

                            final db = await DatabaseService.initialize();
                            if (toEdit == null) {
                              await db.addVariationTemplate(VariationTemplate(
                                  name: name, values: values));
                            } else {
                              await db.updateVariationTemplate(
                                  VariationTemplate(
                                      id: toEdit.id,
                                      name: name,
                                      values: values));
                            }

                            if (ctx.mounted) Navigator.pop(ctx);
                            _load();
                          },
                          child: Text(toEdit == null
                              ? 'Save Template'
                              : 'Update Template'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _deleteTemplate(VariationTemplate tmpl) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        title: Text('Delete Template?',
            style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A))),
        content: Text(
            'Are you sure you want to delete variation template "${tmpl.name}"?',
            style: TextStyle(
                color: isDark
                    ? const Color(0xFFCBD5E1)
                    : const Color(0xFF334155))),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: TextStyle(
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && tmpl.id != null) {
      final db = await DatabaseService.initialize();
      await db.deleteVariationTemplate(tmpl.id!);
      _load();
    }
  }

  Widget _fieldLabel(String label, {bool isDark = false}) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
      ),
    );
  }

  InputDecoration _inputDeco(String hint, {bool isDark = false}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
          fontSize: 13,
          color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      isDense: true,
      filled: true,
      fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: Color(0xFF4F46E5), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
          width: 1.4,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
          width: 1.8,
        ),
      ),
      errorStyle: TextStyle(
        color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _templates.where((t) {
      if (_search.isEmpty) return true;
      return t.name.toLowerCase().contains(_search) ||
          t.values.any((v) => v.toLowerCase().contains(_search));
    }).toList();

    final totalFiltered = filtered.length;
    final totalPages = (totalFiltered / _pageSize).ceil();
    final currentPage = totalPages == 0 ? 1 : _currentPage.clamp(1, totalPages);
    final startIndex = (currentPage - 1) * _pageSize;
    final endIndex = min(startIndex + _pageSize, totalFiltered);
    final paginatedTemplates = (startIndex < totalFiltered)
        ? filtered.sublist(startIndex, endIndex)
        : <VariationTemplate>[];

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final subtleBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Page Header
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Variation Templates',
                            settings: widget.settings),
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: textPrimary,
                            letterSpacing: -0.3),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Pre-configure attributes like Size, Color, and Specs for Variable Products.',
                            settings: widget.settings),
                        style: TextStyle(
                            fontSize: 13,
                            color: textSecondary,
                            fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                      PosLocalization.tr('Add Template',
                          settings: widget.settings),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () => _openTemplateDialog(),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Search Bar
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      style: TextStyle(color: textPrimary, fontSize: 13),
                      onChanged: (val) => setState(() {
                        _search = val.trim().toLowerCase();
                        _currentPage = 1;
                      }),
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr(
                            'Search variation templates...',
                            settings: widget.settings),
                        hintStyle:
                            TextStyle(fontSize: 13, color: textSecondary),
                        prefixIcon:
                            Icon(Icons.search, size: 18, color: textSecondary),
                        isDense: true,
                        filled: true,
                        fillColor: subtleBg,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: borderColor)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: borderColor)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF312E81).withValues(alpha: 0.45)
                          : const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      PosLocalization.trParams('{count} Templates defined',
                          {'count': '${filtered.length}'},
                          settings: widget.settings),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? const Color(0xFFA5B4FC)
                              : const Color(0xFF4F46E5)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Data Table
            if (_loading)
              const Center(
                  child: Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator()))
            else if (filtered.isEmpty)
              Container(
                padding: const EdgeInsets.all(40),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  children: [
                    Icon(Icons.style_outlined, size: 48, color: textSecondary),
                    const SizedBox(height: 12),
                    Text(
                        PosLocalization.tr('No Variation Templates Found',
                            settings: widget.settings),
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: textPrimary)),
                    const SizedBox(height: 4),
                    Text(
                        PosLocalization.tr(
                            'Click "Add Template" to configure variation templates.',
                            settings: widget.settings),
                        style: TextStyle(color: textSecondary, fontSize: 13)),
                  ],
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderColor),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x04000000),
                        blurRadius: 6,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(12)),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final minWidth = max(constraints.maxWidth, 640.0);
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: minWidth),
                              child: Table(
                                columnWidths: const {
                                  0: FlexColumnWidth(2.0),
                                  1: FlexColumnWidth(5.5),
                                  2: FlexColumnWidth(1.5),
                                },
                                children: [
                                  TableRow(
                                    decoration: BoxDecoration(color: subtleBg),
                                    children: [
                                      _th(
                                          PosLocalization.tr('Template Name',
                                              settings: widget.settings),
                                          isDark: isDark),
                                      _th(
                                          PosLocalization.tr('Variation Values',
                                              settings: widget.settings),
                                          isDark: isDark),
                                      _th(
                                          PosLocalization.tr('Actions',
                                              settings: widget.settings),
                                          alignRight: true,
                                          isDark: isDark),
                                    ],
                                  ),
                                  ...paginatedTemplates.map((t) {
                                    return TableRow(
                                      decoration: BoxDecoration(
                                        border: Border(
                                            top:
                                                BorderSide(color: borderColor)),
                                      ),
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 14),
                                          child: Text(
                                            t.name,
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13,
                                                color: textPrimary),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 10),
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: t.values
                                                .map(
                                                  (v) => Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? const Color(
                                                                  0xFF312E81)
                                                              .withValues(
                                                                  alpha: 0.45)
                                                          : const Color(
                                                              0xFFEEF2FF),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFF4338CA)
                                                              : const Color(
                                                                  0xFFC7D2FE)),
                                                    ),
                                                    child: Text(
                                                      v,
                                                      style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFFA5B4FC)
                                                              : const Color(
                                                                  0xFF4F46E5)),
                                                    ),
                                                  ),
                                                )
                                                .toList(),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 10),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              IconButton(
                                                tooltip: PosLocalization.tr(
                                                    'Edit Template',
                                                    settings: widget.settings),
                                                icon: Icon(Icons.edit_outlined,
                                                    size: 18,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF818CF8)
                                                        : const Color(
                                                            0xFF4F46E5)),
                                                onPressed: () =>
                                                    _openTemplateDialog(t),
                                              ),
                                              IconButton(
                                                tooltip: PosLocalization.tr(
                                                    'Delete Template',
                                                    settings: widget.settings),
                                                icon: const Icon(
                                                    Icons
                                                        .delete_outline_rounded,
                                                    size: 18,
                                                    color: Color(0xFFDC2626)),
                                                onPressed: () =>
                                                    _deleteTemplate(t),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                  }),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    DataTablePaginationBar(
                      currentPage: currentPage,
                      pageSize: _pageSize,
                      totalItems: totalFiltered,
                      onPageChanged: (newPage) =>
                          setState(() => _currentPage = newPage),
                      onPageSizeChanged: (newSize) => setState(() {
                        _pageSize = newSize;
                        _currentPage = 1;
                      }),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _th(String text, {bool alignRight = false, bool isDark = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Text(
        text,
        textAlign: alignRight ? TextAlign.right : TextAlign.left,
        style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
      ),
    );
  }
}
