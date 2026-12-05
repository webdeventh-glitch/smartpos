import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/print_service.dart';
import '../../widgets/cheque_attachment_picker.dart';
import '../../widgets/record_contact_payment_dialog.dart';
import 'payment_reminder_dialog.dart';
import '../../utils/currency_formatter.dart';

class ContactLedgerScreen extends StatefulWidget {
  final Contact contact;
  final String contactType; // 'customer' or 'supplier'
  final BusinessSettings settings;
  final VoidCallback? onPaymentRecorded;
  final VoidCallback? onBack;

  const ContactLedgerScreen({
    super.key,
    required this.contact,
    required this.contactType,
    required this.settings,
    this.onPaymentRecorded,
    this.onBack,
  });

  @override
  State<ContactLedgerScreen> createState() => _ContactLedgerScreenState();
}

class _ContactLedgerScreenState extends State<ContactLedgerScreen> {
  bool _loading = true;
  String _dateFilter = 'all'; // 'all', 'today', 'month', '30days', 'custom'
  DateTime? _startDate;
  DateTime? _endDate;
  String _searchQuery = '';

  double _openingBalance = 0.0;
  double _totalDebit = 0.0;
  double _totalCredit = 0.0;
  double _closingBalance = 0.0;
  Map<String, double> _agingBreakdown = const {
    'current0To30': 0.0,
    'days31To60': 0.0,
    'days61To90': 0.0,
    'days90Plus': 0.0,
    'totalOutstanding': 0.0,
  };
  List<LedgerEntry> _entries = [];
  Contact? _updatedContact;

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _tableHorizontalScroll = ScrollController();

  bool get _isCustomer => widget.contactType.toLowerCase() == 'customer';

  @override
  void initState() {
    super.initState();
    _updatedContact = widget.contact;
    _loadLedger();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _tableHorizontalScroll.dispose();
    super.dispose();
  }

  Future<void> _loadLedger() async {
    setState(() => _loading = true);
    final db = await DatabaseService.initialize();

    DateTime? start = _startDate;
    DateTime? end = _endDate;

    final now = DateTime.now();
    if (_dateFilter == 'today') {
      start = DateTime(now.year, now.month, now.day);
      end = DateTime(now.year, now.month, now.day, 23, 59, 59);
    } else if (_dateFilter == 'month') {
      start = DateTime(now.year, now.month, 1);
      end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
    } else if (_dateFilter == '30days') {
      start = now.subtract(const Duration(days: 30));
      end = now;
    }

    final res = await db.getContactLedger(
      contactId: widget.contact.id!,
      contactType: widget.contactType,
      startDate: start,
      endDate: end,
    );
    final aging = await db.getContactAgingBreakdown(
      contactId: widget.contact.id!,
      contactType: widget.contactType,
      asOfDate: end,
    );

    if (mounted) {
      setState(() {
        _openingBalance = res['openingBalance'] as double? ?? 0.0;
        _totalDebit = res['totalDebit'] as double? ?? 0.0;
        _totalCredit = res['totalCredit'] as double? ?? 0.0;
        _closingBalance = res['closingBalance'] as double? ?? 0.0;
        _agingBreakdown = aging;
        _entries = res['entries'] as List<LedgerEntry>? ?? [];
        if (res['contact'] != null) {
          _updatedContact = res['contact'] as Contact;
        }
        _loading = false;
      });
    }
  }

  void _applyDateFilter(String filter) {
    setState(() {
      _dateFilter = filter;
      if (filter != 'custom') {
        _startDate = null;
        _endDate = null;
      }
    });
    _loadLedger();
  }

