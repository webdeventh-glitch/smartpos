import 'dart:math';
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../navigation/app_routes.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../utils/input_validators.dart';
import '../../widgets/data_table_pagination_bar.dart';
import '../../widgets/smart_menu_dropdown.dart';

class WarrantiesScreen extends StatefulWidget {
  final BusinessSettings settings;

  const WarrantiesScreen({super.key, required this.settings});

  @override
  State<WarrantiesScreen> createState() => _WarrantiesScreenState();
}

class _WarrantiesScreenState extends State<WarrantiesScreen> {
  List<Warranty> _warranties = [];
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
    final list = await db.getWarranties();
    if (mounted) {
      setState(() {
        _warranties = list;
        _loading = false;
      });
    }
  }

  bool get _canWriteCatalog => RoutePermissions.hasAnyPerm(
        AuthService.currentUser,
        const ['product.create', 'product.edit'],
      );
  bool get _canDeleteCatalog => RoutePermissions.hasAnyPerm(
        AuthService.currentUser,
        const ['product.delete', 'product.edit'],
      );

  Future<void> _openWarrantyDialog([Warranty? toEdit]) async {
    if (!_canWriteCatalog) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access Denied: Missing product edit permission.'),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nameCtrl = TextEditingController(text: toEdit?.name ?? '');
    final descCtrl = TextEditingController(text: toEdit?.description ?? '');
    final durCtrl = TextEditingController(
        text: toEdit != null ? toEdit.duration.toString() : '12');
    String durationType = toEdit?.durationType ?? 'months';
    String? nameError;
    String? durError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Dialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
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
                            ? PosLocalization.tr('Add Warranty Policy',
                                settings: widget.settings)
                            : PosLocalization.tr('Edit Warranty Policy',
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
                          'Warranty Name * (e.g. 1 Year Standard Warranty)',
                          settings: widget.settings),
                      isDark),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    inputFormatters: InputValidators.titleCaseFormatters,
                    onChanged: (_) {
                      if (nameError != null) {
                        setDlgState(() => nameError = null);
                      }
                    },
                    style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white : const Color(0xFF0F172A)),
                    decoration: _inputDeco(
                            PosLocalization.tr('e.g. 1 Year Standard Warranty',
                                settings: widget.settings),
                            isDark)
                        .copyWith(errorText: nameError),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel(
                                '${PosLocalization.tr('Duration', settings: widget.settings)} *',
                                isDark),
                            const SizedBox(height: 6),
                            TextField(
                              controller: durCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters:
                                  InputValidators.integerFormatters,
                              onChanged: (_) {
                                if (durError != null) {
                                  setDlgState(() => durError = null);
                                }
                              },
                              style: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A)),
                              decoration: _inputDeco('12', isDark)
                                  .copyWith(errorText: durError),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel(
                                PosLocalization.tr('Duration Type',
                                    settings: widget.settings),
                                isDark),
                            const SizedBox(height: 6),
                            SmartMenuDropdown<String>(
                              value: durationType,
                              items: const ['days', 'months', 'years'],
                              textStyle: TextStyle(
                                  fontSize: 13,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A)),
                              decoration: _inputDeco(
                                  PosLocalization.tr('Type',
                                      settings: widget.settings),
                                  isDark),
                              labelBuilder: (t) => PosLocalization.tr(
                                  t.toUpperCase(),
                                  settings: widget.settings),
                              onChanged: (val) =>
                                  setDlgState(() => durationType = val),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _fieldLabel(
                      PosLocalization.tr('Terms & Conditions / Description',
                          settings: widget.settings),
                      isDark),
                  const SizedBox(height: 6),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white : const Color(0xFF0F172A)),
                    decoration: _inputDeco(
                        PosLocalization.tr('Optional policy coverage details',
                            settings: widget.settings),
                        isDark),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                            PosLocalization.tr('Cancel',
                                settings: widget.settings),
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
                          final name =
                              InputValidators.toTitleCase(nameCtrl.text);
                          final dur = int.tryParse(durCtrl.text.trim()) ?? 0;
                          final nameErr = InputValidators.personOrTitleName(
                            name,
                            label: 'Warranty Name',
                          );
                          if (nameErr != null || dur <= 0) {
                            setDlgState(() {
                              nameError = nameErr;
                              durError = dur <= 0
                                  ? PosLocalization.tr(
                                      'Duration must be greater than 0',
                                      settings: widget.settings,
                                    )
                                  : null;
                            });
                            return;
                          }

                          final db = await DatabaseService.initialize();
                          if (toEdit == null) {
                            await db.addWarranty(Warranty(
                              name: name,
                              description: descCtrl.text.trim(),
                              duration: dur,
                              durationType: durationType,
                            ));
                          } else {
                            await db.updateWarranty(Warranty(
                              id: toEdit.id,
                              name: name,
                              description: descCtrl.text.trim(),
                              duration: dur,
                              durationType: durationType,
                            ));
                          }

                          if (ctx.mounted) Navigator.pop(ctx);
                          _load();
                        },
                        child: Text(toEdit == null
                            ? PosLocalization.tr('Save Warranty',
                                settings: widget.settings)
                            : PosLocalization.tr('Update Warranty',
                                settings: widget.settings)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _deleteWarranty(Warranty warranty) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
            PosLocalization.tr('Delete Warranty?', settings: widget.settings)),
        content: Text(PosLocalization.trParams(
            'Are you sure you want to delete warranty "{name}"?',
            {'name': warranty.name},
            settings: widget.settings)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                  PosLocalization.tr('Cancel', settings: widget.settings))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                Text(PosLocalization.tr('Delete', settings: widget.settings)),
          ),
        ],
      ),
    );

    if (confirm == true && warranty.id != null) {
      final db = await DatabaseService.initialize();
      await db.deleteWarranty(warranty.id!);
      _load();
    }
  }

  Widget _fieldLabel(String label, bool isDark) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
      ),
    );
  }

  InputDecoration _inputDeco(String hint, bool isDark) {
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _warranties.where((w) {
      if (_search.isEmpty) return true;
      return w.name.toLowerCase().contains(_search) ||
          w.description.toLowerCase().contains(_search);
    }).toList();

    final totalFiltered = filtered.length;
    final totalPages = (totalFiltered / _pageSize).ceil();
    final currentPage = totalPages == 0 ? 1 : _currentPage.clamp(1, totalPages);
    final startIndex = (currentPage - 1) * _pageSize;
    final endIndex = min(startIndex + _pageSize, totalFiltered);
    final paginatedWarranties = (startIndex < totalFiltered)
        ? filtered.sublist(startIndex, endIndex)
        : <Warranty>[];

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Page Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr('Warranties & Guarantees',
                            settings: widget.settings),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        PosLocalization.tr(
                            'Manage customer warranty policies, repair terms, and replacement durations.',
                            settings: widget.settings),
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : Colors.grey.shade600,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (_canWriteCatalog)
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
                        PosLocalization.tr('Add Warranty',
                            settings: widget.settings),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    onPressed: () => _openWarrantyDialog(),
                  ),
              ],
            ),
            const SizedBox(height: 20),

            // Search Bar
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A)),
                      onChanged: (val) => setState(() {
                        _search = val.trim().toLowerCase();
                        _currentPage = 1;
                      }),
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr(
                            'Search warranty policies...',
                            settings: widget.settings),
                        hintStyle: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8)),
                        prefixIcon: Icon(Icons.search,
                            size: 18,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF94A3B8)),
                        isDense: true,
                        filled: true,
                        fillColor:
                            isDark ? const Color(0xFF0F172A) : Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: 10, horizontal: 12),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0))),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0))),
                        focusedBorder: const OutlineInputBorder(
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                            borderSide: BorderSide(
                                color: Color(0xFF4F46E5), width: 1.5)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF312E81).withValues(alpha: 0.4)
                          : const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: isDark
                              ? const Color(0xFF4338CA)
                              : const Color(0xFFC7D2FE)),
                    ),
                    child: Text(
                      PosLocalization.trParams('{count} Policies active',
                          {'count': '${filtered.length}'},
                          settings: widget.settings),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? const Color(0xFF818CF8)
                            : const Color(0xFF4F46E5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Warranties Table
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
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.verified_outlined,
                        size: 48,
                        color: isDark
                            ? const Color(0xFF64748B)
                            : Colors.grey.shade400),
                    const SizedBox(height: 12),
                    Text(
                      PosLocalization.tr('No Warranties Found',
                          settings: widget.settings),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      PosLocalization.tr(
                          'Click "Add Warranty" to define your coverage policies.',
                          settings: widget.settings),
                      style: TextStyle(
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : Colors.grey.shade600,
                          fontSize: 13),
                    ),
                  ],
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                        color: isDark
                            ? Colors.black.withValues(alpha: 0.2)
                            : const Color(0x04000000),
                        blurRadius: 6,
                        offset: const Offset(0, 2)),
                  ],
                ),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(12)),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final minWidth = max(constraints.maxWidth, 680.0);
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: minWidth),
                              child: Table(
                                columnWidths: const {
                                  0: FlexColumnWidth(2.5),
                                  1: FlexColumnWidth(1.8),
                                  2: FlexColumnWidth(3.5),
                                  3: FlexColumnWidth(1.5),
                                },
                                children: [
                                  TableRow(
                                    decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFFF8FAFC)),
                                    children: [
                                      _th(
                                          PosLocalization.tr('Warranty Name',
                                              settings: widget.settings),
                                          isDark: isDark),
                                      _th(
                                          PosLocalization.tr('Duration',
                                              settings: widget.settings),
                                          isDark: isDark),
                                      _th(
                                          PosLocalization.tr(
                                              'Description / Terms',
                                              settings: widget.settings),
                                          isDark: isDark),
                                      _th(
                                          PosLocalization.tr('Actions',
                                              settings: widget.settings),
                                          alignRight: true,
                                          isDark: isDark),
                                    ],
                                  ),
                                  ...paginatedWarranties.map((w) {
                                    return TableRow(
                                      decoration: BoxDecoration(
                                        border: Border(
                                            top: BorderSide(
                                                color: isDark
                                                    ? const Color(0xFF334155)
                                                    : const Color(0xFFE2E8F0))),
                                      ),
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 14),
                                          child: Text(
                                            w.name.trim().toLowerCase() ==
                                                    'no warranty'
                                                ? PosLocalization.tr(
                                                    'No Warranty',
                                                    settings: widget.settings)
                                                : w.name,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A),
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 14),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF064E3B)
                                                      .withValues(alpha: 0.4)
                                                  : const Color(0xFFECFDF5),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: isDark
                                                    ? const Color(0xFF047857)
                                                    : const Color(0xFFA7F3D0),
                                              ),
                                            ),
                                            child: Text(
                                              w.duration > 0
                                                  ? PosLocalization.trParams(
                                                      '{count} {unit}',
                                                      {
                                                        'count':
                                                            '${w.duration}',
                                                        'unit':
                                                            PosLocalization.tr(
                                                          switch (w.durationType
                                                              .trim()
                                                              .toLowerCase()) {
                                                            'days' => 'Days',
                                                            'years' => 'Years',
                                                            _ => 'Months',
                                                          },
                                                          settings:
                                                              widget.settings,
                                                        ),
                                                      },
                                                      settings: widget.settings,
                                                    )
                                                  : PosLocalization.tr(
                                                      'No Warranty',
                                                      settings:
                                                          widget.settings),
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: isDark
                                                    ? const Color(0xFF34D399)
                                                    : const Color(0xFF059669),
                                              ),
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 14),
                                          child: Text(
                                            w.description.isNotEmpty
                                                ? w.description
                                                : '-',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: isDark
                                                    ? const Color(0xFF94A3B8)
                                                    : const Color(0xFF64748B)),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 10),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.end,
                                            children: [
                                              if (_canWriteCatalog)
                                                IconButton(
                                                  tooltip: PosLocalization.tr(
                                                      'Edit Warranty'),
                                                  icon: Icon(
                                                      Icons.edit_outlined,
                                                      size: 18,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF818CF8)
                                                          : const Color(
                                                              0xFF4F46E5)),
                                                  onPressed: () =>
                                                      _openWarrantyDialog(w),
                                                ),
                                              if (_canDeleteCatalog)
                                                IconButton(
                                                  tooltip: PosLocalization.tr(
                                                      'Delete Warranty'),
                                                  icon: Icon(
                                                      Icons
                                                          .delete_outline_rounded,
                                                      size: 18,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFFF87171)
                                                          : const Color(
                                                              0xFFDC2626)),
                                                  onPressed: () =>
                                                      _deleteWarranty(w),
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

  Widget _th(String text, {bool alignRight = false, required bool isDark}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Text(
        text,
        textAlign: alignRight ? TextAlign.end : TextAlign.start,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
        ),
      ),
    );
  }
}
