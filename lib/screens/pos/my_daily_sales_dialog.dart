import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/print_service.dart';
import '../../utils/currency_formatter.dart';
import '../../widgets/universal_print_preview_dialog.dart';

/// Self-service daily sales & cash handover dialog strictly scoped to the
/// currently signed-in cashier. Safe when `report.view` / profit / cost
/// permissions are disabled.
class MyDailySalesDialog extends StatefulWidget {
  final BusinessSettings settings;

  const MyDailySalesDialog({super.key, required this.settings});

  @override
  State<MyDailySalesDialog> createState() => _MyDailySalesDialogState();
}

class _MyDailySalesDialogState extends State<MyDailySalesDialog> {
  String _mode = 'today'; // 'today', 'yesterday', 'date'
  DateTime _selectedDate = DateTime.now();
  bool _loading = true;
  bool _blindLockedToday = false;
  Map<String, dynamic> _report = const {};

  String get _cashierDisplayName {
    final u = AuthService.currentUser;
    if (u == null) return 'Cashier';
    return u.name.trim().isNotEmpty ? u.name.trim() : u.username.trim();
  }

  List<String> get _cashierAliases {
    final u = AuthService.currentUser;
    if (u == null) return const ['Cashier'];
    final aliases = <String>{};
    if (u.name.trim().isNotEmpty) aliases.add(u.name.trim());
    if (u.username.trim().isNotEmpty) aliases.add(u.username.trim());
    if (aliases.isEmpty) aliases.add('Cashier');
    return aliases.toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final dayStart =
        DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final dayEnd = DateTime(
        _selectedDate.year, _selectedDate.month, _selectedDate.day, 23, 59, 59);

    final db = await DatabaseService.initialize();
    final rep = await db.getMyDailySalesReport(
      cashierAliases: _cashierAliases,
      startDate: dayStart,
      endDate: dayEnd,
    );

    bool blindLocked = false;
    final user = AuthService.currentUser;
    final canBypassBlind = (user?.isSuperAdmin ?? false) ||
        (user?.hasPermission('report.view') ?? false);
    if (widget.settings.blindRegisterClosing && !canBypassBlind) {
      final activeReg = await db.getActiveRegister();
      if (activeReg != null) {
        final openedDay = activeReg.openedAt.length >= 10
            ? activeReg.openedAt.substring(0, 10)
            : '';
        final targetDay = DateFormat('yyyy-MM-dd').format(dayStart);
        if (openedDay.isEmpty || targetDay.compareTo(openedDay) >= 0) {
          blindLocked = true;
        }
      }
    }

    if (mounted) {
      setState(() {
        _report = rep;
        _blindLockedToday = blindLocked;
        _loading = false;
      });
    }
  }