  Future<void> _selectCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(
              start: DateTime.now().subtract(const Duration(days: 30)),
              end: DateTime.now()),
    );
    if (picked != null) {
      setState(() {
        _dateFilter = 'custom';
        _startDate = picked.start;
        _endDate = DateTime(
            picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
      _loadLedger();
    }
  }

  String _getPeriodLabel() {
    if (_dateFilter == 'today') {
      return PosLocalization.tr('Today', settings: widget.settings);
    }
    if (_dateFilter == 'month') {
      return PosLocalization.tr('This Month', settings: widget.settings);
    }
    if (_dateFilter == '30days') {
      return PosLocalization.tr('Last 30 Days', settings: widget.settings);
    }
    if (_dateFilter == 'custom' && _startDate != null && _endDate != null) {
      return '${DateFormat("dd MMM yyyy").format(_startDate!)} to ${DateFormat("dd MMM yyyy").format(_endDate!)}';
    }
    return PosLocalization.tr('All Time', settings: widget.settings);
  }

  void _printOfficialLedger() {
    final contact = _updatedContact ?? widget.contact;
    final html = PrintService.generateOfficialLedgerHtml(
      settings: widget.settings,
      contact: contact,
      contactType: widget.contactType,
      openingBalance: _openingBalance,
      totalDebit: _totalDebit,
      totalCredit: _totalCredit,
      closingBalance: _closingBalance,
      entries: _filteredEntries,
      periodText: _getPeriodLabel(),
    );

    PrintService.openPrintWindow(
      context: context,
      settings: widget.settings,
      htmlContent: html,
      title: '${contact.name}_Official_Ledger',
    );
  }

  void _copyStatementToClipboard() {
    final cur = widget.settings.currencySymbol;
    final buffer = StringBuffer();
    final isCustomer = widget.contactType.toLowerCase() == 'customer';
    final contact = _updatedContact ?? widget.contact;

    buffer.writeln('========================================');
    buffer.writeln(
        '${widget.settings.businessName.toUpperCase()} - OFFICIAL KHATA STATEMENT');
    buffer.writeln('========================================');
    final contactLabel = isCustomer
        ? PosLocalization.tr('Customer', settings: widget.settings)
        : PosLocalization.tr('Supplier', settings: widget.settings);
    buffer.writeln('$contactLabel: ${contact.name}');
    if (contact.phone.isNotEmpty) buffer.writeln('Phone: ${contact.phone}');
    buffer.writeln('Period: ${_getPeriodLabel()}');
    buffer.writeln(
        'Generated: ${DateFormat("dd-MMM-yyyy HH:mm").format(DateTime.now())}');
    buffer.writeln('----------------------------------------');
    buffer.writeln(
        '${PosLocalization.tr("Opening Balance", settings: widget.settings)}: ${CurrencyFormatter.exact((_openingBalance).toDouble(), currency: cur)}');
    buffer.writeln(
        '${PosLocalization.tr("Total Billed / Debit (Dr)", settings: widget.settings)}: ${CurrencyFormatter.exact((_totalDebit).toDouble(), currency: cur)}');
    buffer.writeln(
        '${PosLocalization.tr("Total Paid / Credit (Cr)", settings: widget.settings)}: ${CurrencyFormatter.exact((_totalCredit).toDouble(), currency: cur)}');
    if ((_agingBreakdown['totalOutstanding'] ?? 0) > 0) {
      buffer.writeln(
          'Aging Breakdown: 0-30d: ${CurrencyFormatter.exact(((_agingBreakdown['current0To30'] ?? 0)).toDouble(), currency: cur)} | '
          '31-60d: ${CurrencyFormatter.exact(((_agingBreakdown['days31To60'] ?? 0)).toDouble(), currency: cur)} | '
          '61-90d: ${CurrencyFormatter.exact(((_agingBreakdown['days61To90'] ?? 0)).toDouble(), currency: cur)} | '
          '90+d: ${CurrencyFormatter.exact(((_agingBreakdown['days90Plus'] ?? 0)).toDouble(), currency: cur)}');
    }
    buffer.writeln('----------------------------------------');
    final statusText = _closingBalance > 0
        ? PosLocalization.tr("Due", settings: widget.settings)
        : PosLocalization.tr("Cleared", settings: widget.settings);
    buffer.writeln(
        '${PosLocalization.tr("NET CLOSING KHATA", settings: widget.settings)}: ${CurrencyFormatter.exact((_closingBalance).toDouble(), currency: cur)} ($statusText)');
    buffer.writeln('========================================');
    buffer.writeln(
        '${PosLocalization.tr("TRANSACTIONS", settings: widget.settings)}:');
    for (final e in _filteredEntries) {
      final drStr = e.debit > 0
          ? "Dr: ${CurrencyFormatter.exact((e.debit).toDouble(), currency: cur)}"
          : "";
      final crStr = e.credit > 0
          ? "Cr: ${CurrencyFormatter.exact((e.credit).toDouble(), currency: cur)}"
          : "";
      buffer.writeln(
          '${e.date.split(" ").first} | ${e.refNo} | ${e.description} | $drStr $crStr | Bal: ${CurrencyFormatter.exact((e.runningBalance).toDouble(), currency: cur)}');
    }
    buffer.writeln('========================================');
    buffer.writeln(PosLocalization.tr('Thank you for your business!',
        settings: widget.settings));

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    AppToast.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            'Account statement copied to clipboard! Ready to share via WhatsApp or SMS.'),
        backgroundColor: Color(0xFF059669),
      ),
    );
  }

  Future<void> _openLinkWalkInBillModal() async {
    final contact = _updatedContact ?? widget.contact;
    if (contact.id == null) return;

    final db = await DatabaseService.initialize();
    final allSales = await db.getSales(limit: 200);
    final walkInSales = allSales.where((s) {
      final name = s.customerName.toLowerCase();
      return s.customerId == null ||
          s.customerId == 1 ||
          name.contains('walk-in') ||
          name.contains('walk in') ||
          name.contains('walkin');
    }).toList();

    if (!mounted) return;
    if (walkInSales.isEmpty) {
      AppToast.of(context).showSnackBar(
        const SnackBar(
          content: Text('No unassigned walk-in sales found to link.'),
          backgroundColor: Color(0xFF64748B),
        ),
      );
      return;
    }

    Sale? selectedSale = walkInSales.first;
    String searchQuery = '';
    final searchCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filtered = walkInSales.where((s) {
              final q = searchQuery.toLowerCase();
              return s.invoiceNo.toLowerCase().contains(q) ||
                  s.customerName.toLowerCase().contains(q) ||
                  s.totalAmount.toString().contains(q);
            }).toList();

            final currency = widget.settings.currencySymbol;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.link_rounded,
                        color: Color(0xFF0D9488), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Link Walk-in Bill to this Khata',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Text(
                          'Transfer past counter bill to ${contact.name}\'s ledger',
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      decoration: InputDecoration(
                        hintText:
                            'Search by Invoice # or Customer name on bill...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: 10, horizontal: 12),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                        setDialogState(() => searchQuery = val.trim());
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text('Select Walk-in Bill:',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey)),
                    const SizedBox(height: 6),
                    Container(
                      height: 240,
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text('No matching walk-in bills found.',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12)))
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (c, idx) {
                                final s = filtered[idx];
                                final isSel = selectedSale?.id == s.id;
                                return ListTile(
                                  dense: true,
                                  selected: isSel,
                                  selectedTileColor: const Color(0xFF0D9488)
                                      .withValues(alpha: 0.12),
                                  title: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Invoice #${s.invoiceNo}',
                                        style: TextStyle(
                                            fontWeight: isSel
                                                ? FontWeight.bold
                                                : FontWeight.w600,
                                            fontSize: 13),
                                      ),
                                      Text(
                                        CurrencyFormatter.exact(
                                            (s.totalAmount).toDouble(),
                                            currency: currency),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13),
                                      ),
                                    ],
                                  ),
                                  subtitle: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Name on Bill: ${s.customerName} • ${s.createdAt.split("T").first}',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      if (s.dueAmount > 0)
                                        Text(
                                          'Due: ${CurrencyFormatter.exact((s.dueAmount).toDouble(), currency: currency)}',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFFEF4444),
                                              fontWeight: FontWeight.bold),
                                        )
                                      else
                                        const Text(
                                          'Paid',
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF059669),
                                              fontWeight: FontWeight.bold),
                                        ),
                                    ],
                                  ),
                                  trailing: isSel
                                      ? const Icon(Icons.check_circle_rounded,
                                          color: Color(0xFF0D9488), size: 18)
                                      : null,
                                  onTap: () {
                                    setDialogState(() => selectedSale = s);
                                  },
                                );
                              },
                            ),
                    ),
                    if (selectedSale != null &&
                        selectedSale!.dueAmount > 0) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFF59E0B)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline,
                                color: Color(0xFFB45309), size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Note: Bill #${selectedSale!.invoiceNo} has an unpaid balance of ${CurrencyFormatter.exact((selectedSale!.dueAmount).toDouble(), currency: currency)} which will be added to ${contact.name}\'s Khata closing balance.',
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF92400E),
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx, false),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Confirm & Link Bill'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: selectedSale == null
                      ? null
                      : () => Navigator.pop(dialogCtx, true),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == true && selectedSale != null && selectedSale!.id != null) {
      await db.transferSaleToCustomer(
        saleId: selectedSale!.id!,
        contact: contact,
      );
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Successfully linked invoice #${selectedSale!.invoiceNo} to ${contact.name}\'s Khata!'),
            backgroundColor: const Color(0xFF0D9488),
          ),
        );
        _loadLedger();
        widget.onPaymentRecorded?.call();
      }
    }
  }

  Future<void> _openQuickPaymentModal() async {
    final contact = _updatedContact ?? widget.contact;
    await RecordContactPaymentDialog.show(
      context,
      contact: contact,
      contactType: widget.contactType,
      settings: widget.settings,
      totalDebit: _totalDebit,
      totalCredit: _totalCredit,
      openingBalance: _openingBalance,
      closingBalance: _closingBalance,
      onPaymentRecorded: () {
        _loadLedger();
        widget.onPaymentRecorded?.call();
      },
    );
  }

  Future<void> _viewInvoiceDetails(String invoiceNo) async {
    final db = await DatabaseService.initialize();
    final sale = await db.getSaleByInvoiceNo(invoiceNo);
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cur = widget.settings.currencySymbol;

    if (sale == null) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content:
                Text('Details for invoice $invoiceNo could not be loaded.')),
      );
      return;
    }

    final items = sale.items ?? [];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Invoice: ${sale.invoiceNo}',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
            Text(
              sale.createdAt.length > 16
                  ? sale.createdAt.substring(0, 16)
                  : sale.createdAt,
              style: TextStyle(
                  fontSize: 12,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B)),
            ),
          ],
        ),
        content: SizedBox(
          width: 600,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  PosLocalization.trParams(
                      'Customer: {name}', {'name': sale.customerName},
                      settings: widget.settings),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13)),
              const Divider(height: 20),
              Container(
                constraints: const BoxConstraints(maxHeight: 300),
                child: SingleChildScrollView(
                  child: Table(
                    columnWidths: const {
                      0: FlexColumnWidth(4),
                      1: FlexColumnWidth(1.5),
                      2: FlexColumnWidth(2),
                      3: FlexColumnWidth(2),
                    },
                    children: [
                      TableRow(
                        decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9)),
                        children: [
                          Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                  PosLocalization.tr('ITEM',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                  PosLocalization.tr('QTY',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                  PosLocalization.tr('PRICE',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                  PosLocalization.tr('TOTAL',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                        ],
                      ),
                      ...items.map((it) => TableRow(
                            children: [
                              Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(it.productName,
                                      style: const TextStyle(fontSize: 11))),
                              Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(it.quantity.toString(),
                                      style: const TextStyle(fontSize: 11))),
                              Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(
                                      CurrencyFormatter.exact(
                                          (it.unitPrice).toDouble(),
                                          currency: cur),
                                      style: const TextStyle(fontSize: 11))),
                              Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(
                                      CurrencyFormatter.exact(
                                          (it.subtotal).toDouble(),
                                          currency: cur),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11))),
                            ],
                          )),
                    ],
                  ),
                ),
              ),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Payment Method: ${sale.paymentMethod.toUpperCase()}',
                      style: const TextStyle(fontSize: 12)),
                  Text(
                      'Total: ${CurrencyFormatter.exact((sale.totalAmount).toDouble(), currency: cur)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: Color(0xFF4F46E5))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.print, size: 16),
            label: const Text('Print A4 Invoice'),
            onPressed: () {
              Navigator.pop(ctx);
              final invoiceHtml = PrintService.generateA4AgencyInvoiceHtml(
                sale: sale,
                settings: widget.settings,
                customerPreviousBalance: _closingBalance,
              );
              PrintService.openPrintWindow(
                  context: context,
                  settings: widget.settings,
                  htmlContent: invoiceHtml,
                  title: 'Invoice_${sale.invoiceNo}');
            },
          ),
        ],
      ),
    );
  }

  List<LedgerEntry> get _filteredEntries {
    if (_searchQuery.isEmpty) return _entries;
    final q = _searchQuery.toLowerCase().trim();
    return _entries.where((e) {
      return e.refNo.toLowerCase().contains(q) ||
          e.description.toLowerCase().contains(q) ||
          e.transactionType.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cur = widget.settings.currencySymbol;
    final isCustomer = widget.contactType.toLowerCase() == 'customer';
    final contact = _updatedContact ?? widget.contact;

    final bgColor = isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final screenWidth = MediaQuery.sizeOf(context).width;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: cardBg,
        elevation: 0.5,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textPrimary),
          tooltip: isCustomer
              ? PosLocalization.tr('Back to Customers',
                  settings: widget.settings)
              : PosLocalization.tr('Back to Suppliers',
                  settings: widget.settings),
          onPressed: () {
            widget.onPaymentRecorded?.call();
            if (widget.onBack != null) {
              widget.onBack!();
            } else {
              Navigator.pop(context);
            }
          },
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: isCustomer
                    ? const Color(0xFFEDE9FE)
                    : const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                isCustomer
                    ? Icons.account_box_rounded
                    : Icons.local_shipping_rounded,
                color: isCustomer
                    ? const Color(0xFF4F46E5)
                    : const Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${contact.name} - Official Account Ledger',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: textPrimary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: isCustomer
                              ? const Color(0xFFD1FAE5)
                              : const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isCustomer ? 'CUSTOMER KHATA' : 'SUPPLIER KHATA',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: isCustomer
                                ? const Color(0xFF065F46)
                                : const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${widget.settings.businessName} • ${PosLocalization.tr("Official Financial Ledger Book", settings: widget.settings)}',
                    style: TextStyle(fontSize: 11, color: textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // Reconcile Balance Diagnostic
          IconButton(
            tooltip: PosLocalization.tr(
                'Reconcile Balance with Double-Entry Ledger',
                settings: widget.settings),
            icon: const Icon(Icons.fact_check_outlined, size: 20),
            onPressed: () async {
              if (widget.contact.id == null) return;
              final messenger = AppToast.of(context);
              final db = await DatabaseService.initialize();
              final result = await db.reconcileContactBalance(
                widget.contact.id!,
                applyFix: true,
              );
              await _loadLedger();
              widget.onPaymentRecorded?.call();
              if (!mounted) return;
              final wasFixed = result['wasUpdated'] == true;
              final drift = (result['drift'] as num?)?.toDouble() ?? 0.0;
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    wasFixed
                        ? 'Reconciled balance drift (${CurrencyFormatter.exact((drift).toDouble(), currency: widget.settings.currencySymbol)}) to exact ledger total.'
                        : 'Balance is 100% reconciled with double-entry ledger (0.00 drift).',
                  ),
                  backgroundColor: const Color(0xFF059669),
                ),
              );
            },
          ),
          // Copy Statement
          IconButton(
            tooltip:
                PosLocalization.tr('Copy Statement', settings: widget.settings),
            icon: const Icon(Icons.content_copy_rounded, size: 20),
            onPressed: _copyStatementToClipboard,
          ),
          // WhatsApp Statement
          if (isCustomer && (_closingBalance > 0 || contact.balance > 0))
            IconButton(
              tooltip: PosLocalization.tr('Send WhatsApp Reminder',
                  settings: widget.settings),
              icon: const FaIcon(FontAwesomeIcons.whatsapp,
                  size: 20, color: Color(0xFF10B981)),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (_) => PaymentReminderDialog(
                    contact: _updatedContact ?? widget.contact,
                    settings: widget.settings,
                    specificDue: _closingBalance > 0 ? _closingBalance : null,
                  ),
                );
              },
            ),
          // Print Official A4 Ledger (Responsive)
          if (screenWidth < 850)
            IconButton(
              tooltip: PosLocalization.tr('Print Official A4 Ledger',
                  settings: widget.settings),
              icon: const Icon(Icons.print_rounded, size: 20),
              onPressed: _printOfficialLedger,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: textPrimary,
                  side: BorderSide(color: borderColor),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.print_rounded, size: 17),
                label: Text(
                  screenWidth < 1180 ? 'Print A4' : 'Print Official A4 Ledger',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12),
                ),
                onPressed: _printOfficialLedger,
              ),
            ),
          if (isCustomer)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0D9488),
                  side: const BorderSide(color: Color(0xFF0D9488)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding: EdgeInsets.symmetric(
                      horizontal: screenWidth < 1000 ? 8 : 12),
                ),
                icon: const Icon(Icons.link_rounded, size: 16),
                label: Text(
                  screenWidth < 900 ? 'Link Bill' : 'Link Walk-in Bill',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12),
                ),
                onPressed: _openLinkWalkInBillModal,
              ),
            ),
          // Receive Payment / Pay Supplier (Responsive — hidden for Walk-in Customers)
          if (!(isCustomer && contact.isWalkIn))
            Padding(
              padding:
                  const EdgeInsets.only(left: 4, right: 16, top: 8, bottom: 8),
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding: EdgeInsets.symmetric(
                      horizontal: screenWidth < 1000 ? 10 : 14),
                ),
                icon: const Icon(Icons.payments_rounded, size: 17),
                label: Text(
                  screenWidth < 850
                      ? (isCustomer
                          ? PosLocalization.tr('+ Receive',
                              settings: widget.settings)
                          : PosLocalization.tr('+ Pay',
                              settings: widget.settings))
                      : (isCustomer
                          ? PosLocalization.tr('+ Receive Payment',
                              settings: widget.settings)
                          : PosLocalization.tr('+ Pay Supplier',
                              settings: widget.settings)),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 12),
                ),
                onPressed: _openQuickPaymentModal,
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Party Profile & Khata Status Banner Card
            _buildPartyProfileBanner(contact, isCustomer, isDark, cur,
                textPrimary, textSecondary, borderColor),
            const SizedBox(height: 16),

            // 2. Summary 4 Big KPI Cards (Full Width)
            _buildKpiSummaryCards(isCustomer, isDark, cur),
            const SizedBox(height: 16),

            // 3. Official Date Filter & Live Search Toolbar
            _buildFilterAndSearchToolbar(
                isDark, borderColor, textPrimary, textSecondary),
            const SizedBox(height: 16),

            // 4. Official Full-Width Ledger Table
            _buildLedgerDataTable(isCustomer, isDark, cur, textPrimary,
                textSecondary, borderColor),
          ],
        ),
      ),
    );
  }

  Widget _buildPartyProfileBanner(
    Contact contact,
    bool isCustomer,
    bool isDark,
    String cur,
    Color textPrimary,
    Color textSecondary,
    Color borderColor,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    final isDue = _closingBalance > 0;
    final isClear = _closingBalance == 0;

    final statusBg = isDue
        ? (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2))
        : (isClear
            ? (isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5))
            : (isDark ? const Color(0xFF1E1B4B) : const Color(0xFFEEF2FF)));

    final statusBorder = isDue
        ? const Color(0xFFFCA5A5)
        : (isClear ? const Color(0xFF6EE7B7) : const Color(0xFFA5B4FC));

    final statusColor = isDue
        ? const Color(0xFFDC2626)
        : (isClear ? const Color(0xFF059669) : const Color(0xFF4F46E5));

    final statusHeading = isDue
        ? (isCustomer
            ? '${PosLocalization.tr("Customer Due Balance", settings: widget.settings)}: ${CurrencyFormatter.exact((_closingBalance).toDouble(), currency: cur)}'
            : '${PosLocalization.tr("Supplier Payable", settings: widget.settings)}: ${CurrencyFormatter.exact((_closingBalance).toDouble(), currency: cur)}')
        : (isClear
            ? PosLocalization.tr('Account Completely Cleared (Zero Balance)',
                settings: widget.settings)
            : '${PosLocalization.tr("Advance Credit Balance", settings: widget.settings)}: ${CurrencyFormatter.exact((_closingBalance.abs()).toDouble(), currency: cur)}');

    final statusDesc = isDue
        ? (isCustomer
            ? PosLocalization.tr('Outstanding amount owed by customer.',
                settings: widget.settings)
            : PosLocalization.tr('Outstanding amount owed to supplier.',
                settings: widget.settings))
        : (isClear
            ? PosLocalization.tr(
                'All invoices and payments are fully reconciled.',
                settings: widget.settings)
            : PosLocalization.tr('Party has advance balance on account.',
                settings: widget.settings));

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Avatar
              CircleAvatar(
                radius: 26,
                backgroundColor: isCustomer
                    ? const Color(0xFF4F46E5)
                    : const Color(0xFFD97706),
                child: Text(
                  contact.name.isNotEmpty
                      ? contact.name.substring(0, 1).toUpperCase()
                      : 'C',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 16),
              // Party Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          contact.name,
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: textPrimary),
                        ),
                        if (contact.businessName != null &&
                            contact.businessName!.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              contact.businessName!,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: textSecondary),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.phone_outlined,
                                size: 15, color: textSecondary),
                            const SizedBox(width: 4),
                            Text(
                              contact.phone.isNotEmpty
                                  ? contact.phone
                                  : 'No Phone Recorded',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: textPrimary),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.location_on_outlined,
                                size: 15, color: textSecondary),
                            const SizedBox(width: 4),
                            Text(
                              contact.address.isNotEmpty
                                  ? contact.address
                                  : 'Main City Market',
                              style:
                                  TextStyle(fontSize: 12, color: textSecondary),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.credit_card_outlined,
                                size: 15, color: textSecondary),
                            const SizedBox(width: 4),
                            Text(
                              '${PosLocalization.tr("Credit Limit", settings: widget.settings)}: ${CurrencyFormatter.exact((contact.creditLimit).toDouble(), currency: cur)}',
                              style:
                                  TextStyle(fontSize: 12, color: textSecondary),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tag_rounded,
                                size: 15, color: textSecondary),
                            const SizedBox(width: 4),
                            Text(
                                PosLocalization.trParams('Code: #CON-{id}',
                                    {'id': '${contact.id ?? 1}'},
                                    settings: widget.settings),
                                style: TextStyle(
                                    fontSize: 12, color: textSecondary)),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Clear Layman Status Bar (Responsive)
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 680;
              final copyBtn = ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: statusColor,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6)),
                ),
                icon: const Icon(Icons.history_edu_rounded, size: 15),
                label: Text(PosLocalization.tr('Copy WhatsApp Statement',
                    settings: widget.settings)),
                onPressed: _copyStatementToClipboard,
              );

              final textColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        isDue
                            ? Icons.warning_amber_rounded
                            : (isClear
                                ? Icons.check_circle_rounded
                                : Icons.account_balance_wallet_rounded),
                        size: 16,
                        color: statusColor,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          statusHeading,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: statusColor),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    statusDesc,
                    style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF334155)),
                  ),
                ],
              );

              return Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: statusBorder),
                ),
                child: isNarrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          textColumn,
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: copyBtn,
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: textColumn),
                          const SizedBox(width: 12),
                          copyBtn,
                        ],
                      ),
              );
            },
          ),
          if ((_agingBreakdown['totalOutstanding'] ?? 0) > 0.005) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: Wrap(
                spacing: 18,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    isCustomer ? 'RECEIVABLE AGING:' : 'PAYABLE AGING:',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: textSecondary,
                      letterSpacing: 0.4,
                    ),
                  ),
                  _agingBadge(
                    '0–30 Days',
                    CurrencyFormatter.exact(
                        ((_agingBreakdown['current0To30'] ?? 0)).toDouble(),
                        currency: cur),
                    const Color(0xFF059669),
                  ),
                  _agingBadge(
                    '31–60 Days',
                    CurrencyFormatter.exact(
                        ((_agingBreakdown['days31To60'] ?? 0)).toDouble(),
                        currency: cur),
                    const Color(0xFFD97706),
                  ),
                  _agingBadge(
                    '61–90 Days',
                    CurrencyFormatter.exact(
                        ((_agingBreakdown['days61To90'] ?? 0)).toDouble(),
                        currency: cur),
                    const Color(0xFFEA580C),
                  ),
                  _agingBadge(
                    '90+ Days Overdue',
                    CurrencyFormatter.exact(
                        ((_agingBreakdown['days90Plus'] ?? 0)).toDouble(),
                        currency: cur),
                    const Color(0xFFDC2626),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _agingBadge(String label, String amount, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
        ),
        Text(
          amount,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildKpiSummaryCards(bool isCustomer, bool isDark, String cur) {
    final enSec = widget.settings.enableSecondaryLanguage;
    return LayoutBuilder(
      builder: (context, constraints) {
        final card1 = _kpiStatCard(
          titleUrdu: enSec
              ? PosLocalization.tr('Opening Balance',
                  settings: widget.settings,
                  primaryOverride: widget.settings.secondaryLanguage)
              : '',
          titleEng: 'Opening Balance',
          amount: _openingBalance,
          cur: cur,
          subtitle: PosLocalization.tr('Carried forward from previous period',
              settings: widget.settings),
          icon: Icons.account_balance_wallet_outlined,
          color: const Color(0xFF64748B),
          isDark: isDark,
        );
        final card2 = _kpiStatCard(
          titleUrdu: enSec
              ? PosLocalization.tr(
                  isCustomer
                      ? 'Total Invoices / Billed (Dr)'
                      : 'Total Purchases (Cr)',
                  settings: widget.settings,
                  primaryOverride: widget.settings.secondaryLanguage)
              : '',
          titleEng: isCustomer
              ? 'Total Invoices / Billed (Dr)'
              : 'Total Purchases (Cr)',
          amount: isCustomer ? _totalDebit : _totalCredit,
          cur: cur,
          subtitle: PosLocalization.tr(
              isCustomer
                  ? 'Total merchandise billed'
                  : 'Total inventory received',
              settings: widget.settings),
          icon: Icons.receipt_long_rounded,
          color: const Color(0xFF3B82F6),
          isDark: isDark,
        );
        final card3 = _kpiStatCard(
          titleUrdu: enSec
              ? PosLocalization.tr(
                  isCustomer
                      ? 'Total Paid / Recoveries (Cr)'
                      : 'Total Payments Made (Dr)',
                  settings: widget.settings,
                  primaryOverride: widget.settings.secondaryLanguage)
              : '',
          titleEng: isCustomer
              ? 'Total Paid / Recoveries (Cr)'
              : 'Total Payments Made (Dr)',
          amount: isCustomer ? _totalCredit : _totalDebit,
          cur: cur,
          subtitle: PosLocalization.tr(
              isCustomer ? 'Cash & bank settlements' : 'Payments disbursed',
              settings: widget.settings),
          icon: Icons.price_check_rounded,
          color: const Color(0xFF10B981),
          isDark: isDark,
        );
        final card4 = _kpiStatCard(
          titleUrdu: enSec
              ? PosLocalization.tr('Net Closing Balance',
                  settings: widget.settings,
                  primaryOverride: widget.settings.secondaryLanguage)
              : '',
          titleEng: 'Net Closing Balance',
          amount: _closingBalance,
          cur: cur,
          subtitle: _closingBalance > 0
              ? PosLocalization.tr(
                  isCustomer
                      ? 'Amount Customer Owes You'
                      : 'Amount You Owe Supplier',
                  settings: widget.settings)
              : PosLocalization.tr('Account Cleared',
                  settings: widget.settings),
          icon: Icons.account_balance_rounded,
          color: _closingBalance > 0
              ? const Color(0xFFEF4444)
              : const Color(0xFF059669),
          isDark: isDark,
          isHighlight: true,
        );

        if (constraints.maxWidth >= 1050) {
          return Row(
            children: [
              Expanded(child: card1),
              const SizedBox(width: 12),
              Expanded(child: card2),
              const SizedBox(width: 12),
              Expanded(child: card3),
              const SizedBox(width: 12),
              Expanded(child: card4),
            ],
          );
        } else if (constraints.maxWidth >= 580) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 12),
                  Expanded(child: card2),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: card3),
                  const SizedBox(width: 12),
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        } else {
          return Column(
            children: [
              card1,
              const SizedBox(height: 10),
              card2,
              const SizedBox(height: 10),
              card3,
              const SizedBox(height: 10),
              card4,
            ],
          );
        }
      },
    );
  }

  Widget _kpiStatCard({
    required String titleUrdu,
    required String titleEng,
    required double amount,
    required String cur,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool isDark,
    bool isHighlight = false,
  }) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color:
            isHighlight ? color.withValues(alpha: isDark ? 0.2 : 0.08) : cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isHighlight ? color : borderColor,
          width: isHighlight ? 1.8 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.settings.enableSecondaryLanguage &&
                        titleUrdu.isNotEmpty) ...[
                      Text(
                        titleUrdu,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isHighlight
                              ? color
                              : (isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF334155)),
                        ),
                      ),
                      Text(
                        titleEng,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ] else ...[
                      Text(
                        titleEng,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: isHighlight
                              ? color
                              : (isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            CurrencyFormatter.exact((amount).toDouble(), currency: cur),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: isHighlight
                  ? color
                  : (isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 10,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterAndSearchToolbar(
    bool isDark,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return LayoutBuilder(
      builder: (context, constraints) {
        final chips = Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${PosLocalization.tr("Period", settings: widget.settings)}:',
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(width: 4),
            _filterChoiceChip(
                PosLocalization.tr('All Time', settings: widget.settings),
                'all',
                isDark),
            _filterChoiceChip(
                PosLocalization.tr('Today', settings: widget.settings),
                'today',
                isDark),
            _filterChoiceChip(
                PosLocalization.tr('This Month', settings: widget.settings),
                'month',
                isDark),
            _filterChoiceChip(
                PosLocalization.tr('Last 30 Days', settings: widget.settings),
                '30days',
                isDark),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
                side: BorderSide(
                  color: _dateFilter == 'custom'
                      ? const Color(0xFF4F46E5)
                      : borderColor,
                ),
              ),
              icon: const Icon(Icons.date_range_rounded, size: 14),
              label: Text(
                _dateFilter == 'custom' && _startDate != null
                    ? '${DateFormat("dd MMM").format(_startDate!)} - ${DateFormat("dd MMM").format(_endDate!)}'
                    : PosLocalization.tr('Custom Range',
                        settings: widget.settings),
                style: const TextStyle(fontSize: 11),
              ),
              onPressed: _selectCustomDateRange,
            ),
          ],
        );

        final searchBox = SizedBox(
          width: constraints.maxWidth < 600 ? double.infinity : 240,
          height: 36,
          child: TextField(
            controller: _searchCtrl,
            onChanged: (val) => setState(() => _searchQuery = val),
            style: TextStyle(fontSize: 12, color: textPrimary),
            decoration: InputDecoration(
              hintText: PosLocalization.tr('Search Inv #, Ref # or details...',
                  settings: widget.settings),
              hintStyle: TextStyle(fontSize: 11, color: textSecondary),
              prefixIcon: const Icon(Icons.search, size: 16),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 14),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              isDense: true,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
        );

        final countBadge = Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '${_filteredEntries.length} Transactions',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: textSecondary),
          ),
        );

        if (constraints.maxWidth < 980) {
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                chips,
                const SizedBox(height: 12),
                if (constraints.maxWidth < 600) ...[
                  searchBox,
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerLeft, child: countBadge),
                ] else
                  Row(
                    children: [
                      Expanded(child: searchBox),
                      const SizedBox(width: 10),
                      countBadge,
                    ],
                  ),
              ],
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Expanded(child: chips),
              const SizedBox(width: 16),
              searchBox,
              const SizedBox(width: 10),
              countBadge,
            ],
          ),
        );
      },
    );
  }

  Widget _filterChoiceChip(String label, String value, bool isDark) {
    final selected = _dateFilter == value;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
      selected: selected,
      selectedColor: const Color(0xFF4F46E5),
      labelStyle: TextStyle(
          color: selected
              ? Colors.white
              : (isDark ? Colors.white : const Color(0xFF0F172A))),
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
      onSelected: (_) => _applyDateFilter(value),
    );
  }

  Widget _buildLedgerDataTable(
    bool isCustomer,
    bool isDark,
    String cur,
    Color textPrimary,
    Color textSecondary,
    Color borderColor,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    if (_loading) {
      return Container(
        height: 350,
        decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor)),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(PosLocalization.tr('Loading official account transactions...',
                settings: widget.settings)),
          ],
        ),
      );
    }

    final entries = _filteredEntries;

    if (entries.isEmpty) {
      return Container(
        height: 350,
        decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor)),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history_toggle_off_rounded,
                size: 48, color: textSecondary),
            const SizedBox(height: 12),
            Text(
              'No ledger entries found for this period.',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: textPrimary),
            ),
            if (widget.settings.enableSecondaryLanguage) ...[
              const SizedBox(height: 4),
              Text(
                PosLocalization.tr(
                    'No transactions or invoices found for the selected period.',
                    settings: widget.settings),
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
            ],
            if (!(isCustomer && widget.contact.isWalkIn)) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white),
                icon: const Icon(Icons.add, size: 16),
                label: Text(PosLocalization.tr('Record Payment',
                    settings: widget.settings)),
                onPressed: _openQuickPaymentModal,
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            // Table Header Bar with Explanation
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFEDE9FE),
              child: Row(
                children: [
                  const Icon(Icons.account_tree_outlined,
                      size: 16, color: Color(0xFF4F46E5)),
                  const SizedBox(width: 8),
                  Text(
                    PosLocalization.tr('OFFICIAL LEDGER TRANSACTIONS REGISTER',
                        settings: widget.settings),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: isDark ? Colors.white : const Color(0xFF312E81),
                      letterSpacing: 0.5,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'All figures in ${widget.settings.currencyCode.isNotEmpty ? widget.settings.currencyCode : "Currency"} ($cur)',
                    style: TextStyle(fontSize: 11, color: textSecondary),
                  ),
                ],
              ),
            ),

            // Responsive Full-Width Table
            LayoutBuilder(
              builder: (context, constraints) {
                final double tableWidth =
                    math.max(constraints.maxWidth, 1180.0);
                return Scrollbar(
                  controller: _tableHorizontalScroll,
                  thumbVisibility: false,
                  interactive: true,
                  thickness: 8,
                  radius: const Radius.circular(4),
                  child: SingleChildScrollView(
                    controller: _tableHorizontalScroll,
                    scrollDirection: Axis.horizontal,
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      width: tableWidth,
                      child: Table(
                        columnWidths: const {
                          0: FlexColumnWidth(0.5), // #
                          1: FlexColumnWidth(1.6), // DATE & TIME
                          2: FlexColumnWidth(1.3), // TYPE
                          3: FlexColumnWidth(1.4), // REF #
                          4: FlexColumnWidth(2.6), // NARRATION & DETAILS
                          5: FlexColumnWidth(1.4), // DEBIT
                          6: FlexColumnWidth(1.4), // CREDIT
                          7: FlexColumnWidth(2.0), // RUNNING BALANCE
                          8: FlexColumnWidth(0.8), // ACTION
                        },
                        defaultVerticalAlignment:
                            TableCellVerticalAlignment.middle,
                        children: [
                          // Header TableRow
                          TableRow(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF1F5F9),
                              border: Border(
                                  bottom: BorderSide(
                                      color: borderColor, width: 1.2)),
                            ),
                            children: [
                              _tableHeaderCell('#', isDark),
                              _tableHeaderCell(
                                  PosLocalization.tr('DATE & TIME',
                                      settings: widget.settings),
                                  isDark),
                              _tableHeaderCell(
                                  PosLocalization.tr('TYPE',
                                      settings: widget.settings),
                                  isDark),
                              _tableHeaderCell('REF / INVOICE #', isDark),
                              _tableHeaderCell(
                                  PosLocalization.tr('NARRATION & DETAILS',
                                      settings: widget.settings),
                                  isDark),
                              _tableHeaderCell(
                                  PosLocalization.tr('DEBIT (Dr)',
                                      settings: widget.settings),
                                  isDark),
                              _tableHeaderCell(
                                  PosLocalization.tr('CREDIT (Cr)',
                                      settings: widget.settings),
                                  isDark),
                              _tableHeaderCell(
                                  PosLocalization.tr('RUNNING BAL',
                                      settings: widget.settings),
                                  isDark),
                              _tableHeaderCell('ACTION', isDark),
                            ],
                          ),
                          // Data TableRows
                          ...entries.asMap().entries.map((entry) {
                            final idx = entry.key + 1;
                            final e = entry.value;
                            final isDebit = e.debit > 0;
                            final isCredit = e.credit > 0;
                            final isInvoice =
                                e.transactionType.contains('sale') ||
                                    e.transactionType.contains('purchase');

                            final balType = e.runningBalance > 0
                                ? (isCustomer
                                    ? PosLocalization.tr("Due",
                                        settings: widget.settings)
                                    : PosLocalization.tr("Payable",
                                        settings: widget.settings))
                                : (e.runningBalance < 0
                                    ? PosLocalization.tr("Advance",
                                        settings: widget.settings)
                                    : PosLocalization.tr("Cleared",
                                        settings: widget.settings));

                            final balColor = e.runningBalance > 0
                                ? const Color(0xFFDC2626)
                                : (e.runningBalance < 0
                                    ? const Color(0xFF059669)
                                    : textSecondary);

                            final rowBg = idx.isOdd
                                ? (isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white)
                                : (isDark
                                    ? const Color(0xFF172033)
                                    : const Color(0xFFF8FAFC));

                            return TableRow(
                              decoration: BoxDecoration(
                                color: rowBg,
                                border: Border(
                                    bottom: BorderSide(
                                        color:
                                            borderColor.withValues(alpha: 0.6),
                                        width: 0.8)),
                              ),
                              children: [
                                _tableCell(Text(idx.toString(),
                                    style: TextStyle(
                                        fontSize: 11, color: textSecondary))),
                                _tableCell(
                                  Text(
                                    e.date.length > 16
                                        ? e.date.substring(0, 16)
                                        : e.date,
                                    style: TextStyle(
                                        fontSize: 11, color: textPrimary),
                                  ),
                                ),
                                _tableCell(
                                    _typeBadge(e.transactionType, isDark)),
                                _tableCell(
                                  InkWell(
                                    onTap: isInvoice
                                        ? () => _viewInvoiceDetails(e.refNo)
                                        : null,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            e.refNo,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11,
                                              color: isInvoice
                                                  ? const Color(0xFF4F46E5)
                                                  : textPrimary,
                                              decoration: isInvoice
                                                  ? TextDecoration.underline
                                                  : TextDecoration.none,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (isInvoice) ...[
                                          const SizedBox(width: 3),
                                          const Icon(Icons.open_in_new_rounded,
                                              size: 12,
                                              color: Color(0xFF4F46E5)),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                _tableCell(
                                  Text(
                                    e.description,
                                    style: TextStyle(
                                        fontSize: 11, color: textPrimary),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                _tableCell(
                                  Text(
                                    isDebit
                                        ? CurrencyFormatter.exact(
                                            (e.debit).toDouble(),
                                            currency: cur)
                                        : '-',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: isDebit
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: isDebit
                                          ? const Color(0xFF1E40AF)
                                          : Colors.grey,
                                    ),
                                  ),
                                ),
                                _tableCell(
                                  Text(
                                    isCredit
                                        ? CurrencyFormatter.exact(
                                            (e.credit).toDouble(),
                                            currency: cur)
                                        : '-',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: isCredit
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      color: isCredit
                                          ? const Color(0xFF059669)
                                          : Colors.grey,
                                    ),
                                  ),
                                ),
                                _tableCell(
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 2,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        CurrencyFormatter.exact(
                                            (e.runningBalance.abs()).toDouble(),
                                            currency: cur),
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12,
                                            color: balColor),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 1),
                                        decoration: BoxDecoration(
                                          color:
                                              balColor.withValues(alpha: 0.1),
                                          borderRadius:
                                              BorderRadius.circular(3),
                                        ),
                                        child: Text(
                                          balType,
                                          style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                              color: balColor),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _tableCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isInvoice)
                                        IconButton(
                                          icon: const Icon(
                                              Icons.remove_red_eye_outlined,
                                              size: 16,
                                              color: Color(0xFF4F46E5)),
                                          tooltip: PosLocalization.tr(
                                              'View Invoice Items',
                                              settings: widget.settings),
                                          onPressed: () =>
                                              _viewInvoiceDetails(e.refNo),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                        ),
                                      if (e.documentPath.trim().isNotEmpty) ...[
                                        if (isInvoice) const SizedBox(width: 4),
                                        IconButton(
                                          icon: const Icon(
                                              Icons.receipt_long_outlined,
                                              size: 16,
                                              color: Color(0xFF0038B8)),
                                          tooltip: PosLocalization.tr(
                                              'View Receipt',
                                              settings: widget.settings),
                                          onPressed: () =>
                                              showChequeAttachmentPreviewDialog(
                                            context,
                                            documentPath: e.documentPath,
                                            settings: widget.settings,
                                            title: PosLocalization.tr(
                                                'Payment Receipt',
                                                settings: widget.settings),
                                          ),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),

            // Footer Totals Row (Responsive)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                border: Border(top: BorderSide(color: borderColor, width: 1.5)),
              ),
              child: Wrap(
                spacing: 20,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    '${PosLocalization.tr("GRAND TOTALS", settings: widget.settings)}:',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Total Debit (Dr): ${CurrencyFormatter.exact((_totalDebit).toDouble(), currency: cur)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF1E40AF)),
                      ),
                      Text(
                        'Total Credit (Cr): ${CurrencyFormatter.exact((_totalCredit).toDouble(), currency: cur)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF059669)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _closingBalance > 0
                              ? const Color(0xFFFEE2E2)
                              : const Color(0xFFD1FAE5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${PosLocalization.tr("Net Balance", settings: widget.settings)}: ${CurrencyFormatter.exact((_closingBalance).toDouble(), currency: cur)} ${_closingBalance > 0 ? (_isCustomer ? "(${PosLocalization.tr("Due", settings: widget.settings)})" : "(${PosLocalization.tr("Payable", settings: widget.settings)})") : "(${PosLocalization.tr("Cleared", settings: widget.settings)})"}',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            color: _closingBalance > 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF065F46),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typeBadge(String type, bool isDark) {
    Color bg = const Color(0xFFEEF2FF);
    Color fg = const Color(0xFF4F46E5);
    String label = type.toUpperCase().replaceAll('_', ' ');

    if (type.contains('payment')) {
      bg = const Color(0xFFD1FAE5);
      fg = const Color(0xFF065F46);
      label = PosLocalization.tr('PAYMENT', settings: widget.settings);
    } else if (type.contains('return')) {
      bg = const Color(0xFFFEF3C7);
      fg = const Color(0xFF92400E);
      label = PosLocalization.tr('RETURN', settings: widget.settings);
    } else if (type.contains('purchase')) {
      bg = const Color(0xFFE0E7FF);
      fg = const Color(0xFF3730A3);
      label = PosLocalization.tr('PURCHASE', settings: widget.settings);
    } else if (type.contains('sale')) {
      bg = const Color(0xFFEDE9FE);
      fg = const Color(0xFF4338CA);
      label = PosLocalization.tr('INVOICE', settings: widget.settings);
    } else if (type.contains('opening')) {
      bg = const Color(0xFFF1F5F9);
      fg = const Color(0xFF475569);
      label = PosLocalization.tr('OPENING', settings: widget.settings);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }

  Widget _tableHeaderCell(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 11,
          color: isDark ? Colors.white : const Color(0xFF1E293B),
        ),
      ),
    );
  }

  Widget _tableCell(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: child,
    );
  }
}