  Future<void> _pickSingleDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      setState(() {
        _mode = 'date';
        _selectedDate = picked;
      });
      await _load();
    }
  }

  void _selectRelative(String mode) {
    final now = DateTime.now();
    setState(() {
      _mode = mode;
      _selectedDate =
          mode == 'yesterday' ? now.subtract(const Duration(days: 1)) : now;
    });
    _load();
  }

  String _periodLabel() => DateFormat('dd MMM yyyy').format(_selectedDate);

  void _openPrintPreview() {
    final cur = widget.settings.currencySymbol;
    final period = _periodLabel();
    final summary =
        (_report['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final invoices = ((_report['invoices'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();

    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'My Daily Sales - $_cashierDisplayName ($period)',
        defaultPaperSize: widget.settings.receiptPaperSize,
        settings: widget.settings,
        htmlGenerator: (paperSize) =>
            PrintService.generateCashierDailySalesHtml(
          reportData: _report,
          settings: widget.settings,
          period: period,
          cashierLabel: _cashierDisplayName,
          paperSize: paperSize,
          hideExpectedCash: _blindLockedToday,
        ),
        pdfGenerator: (_) => PdfExportService.generateReportPdf(
          title: 'Cashier Daily Sales - $_cashierDisplayName',
          subtitle: 'Date: $period',
          settings: widget.settings,
          summaryMetrics: {
            'Total Bills': '${summary['invoiceCount'] ?? 0}',
            'Gross Sales': CurrencyFormatter.exact(
              ((summary['grossSales'] as num?)?.toDouble() ?? 0.0),
              currency: cur,
            ),
            'Net Cash Handover': _blindLockedToday
                ? 'Hidden (Blind Shift)'
                : CurrencyFormatter.exact(
                    ((summary['netCashHandover'] as num?)?.toDouble() ?? 0.0),
                    currency: cur,
                  ),
          },
          headers: const [
            'Invoice #',
            'Customer',
            'Method',
            'Total',
            'Paid',
            'Due'
          ],
          rows: invoices
              .map((inv) => [
                    '${inv['invoice_no'] ?? '-'}',
                    '${inv['customer_name'] ?? 'Walk-in'}',
                    '${inv['payment_method'] ?? 'cash'}'.toUpperCase(),
                    CurrencyFormatter.exact(
                      ((inv['total_amount'] as num?)?.toDouble() ?? 0.0),
                      currency: cur,
                    ),
                    CurrencyFormatter.exact(
                      ((inv['paid_amount'] as num?)?.toDouble() ?? 0.0),
                      currency: cur,
                    ),
                    CurrencyFormatter.exact(
                      ((inv['due_amount'] as num?)?.toDouble() ?? 0.0),
                      currency: cur,
                    ),
                  ])
              .toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cur = widget.settings.currencySymbol;
    final summary =
        (_report['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final invoices = ((_report['invoices'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();

    final invoiceCount = (summary['invoiceCount'] as num?)?.toInt() ?? 0;
    final grossSales = (summary['grossSales'] as num?)?.toDouble() ?? 0.0;
    final cashSales = (summary['cashSales'] as num?)?.toDouble() ?? 0.0;
    final cardBank = (summary['cardBankSales'] as num?)?.toDouble() ?? 0.0;
    final khataRec =
        ((summary['khataCashCollected'] as num?)?.toDouble() ?? 0.0) +
            ((summary['khataBankCollected'] as num?)?.toDouble() ?? 0.0);
    final creditDue = (summary['creditDue'] as num?)?.toDouble() ?? 0.0;
    final cashRefExp = ((summary['cashRefunds'] as num?)?.toDouble() ?? 0.0) +
        ((summary['cashExpenses'] as num?)?.toDouble() ?? 0.0);
    final netCashHandover =
        (summary['netCashHandover'] as num?)?.toDouble() ?? 0.0;

    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Dialog(
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.receipt_long_rounded,
                        color: Color(0xFF4F46E5), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          PosLocalization.tr('My Daily Sales & Cash Handover',
                              settings: widget.settings),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          'Cashier: $_cashierDisplayName • Date: ${_periodLabel()}',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: PosLocalization.tr('Refresh'),
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: PosLocalization.tr('Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Date Switcher Bar
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _dateChip('today', 'Today', () => _selectRelative('today')),
                  _dateChip('yesterday', 'Yesterday',
                      () => _selectRelative('yesterday')),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _mode == 'date'
                          ? const Color(0xFF4F46E5).withValues(alpha: 0.12)
                          : null,
                      side: BorderSide(
                        color: _mode == 'date'
                            ? const Color(0xFF4F46E5)
                            : borderCol,
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                    ),
                    onPressed: _pickSingleDate,
                    icon: const Icon(Icons.calendar_today_rounded, size: 15),
                    label: Text(
                      _mode == 'date' ? _periodLabel() : 'Pick Date',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (_blindLockedToday)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7)
                        .withValues(alpha: isDark ? 0.16 : 0.8),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFF59E0B)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.visibility_off_rounded,
                          size: 16, color: Color(0xFFD97706)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Blind Shift Closing is active: cash drawer totals remain hidden until you close your shift.',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),

              // Body
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                _kpi(
                                  'My Bills / Gross Sales',
                                  '$invoiceCount bills • ${CurrencyFormatter.exact(grossSales, currency: cur)}',
                                  const Color(0xFF4F46E5),
                                  isDark,
                                  borderCol,
                                ),
                                _kpi(
                                  'Cash Sales',
                                  _blindLockedToday
                                      ? 'Hidden'
                                      : CurrencyFormatter.exact(cashSales,
                                          currency: cur),
                                  const Color(0xFF0284C7),
                                  isDark,
                                  borderCol,
                                ),
                                _kpi(
                                  'Card / Bank / Khata Rec.',
                                  CurrencyFormatter.exact(cardBank + khataRec,
                                      currency: cur),
                                  const Color(0xFF0EA5E9),
                                  isDark,
                                  borderCol,
                                ),
                                _kpi(
                                  'Udhaar Due / Cash Exp & Ref',
                                  'Due: ${CurrencyFormatter.exact(creditDue, currency: cur)} | Out: ${_blindLockedToday ? 'Hidden' : CurrencyFormatter.exact(cashRefExp, currency: cur)}',
                                  const Color(0xFFD97706),
                                  isDark,
                                  borderCol,
                                ),
                                _kpi(
                                  'NET CASH IN HAND',
                                  _blindLockedToday
                                      ? 'Hidden (Blind Shift)'
                                      : CurrencyFormatter.exact(netCashHandover,
                                          currency: cur),
                                  const Color(0xFF059669),
                                  isDark,
                                  borderCol,
                                  highlight: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Bills Issued by $_cashierDisplayName (${invoices.length})',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (invoices.isEmpty)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 20),
                                child: Text(
                                  'No finalized sales recorded under your account on ${_periodLabel()}.',
                                  style: TextStyle(
                                      fontSize: 12.5, color: textSecondary),
                                ),
                              )
                            else
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DataTable(
                                  headingRowHeight: 36,
                                  dataRowMinHeight: 36,
                                  dataRowMaxHeight: 44,
                                  columns: [
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Invoice #',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Time',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Customer',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                    DataColumn(
                                        label: Text(
                                            PosLocalization.tr('Method',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                    DataColumn(
                                        numeric: true,
                                        label: Text(
                                            PosLocalization.tr('Total',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                    DataColumn(
                                        numeric: true,
                                        label: Text(
                                            PosLocalization.tr('Paid',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                    DataColumn(
                                        numeric: true,
                                        label: Text(
                                            PosLocalization.tr('Due',
                                                settings: widget.settings),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 11.5))),
                                  ],
                                  rows: invoices.map((inv) {
                                    final dt = DateTime.tryParse(
                                        '${inv['created_at'] ?? ''}');
                                    final timeStr = dt != null
                                        ? DateFormat('hh:mm a').format(dt)
                                        : '-';
                                    final tot = (inv['total_amount'] as num?)
                                            ?.toDouble() ??
                                        0.0;
                                    final paid = (inv['paid_amount'] as num?)
                                            ?.toDouble() ??
                                        0.0;
                                    final due = (inv['due_amount'] as num?)
                                            ?.toDouble() ??
                                        0.0;
                                    return DataRow(cells: [
                                      DataCell(Text(
                                          '${inv['invoice_no'] ?? '-'}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12))),
                                      DataCell(Text(timeStr,
                                          style:
                                              const TextStyle(fontSize: 12))),
                                      DataCell(Text(
                                          '${inv['customer_name'] ?? 'Walk-in'}',
                                          style:
                                              const TextStyle(fontSize: 12))),
                                      DataCell(Text(
                                          '${inv['payment_method'] ?? 'cash'}'
                                              .toUpperCase(),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600))),
                                      DataCell(Text(
                                          CurrencyFormatter.exact(tot,
                                              currency: cur),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12))),
                                      DataCell(Text(
                                          CurrencyFormatter.exact(paid,
                                              currency: cur),
                                          style:
                                              const TextStyle(fontSize: 12))),
                                      DataCell(Text(
                                          due > 0.01
                                              ? CurrencyFormatter.exact(due,
                                                  currency: cur)
                                              : '-',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: due > 0.01
                                                  ? const Color(0xFFD97706)
                                                  : textSecondary))),
                                    ]);
                                  }).toList(),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
              const Divider(height: 20),

              // Bottom Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                        PosLocalization.tr('Close', settings: widget.settings)),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                    ),
                    onPressed: _loading ? null : _openPrintPreview,
                    icon: const Icon(Icons.print_rounded, size: 17),
                    label: Text(
                      PosLocalization.tr('Print My Daily Sales',
                          settings: widget.settings),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dateChip(String id, String label, VoidCallback onTap) {
    final active = _mode == id;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.bold : FontWeight.w500)),
      selected: active,
      onSelected: (_) => onTap(),
    );
  }

  Widget _kpi(
    String title,
    String val,
    Color accent,
    bool isDark,
    Color borderCol, {
    bool highlight = false,
  }) {
    return Container(
      constraints: const BoxConstraints(minWidth: 160),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: highlight
            ? accent.withValues(alpha: isDark ? 0.22 : 0.1)
            : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight ? accent : borderCol,
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B))),
          const SizedBox(height: 3),
          Text(val,
              style: TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w900, color: accent)),
        ],
      ),
    );
  }
}
