import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../services/print_service.dart';
import '../../services/pdf_export_service.dart';
import '../../services/ai_assistant_service.dart';
import '../../utils/currency_formatter.dart';
import '../../widgets/universal_print_preview_dialog.dart';
import '../../widgets/skeleton_loader.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../widgets/responsive_layout_primitives.dart';
import '../pos/pos_power_dialogs.dart';
import '../pos/my_daily_sales_dialog.dart';
import '../products/product_detail_dialog.dart';
import '../contacts/contact_ledger_dialog.dart';
import '../../services/localization_service.dart';

class ReportsScreen extends StatefulWidget {
  final BusinessSettings settings;

  const ReportsScreen({super.key, required this.settings});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _loading = true;

  String _dateFilter =
      'month'; // 'today', 'yesterday', 'week', 'month', 'year', 'custom'
  DateTime? _startDate;
  DateTime? _endDate;

  Map<String, dynamic> _report = {};
  Map<String, dynamic> _quotationStats = {};
  List<Product> _lowStock = [];
  List<ActivityLogEntry> _activityLogs = [];
  String _activityEntityFilter = 'All';
  String _activityActionFilter = 'All';
  final TextEditingController _activitySearchCtrl = TextEditingController();

  // Register Shifts & Cashier Collection State
  List<Map<String, dynamic>> _registerReports = [];
  Map<String, dynamic> _cashierCollectionReport = {};
  String _selectedCashierFilter = 'All';
  String _registerStatusFilter = 'all'; // 'all', 'open', 'closed'
  final TextEditingController _registerSearchCtrl = TextEditingController();

  // Stock Expiry State
  List<Map<String, dynamic>> _stockExpiryReports = [];
  String _stockExpiryFilter =
      'all'; // 'all', 'expired', '30_days', '60_days', '90_days'
  final TextEditingController _stockExpirySearchCtrl = TextEditingController();

  // Trending Products State
  String _trendingSort = 'qty'; // 'qty' or 'rev'

  // Phase 6 Reports State: Cheques & Commission Agents
  List<PaymentTransaction> _chequeReportRows = [];
  Map<String, num> _chequeReportSummary = {};
  List<Map<String, dynamic>> _commissionReportRows = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 12, vsync: this);
    final user = AuthService.currentUser;
    if (user == null || user.hasPermission('report.view')) {
      _applyFilter('month');
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _activitySearchCtrl.dispose();
    _registerSearchCtrl.dispose();
    _stockExpirySearchCtrl.dispose();
    super.dispose();
  }

  void _applyFilter(String filter) {
    _dateFilter = filter;
    final now = DateTime.now();

    if (filter == 'today') {
      _startDate = DateTime(now.year, now.month, now.day, 0, 0, 0);
      _endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
    } else if (filter == 'yesterday') {
      final y = now.subtract(const Duration(days: 1));
      _startDate = DateTime(y.year, y.month, y.day, 0, 0, 0);
      _endDate = DateTime(y.year, y.month, y.day, 23, 59, 59);
    } else if (filter == 'week') {
      _startDate = now.subtract(const Duration(days: 7));
      _endDate = now;
    } else if (filter == 'month') {
      _startDate = DateTime(now.year, now.month, 1);
      _endDate = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
    } else if (filter == 'quarter') {
      final currentQuarter = ((now.month - 1) ~/ 3);
      final startMonth = currentQuarter * 3 + 1;
      _startDate = DateTime(now.year, startMonth, 1);
      final endMonth = startMonth + 2;
      _endDate = DateTime(now.year, endMonth + 1, 0, 23, 59, 59);
    } else if (filter == 'year') {
      _startDate = DateTime(now.year, 1, 1);
      _endDate = DateTime(now.year, 12, 31, 23, 59, 59);
    }

    _load();
  }

  Future<void> _selectSingleDate() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _startDate ?? DateTime.now(),
    );

    if (picked != null) {
      setState(() {
        _dateFilter = 'single';
        _startDate = DateTime(picked.year, picked.month, picked.day, 0, 0, 0);
        _endDate = DateTime(picked.year, picked.month, picked.day, 23, 59, 59);
      });
      _load();
    }
  }

  Future<void> _selectCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : DateTimeRange(
              start: DateTime.now().subtract(const Duration(days: 30)),
              end: DateTime.now(),
            ),
    );

    if (picked != null) {
      setState(() {
        _dateFilter = 'custom';
        _startDate = picked.start;
        _endDate = DateTime(
            picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final db = await DatabaseService.initialize();

      final rep = await db.getComprehensiveBusinessReport(
        startDate: _startDate,
        endDate: _endDate,
      );
      final ls = await db.getLowStockProducts();
      final regRep = await db.getRegisterReport(
        startDate: _startDate,
        endDate: _endDate,
        status: _registerStatusFilter,
        cashierName: _registerSearchCtrl.text.trim(),
      );
      final cashierCol = await db.getCashierDailyCollectionReport(
        startDate: _startDate,
        endDate: _endDate,
        cashierName:
            _selectedCashierFilter == 'All' ? null : _selectedCashierFilter,
      );
      final expRep = await db.getStockExpiryReport(
        filter: _stockExpiryFilter,
        searchQuery: _stockExpirySearchCtrl.text.trim(),
      );
      final qStats = await db.getQuotationConversionStats(
        startDate: _startDate,
        endDate: _endDate,
      );
      final actLogs = await db.getActivityLogs(
        limit: 200,
        entityType: _activityEntityFilter,
        action: _activityActionFilter,
        search: _activitySearchCtrl.text.trim(),
      );
      final cheques = await db.getCheques(
        startDate: _startDate,
        endDate: _endDate,
      );
      final chequeSummary = await db.getChequeSummary(
        startDate: _startDate,
        endDate: _endDate,
      );
      final commReport = await db.getCommissionReport(
        startDate: _startDate,
        endDate: _endDate,
      );

      if (mounted) {
        setState(() {
          _report = rep;
          _quotationStats = qStats;
          _lowStock = ls;
          _registerReports = regRep;
          _cashierCollectionReport = cashierCol;
          _stockExpiryReports = expRep;
          _activityLogs = actLogs;
          _chequeReportRows = cheques;
          _chequeReportSummary = chequeSummary;
          _commissionReportRows = commReport;
        });
      }
    } catch (e) {
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load reports: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _reloadActivityLogs() async {
    final db = await DatabaseService.initialize();
    final actLogs = await db.getActivityLogs(
      limit: 200,
      entityType: _activityEntityFilter,
      action: _activityActionFilter,
      search: _activitySearchCtrl.text.trim(),
    );
    if (mounted) {
      setState(() => _activityLogs = actLogs);
    }
  }

  Future<void> _reloadRegisters() async {
    final db = await DatabaseService.initialize();
    final regRep = await db.getRegisterReport(
      startDate: _startDate,
      endDate: _endDate,
      status: _registerStatusFilter,
      cashierName: _registerSearchCtrl.text.trim(),
    );
    if (mounted) setState(() => _registerReports = regRep);
  }

  Future<void> _reloadCashierCollection() async {
    final db = await DatabaseService.initialize();
    final cashierCol = await db.getCashierDailyCollectionReport(
      startDate: _startDate,
      endDate: _endDate,
      cashierName:
          _selectedCashierFilter == 'All' ? null : _selectedCashierFilter,
    );
    if (mounted) setState(() => _cashierCollectionReport = cashierCol);
  }

  Future<void> _reloadStockExpiry() async {
    final db = await DatabaseService.initialize();
    final expRep = await db.getStockExpiryReport(
      filter: _stockExpiryFilter,
      searchQuery: _stockExpirySearchCtrl.text.trim(),
    );
    if (mounted) setState(() => _stockExpiryReports = expRep);
  }

  String _formatPeriod() {
    final df = DateFormat('dd MMM yyyy');
    if (_dateFilter == 'today') return 'Today (${df.format(DateTime.now())})';
    if (_dateFilter == 'yesterday') return 'Yesterday';
    if (_dateFilter == 'week') return 'Last 7 Days';
    if (_dateFilter == 'month') {
      return 'This Month (${DateFormat('MMMM yyyy').format(DateTime.now())})';
    }
    if (_dateFilter == 'quarter') {
      final qNum = ((DateTime.now().month - 1) ~/ 3) + 1;
      return 'Quarter Q$qNum (${DateFormat('MMM').format(_startDate!)} - ${DateFormat('MMM yyyy').format(_endDate!)})';
    }
    if (_dateFilter == 'year') {
      return 'This Financial Year (${DateTime.now().year})';
    }
    if ((_dateFilter == 'single' || _dateFilter == 'custom') &&
        _startDate != null &&
        _endDate != null) {
      if (DateUtils.isSameDay(_startDate, _endDate)) {
        return 'Date: ${df.format(_startDate!)}';
      }
      return '${df.format(_startDate!)} to ${df.format(_endDate!)}';
    }
    return 'All Records';
  }

  void _copyFullReportSummary() {
    final cur = widget.settings.currencySymbol;
    final buffer = StringBuffer();
    buffer.writeln('==============================================');
    buffer.writeln(
        '${widget.settings.businessName.isNotEmpty ? widget.settings.businessName : "SMART POS"} - BUSINESS REPORT');
    buffer.writeln('Period: ${_formatPeriod()}');
    buffer.writeln(
        'Generated On: ${DateFormat('dd MMM yyyy HH:mm').format(DateTime.now())}');
    buffer.writeln('==============================================');

    buffer.writeln('1. FINANCIAL PROFIT & LOSS:');
    buffer.writeln(
        'Gross Sales: ${CurrencyFormatter.exact(((_report['totalSales'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Cost of Goods Sold (COGS): ${CurrencyFormatter.exact(((_report['cogs'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Gross Profit: ${CurrencyFormatter.exact(((_report['grossProfit'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Operating Expenses: ${CurrencyFormatter.exact(((_report['totalExpenses'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'NET PROFIT: ${CurrencyFormatter.exact(((_report['netProfit'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln('----------------------------------------------');

    buffer.writeln('2. PURCHASES & INVENTORY:');
    buffer.writeln(
        'Total Purchases: ${CurrencyFormatter.exact(((_report['totalPurchases'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    final sv = _report['stockValuation'] as Map<String, dynamic>? ?? {};
    buffer.writeln(
        'Stock Valuation (Cost): ${CurrencyFormatter.exact(((sv['stockValueCost'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Stock Valuation (Retail): ${CurrencyFormatter.exact(((sv['stockValueRetail'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Potential Stock Margin: ${CurrencyFormatter.exact(((sv['potentialProfit'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln('----------------------------------------------');

    buffer.writeln('3. TAX SUMMARY:');
    buffer.writeln(
        'Output Tax (Sales): ${CurrencyFormatter.exact(((_report['outputTax'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Input Tax (Purchases): ${CurrencyFormatter.exact(((_report['inputTax'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Net Tax Payable: ${CurrencyFormatter.exact(((_report['netTaxPayable'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln('----------------------------------------------');

    buffer.writeln('4. RECEIVABLES & PAYABLES:');
    buffer.writeln(
        'Total Customer Dues (Receivable): ${CurrencyFormatter.exact(((_report['totalCustomerDue'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln(
        'Total Supplier Dues (Payable): ${CurrencyFormatter.exact(((_report['totalSupplierPayable'] as double? ?? 0.0)).toDouble(), currency: cur)}');
    buffer.writeln('==============================================');

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    AppToast.of(context).showSnackBar(
      const SnackBar(
        content: Text('Comprehensive Business Report copied to clipboard!'),
        backgroundColor: Color(0xFF10B981),
      ),
    );
  }

  void _printExecutiveReport() {
    final periodStr = _startDate != null && _endDate != null
        ? '${DateFormat('dd/MM/yyyy').format(_startDate!)} to ${DateFormat('dd/MM/yyyy').format(_endDate!)}'
        : 'All-Time Financial Statement';
    final html = PrintService.generateReportHtml(
      settings: widget.settings,
      reportData: _report,
      period: periodStr,
      paperSize: widget.settings.receiptPaperSize,
    );
    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'Executive Financial & Business Report',
        htmlContent: html,
        defaultPaperSize: 'a4',
        settings: widget.settings,
        pdfGenerator: (_) => _buildExecutiveReportPdfBytes(),
      ),
    );
  }

  Future<Uint8List> _buildExecutiveReportPdfBytes() {
    final cur = widget.settings.currencySymbol;
    final periodStr = _startDate != null && _endDate != null
        ? '${DateFormat('dd/MM/yyyy').format(_startDate!)} to ${DateFormat('dd/MM/yyyy').format(_endDate!)}'
        : 'All-Time Financial Statement';
    final totalSales = (_report['totalSales'] as double?) ?? 0.0;
    final cogs = (_report['cogs'] as double?) ?? 0.0;
    final gross = (_report['grossProfit'] as double?) ?? 0.0;
    final expenses = (_report['totalExpenses'] as double?) ?? 0.0;
    final net = (_report['netProfit'] as double?) ?? 0.0;
    final purchases = (_report['totalPurchases'] as double?) ?? 0.0;
    final canProfit =
        AuthService.currentUser?.hasPermission('report.view_profit') ?? true;
    final canCost =
        AuthService.currentUser?.hasPermission('report.view_cost_price') ??
            true;

    return PdfExportService.generateReportPdf(
      title: 'Executive Financial & Business Report',
      subtitle: 'Period: $periodStr',
      settings: widget.settings,
      summaryMetrics: {
        'Total Sales':
            CurrencyFormatter.exact((totalSales).toDouble(), currency: cur),
        'Total Purchases':
            CurrencyFormatter.exact((purchases).toDouble(), currency: cur),
        'Expenses':
            CurrencyFormatter.exact((expenses).toDouble(), currency: cur),
        'Net Profit': canProfit
            ? CurrencyFormatter.exact((net).toDouble(), currency: cur)
            : 'Restricted',
      },
      headers: const ['Metric / Ledger Account', 'Amount'],
      rows: [
        [
          'Total Final Sales Revenue',
          CurrencyFormatter.exact((totalSales).toDouble(), currency: cur)
        ],
        [
          'Cost of Goods Sold (COGS)',
          canCost
              ? CurrencyFormatter.exact((cogs).toDouble(), currency: cur)
              : 'Restricted'
        ],
        [
          'Gross Profit',
          canProfit
              ? CurrencyFormatter.exact((gross).toDouble(), currency: cur)
              : 'Restricted'
        ],
        [
          'Total Operating Expenses',
          CurrencyFormatter.exact((expenses).toDouble(), currency: cur)
        ],
        [
          'Net Business Profit',
          canProfit
              ? CurrencyFormatter.exact((net).toDouble(), currency: cur)
              : 'Restricted'
        ],
        [
          'Total Purchases',
          CurrencyFormatter.exact((purchases).toDouble(), currency: cur)
        ],
        [
          'Customer Receivables (Due)',
          (CurrencyFormatter.exact(
              (((_report['totalCustomerDue'] as double?) ?? 0.0)).toDouble(),
              currency: cur))
        ],
        [
          'Supplier Payables (Due)',
          (CurrencyFormatter.exact(
              (((_report['totalSupplierPayable'] as double?) ?? 0.0))
                  .toDouble(),
              currency: cur))
        ],
      ],
    );
  }

  void _printRegisterReport() {
    final periodStr = _startDate != null && _endDate != null
        ? '${DateFormat('dd/MM/yyyy').format(_startDate!)} to ${DateFormat('dd/MM/yyyy').format(_endDate!)}'
        : 'All-Time Shifts';
    final html = PrintService.generateRegisterReportHtml(
      registers: _registerReports,
      settings: widget.settings,
      period: periodStr,
    );
    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'Cash Register Shifts Audit Report',
        htmlContent: html,
        defaultPaperSize: 'a4',
        settings: widget.settings,
      ),
    );
  }

  void _printStockExpiryReport() {
    final html = PrintService.generateStockExpiryReportHtml(
      expiryItems: _stockExpiryReports,
      settings: widget.settings,
      filterLabel: _stockExpiryFilter,
    );
    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'Stock Expiry & Batch Traceability Report',
        htmlContent: html,
        defaultPaperSize: 'a4',
        settings: widget.settings,
      ),
    );
  }

  void _showLowStockModal() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Colors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  PosLocalization.trParams(
                    'Low Stock Inventory ({count} Items)',
                    {'count': '${_lowStock.length}'},
                    settings: widget.settings,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 600,
            height: 400,
            child: _lowStock.isEmpty
                ? Center(
                    child: Text(PosLocalization.tr(
                        'All products are adequately stocked.',
                        settings: widget.settings)))
                : ListView.separated(
                    itemCount: _lowStock.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final p = _lowStock[idx];
                      return ListTile(
                        dense: true,
                        title: Text(p.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          PosLocalization.trParams(
                            'SKU: {sku} • Alert Level: {qty} {unit}',
                            {
                              'sku': p.sku,
                              'qty': '${p.alertQuantity}',
                              'unit': p.unit,
                            },
                            settings: widget.settings,
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${p.stockQuantity} ${p.unit}',
                            style: const TextStyle(
                                color: Colors.red, fontWeight: FontWeight.bold),
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          if (p.id != null) _viewProductDetails(p.id!);
                        },
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child:
                  Text(PosLocalization.tr('Close', settings: widget.settings)),
            ),
          ],
        );
      },
    );
  }

  Future<Uint8List> _buildPdfBytesForTab(int tabIndex) {
    final cur = widget.settings.currencySymbol;
    final periodStr = _startDate != null && _endDate != null
        ? '${DateFormat('dd/MM/yyyy').format(_startDate!)} to ${DateFormat('dd/MM/yyyy').format(_endDate!)}'
        : 'All-Time Financial Statement';

    switch (tabIndex) {
      case 0:
        return _buildExecutiveReportPdfBytes();

      case 1: // Purchase & Sale
        final totalSales = (_report['totalSales'] as double?) ?? 0.0;
        final paidSales = (_report['totalPaidSales'] as double?) ?? 0.0;
        final dueSales = (_report['totalDueSales'] as double?) ?? 0.0;
        final totalPurchases = (_report['totalPurchases'] as double?) ?? 0.0;
        final paidPurchases = (_report['totalPaidPurchases'] as double?) ?? 0.0;
        final duePurchases = (_report['totalDuePurchases'] as double?) ?? 0.0;
        final netTradeDifference = totalSales - totalPurchases;
        return PdfExportService.generateReportPdf(
          title: 'Purchase & Sale Comparative Report',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Invoiced Sales':
                CurrencyFormatter.exact((totalSales).toDouble(), currency: cur),
            'Stock Purchases': CurrencyFormatter.exact(
                (totalPurchases).toDouble(),
                currency: cur),
            'Net Trade Gap': CurrencyFormatter.exact(
                (netTradeDifference).toDouble(),
                currency: cur),
          },
          headers: const ['Metric / Account', 'Amount'],
          rows: [
            [
              'Total Invoiced Sales',
              CurrencyFormatter.exact((totalSales).toDouble(), currency: cur)
            ],
            [
              'Sales Received / Paid',
              CurrencyFormatter.exact((paidSales).toDouble(), currency: cur)
            ],
            [
              'Outstanding Sales Due',
              CurrencyFormatter.exact((dueSales).toDouble(), currency: cur)
            ],
            [
              'Total Stock Purchases',
              CurrencyFormatter.exact((totalPurchases).toDouble(),
                  currency: cur)
            ],
            [
              'Paid to Suppliers',
              CurrencyFormatter.exact((paidPurchases).toDouble(), currency: cur)
            ],
            [
              'Supplier Outstanding Due',
              CurrencyFormatter.exact((duePurchases).toDouble(), currency: cur)
            ],
            [
              'Net Trade Difference',
              CurrencyFormatter.exact((netTradeDifference).toDouble(),
                  currency: cur)
            ],
            ['Total Quotations', '${_quotationStats['totalQuotations'] ?? 0}'],
            [
              'Converted Invoices',
              '${_quotationStats['convertedQuotations'] ?? 0}'
            ],
            [
              'Conversion Rate',
              '${((_quotationStats['conversionRate'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1)}%'
            ],
          ],
        );

      case 2: // Cash Register Shifts
        return PdfExportService.generateReportPdf(
          title: 'Cash Register Shifts Audit Report',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Total Shifts': '${_registerReports.length}',
          },
          headers: const [
            'Shift ID',
            'Cashier',
            'Opened At',
            'Closed At',
            'Cash Sales',
            'Card Sales',
            'Closing Amount',
            'Status'
          ],
          rows: _registerReports
              .map((r) => [
                    '#${r['id'] ?? "-"}',
                    '${r['cashier_name'] ?? "Cashier"}',
                    '${r['opened_at'] ?? "-"}',
                    '${r['closed_at'] ?? "Open Shift"}',
                    (CurrencyFormatter.exact(
                        (((r['total_sales_cash'] as num?)?.toDouble() ?? 0.0))
                            .toDouble(),
                        currency: cur)),
                    (CurrencyFormatter.exact(
                        (((r['total_sales_card'] as num?)?.toDouble() ?? 0.0))
                            .toDouble(),
                        currency: cur)),
                    (CurrencyFormatter.exact(
                        (((r['closing_amount'] as num?)?.toDouble() ?? 0.0))
                            .toDouble(),
                        currency: cur)),
                    (r['status'] as String? ?? "open").toUpperCase(),
                  ])
              .toList(),
        );

      case 3: // Stock Expiry
        return PdfExportService.generateReportPdf(
          title: 'Stock Expiry & Batch Traceability Report',
          subtitle: 'Filter: $_stockExpiryFilter',
          settings: widget.settings,
          summaryMetrics: {
            'Alert Items': '${_stockExpiryReports.length}',
          },
          headers: const [
            'Product Name',
            'SKU',
            'Batch No',
            'Expiry Date',
            'Days Left',
            'Stock Qty',
            'Status'
          ],
          rows: _stockExpiryReports
              .map((r) => [
                    '${r['product_name'] ?? "Item"}',
                    '${r['sku'] ?? "-"}',
                    '${r['batch_number'] ?? "-"}',
                    '${r['expiry_date'] ?? "-"}',
                    '${r['days_remaining'] ?? "-"}',
                    '${r['stock_quantity'] ?? 0}',
                    '${r['status_label'] ?? r['status_category'] ?? "-"}',
                  ])
              .toList(),
        );

      case 4: // Trending Products
        final rawList = List<Map<String, dynamic>>.from(
            _report['topSellingProducts'] as List<dynamic>? ?? []);
        return PdfExportService.generateReportPdf(
          title: 'Top Selling & Trending Products Report',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Ranked SKUs': '${rawList.length}',
          },
          headers: const [
            'Rank',
            'Product Name',
            'SKU',
            'Units Sold',
            'Gross Revenue'
          ],
          rows: rawList
              .asMap()
              .entries
              .map((entry) => [
                    '#${entry.key + 1}',
                    '${entry.value['name'] ?? "Product"}',
                    '${entry.value['sku'] ?? "-"}',
                    ((entry.value['quantity'] as num?)?.toDouble() ?? 0.0)
                        .toStringAsFixed(1),
                    (CurrencyFormatter.exact(
                        (((entry.value['revenue'] as num?)?.toDouble() ?? 0.0))
                            .toDouble(),
                        currency: cur)),
                  ])
              .toList(),
        );

      case 5: // Stock Valuation
        final sv = _report['stockValuation'] as Map<String, dynamic>? ?? {};
        final totalUnits = (sv['totalQuantity'] as num?)?.toDouble() ?? 0.0;
        final stockCost = (sv['stockValueCost'] as double?) ?? 0.0;
        final stockRetail = (sv['stockValueRetail'] as double?) ?? 0.0;
        final potentialProfit = (sv['potentialProfit'] as double?) ?? 0.0;
        return PdfExportService.generateReportPdf(
          title: 'Inventory Valuation & Stock Audit Report',
          subtitle:
              'Generated On: ${DateFormat("dd MMM yyyy HH:mm").format(DateTime.now())}',
          settings: widget.settings,
          summaryMetrics: {
            'Total Units': '${totalUnits.toInt()} Units',
            'Cost Valuation':
                CurrencyFormatter.exact((stockCost).toDouble(), currency: cur),
            'Retail Valuation': CurrencyFormatter.exact(
                (stockRetail).toDouble(),
                currency: cur),
            'Unrealized Profit': CurrencyFormatter.exact(
                (potentialProfit).toDouble(),
                currency: cur),
          },
          headers: const ['Valuation Category', 'Value / Metric'],
          rows: [
            ['Total Physical Inventory Units', '${totalUnits.toInt()} Units'],
            [
              'Stock Asset Value (Purchase Cost)',
              CurrencyFormatter.exact((stockCost).toDouble(), currency: cur)
            ],
            [
              'Projected Realizable Value (Retail)',
              CurrencyFormatter.exact((stockRetail).toDouble(), currency: cur)
            ],
            [
              'Estimated Unrealized Gross Profit',
              CurrencyFormatter.exact((potentialProfit).toDouble(),
                  currency: cur)
            ],
            [
              'Expected Return on Inventory (ROI)',
              '${stockCost > 0 ? ((potentialProfit / stockCost) * 100).toStringAsFixed(1) : "0.0"}%'
            ],
            ['Items with Low Stock Alerts', '${_lowStock.length} items'],
          ],
        );

      case 6: // Expense Breakdown
        final expList = _report['expenseCategories'] as List<dynamic>? ?? [];
        final totalExpenses = (_report['totalExpenses'] as double?) ?? 0.0;
        return PdfExportService.generateReportPdf(
          title: 'Operating Expenses Breakdown Report',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Total Expenses': CurrencyFormatter.exact(
                (totalExpenses).toDouble(),
                currency: cur),
            'Categories': '${expList.length}',
          },
          headers: const [
            'Expense Category',
            'Voucher Count',
            'Percentage',
            'Total Amount'
          ],
          rows: expList.map((item) {
            final amt = (item['amount'] as num?)?.toDouble() ?? 0.0;
            final count = item['count'] as int? ?? 0;
            final pct = totalExpenses > 0 ? (amt / totalExpenses) * 100 : 0.0;
            return [
              '${item['category'] ?? "General"}',
              '$count vouchers',
              '${pct.toStringAsFixed(1)}%',
              CurrencyFormatter.exact((amt).toDouble(), currency: cur),
            ];
          }).toList(),
        );

      case 7: // Tax Report
        final outputTax = (_report['outputTax'] as double?) ?? 0.0;
        final inputTax = (_report['inputTax'] as double?) ?? 0.0;
        final netTaxPayable = (_report['netTaxPayable'] as double?) ?? 0.0;
        return PdfExportService.generateReportPdf(
          title: 'Tax & GST Fiscal Statement',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Output Tax':
                CurrencyFormatter.exact((outputTax).toDouble(), currency: cur),
            'Input Tax':
                CurrencyFormatter.exact((inputTax).toDouble(), currency: cur),
            'Net Tax Payable': CurrencyFormatter.exact(
                (netTaxPayable).toDouble(),
                currency: cur),
          },
          headers: const ['Tax Category', 'Amount'],
          rows: [
            [
              'Output Tax (Collected from Customers on Sales)',
              CurrencyFormatter.exact((outputTax).toDouble(), currency: cur)
            ],
            [
              'Input Tax (Credit on Supplier Purchases)',
              '(${CurrencyFormatter.exact((inputTax).toDouble(), currency: cur)})'
            ],
            [
              'Net Tax Payable to FBR / Tax Authority',
              CurrencyFormatter.exact((netTaxPayable).toDouble(), currency: cur)
            ],
          ],
        );

      case 8: // Dues
        final custDue = (_report['totalCustomerDue'] as double?) ?? 0.0;
        final suppDue = (_report['totalSupplierPayable'] as double?) ?? 0.0;
        final topDebtors = _report['topDebtors'] as List<dynamic>? ?? [];
        final topCreditors = _report['topCreditors'] as List<dynamic>? ?? [];
        final allDuesRows = <List<String>>[];
        for (final d in topDebtors) {
          allDuesRows.add([
            'Customer (Debtor)',
            '${d['name'] ?? "-"}',
            '${d['phone'] ?? "-"}',
            (CurrencyFormatter.exact(
                (((d['balance'] as num?)?.toDouble() ?? 0.0)).toDouble(),
                currency: cur)),
          ]);
        }
        for (final c in topCreditors) {
          allDuesRows.add([
            'Supplier (Creditor)',
            '${c['name'] ?? "-"}',
            '${c['phone'] ?? "-"}',
            (CurrencyFormatter.exact(
                (((c['balance'] as num?)?.toDouble() ?? 0.0)).toDouble(),
                currency: cur)),
          ]);
        }
        return PdfExportService.generateReportPdf(
          title: 'Customer Receivables & Supplier Payables Statement',
          subtitle:
              'Generated On: ${DateFormat("dd MMM yyyy HH:mm").format(DateTime.now())}',
          settings: widget.settings,
          summaryMetrics: {
            'Receivables (Due)':
                CurrencyFormatter.exact((custDue).toDouble(), currency: cur),
            'Payables (Due)':
                CurrencyFormatter.exact((suppDue).toDouble(), currency: cur),
          },
          headers: const ['Type', 'Party Name', 'Phone', 'Outstanding Balance'],
          rows: allDuesRows,
        );

      case 9: // Activity Log
        return PdfExportService.generateReportPdf(
          title: 'System Activity Logs & Audit Trail',
          subtitle:
              'Generated On: ${DateFormat("dd MMM yyyy HH:mm").format(DateTime.now())}',
          settings: widget.settings,
          summaryMetrics: {
            'Total Logged Events': '${_activityLogs.length}',
          },
          headers: const ['Time', 'User', 'Action', 'Entity', 'Details'],
          rows: _activityLogs
              .map((l) => [
                    l.createdAt,
                    l.userName,
                    l.action.toUpperCase(),
                    l.entityType,
                    l.newValues.isNotEmpty
                        ? l.newValues
                        : (l.oldValues.isNotEmpty ? l.oldValues : '-'),
                  ])
              .toList(),
        );

      case 10: // Cheques
        return PdfExportService.generateReportPdf(
          title: 'Cheque Clearance & Status Statement',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Pending': CurrencyFormatter.exact(
                (((_chequeReportSummary['pendingAmount'] ?? 0)).toDouble())
                    .toDouble(),
                currency: cur),
            'Cleared': CurrencyFormatter.exact(
                (((_chequeReportSummary['clearedAmount'] ?? 0)).toDouble())
                    .toDouble(),
                currency: cur),
            'Overdue': CurrencyFormatter.exact(
                (((_chequeReportSummary['overdueAmount'] ?? 0)).toDouble())
                    .toDouble(),
                currency: cur),
          },
          headers: const [
            'Cheque #',
            'Party Name',
            'Bank',
            'Due Date',
            'Status',
            'Amount'
          ],
          rows: _chequeReportRows
              .map((c) => [
                    c.chequeNumber.isNotEmpty ? c.chequeNumber : c.refNo,
                    c.contactName,
                    c.bankName.isNotEmpty ? c.bankName : '-',
                    c.chequeDueDate.isNotEmpty ? c.chequeDueDate : '-',
                    c.isOverdueCheque
                        ? 'OVERDUE'
                        : c.chequeStatus.toUpperCase(),
                    CurrencyFormatter.exact((c.amount).toDouble(),
                        currency: cur),
                  ])
              .toList(),
        );

      case 11: // Commissions
        return PdfExportService.generateReportPdf(
          title: 'Sales Commission Agents Performance Report',
          subtitle: 'Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Active Agents': '${_commissionReportRows.length}',
          },
          headers: const [
            'Agent Name',
            'Invoices',
            'Sales Volume',
            'Commission Rate',
            'Earned Commission'
          ],
          rows: _commissionReportRows
              .map((row) => [
                    (row['agentName'] as String?) ?? '-',
                    '${row['saleCount'] ?? row['totalSalesCount'] ?? 0}',
                    (CurrencyFormatter.exact(
                        ((((row['totalSales'] ?? row['totalSalesVolume'])
                                        as num?)
                                    ?.toDouble() ??
                                0.0))
                            .toDouble(),
                        currency: cur)),
                    '${((row['commissionPercent'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1)}%',
                    (CurrencyFormatter.exact(
                        ((((row['totalCommission'] ??
                                        row['totalCommissionEarned']) as num?)
                                    ?.toDouble() ??
                                0.0))
                            .toDouble(),
                        currency: cur)),
                  ])
              .toList(),
        );

      default:
        return _buildExecutiveReportPdfBytes();
    }
  }

  void _printCashierDailySales() {
    final cur = widget.settings.currencySymbol;
    final periodStr = _formatPeriod();
    final cashierLabel = _selectedCashierFilter == 'All'
        ? 'All Cashiers / Users'
        : _selectedCashierFilter;
    final summary = (_cashierCollectionReport['summary'] as Map?)
            ?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final cashiers =
        ((_cashierCollectionReport['cashiers'] as List?) ?? const [])
            .cast<Map<String, dynamic>>();

    showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: 'Cashier Daily Sales & Handover - $cashierLabel',
        defaultPaperSize: 'a4',
        settings: widget.settings,
        htmlGenerator: (paperSize) =>
            PrintService.generateCashierDailySalesHtml(
          reportData: _cashierCollectionReport,
          settings: widget.settings,
          period: periodStr,
          cashierLabel: cashierLabel,
          paperSize: paperSize,
        ),
        pdfGenerator: (_) => PdfExportService.generateReportPdf(
          title: 'Cashier Daily Sales & Handover Sheet',
          subtitle: 'Cashier: $cashierLabel • Period: $periodStr',
          settings: widget.settings,
          summaryMetrics: {
            'Total Bills': '${summary['invoiceCount'] ?? 0}',
            'Gross Sales': CurrencyFormatter.exact(
              ((summary['grossSales'] as num?)?.toDouble() ?? 0.0),
              currency: cur,
            ),
            'Net Cash Handover': CurrencyFormatter.exact(
              ((summary['netCashHandover'] as num?)?.toDouble() ?? 0.0),
              currency: cur,
            ),
          },
          headers: const [
            'Cashier',
            'Bills',
            'Gross Sales',
            'Cash Sales',
            'Card / Bank',
            'Khata Rec.',
            'Credit Due',
            'Ref / Exp',
            'Net Cash',
          ],
          rows: cashiers.map((r) {
            final cb = ((r['cardSales'] as num?)?.toDouble() ?? 0.0) +
                ((r['bankOtherSales'] as num?)?.toDouble() ?? 0.0);
            final kh = ((r['khataCashCollected'] as num?)?.toDouble() ?? 0.0) +
                ((r['khataBankCollected'] as num?)?.toDouble() ?? 0.0);
            final ded = ((r['cashRefunds'] as num?)?.toDouble() ?? 0.0) +
                ((r['cashExpenses'] as num?)?.toDouble() ?? 0.0);
            return [
              '${r['cashierName'] ?? 'Cashier'}',
              '${r['invoiceCount'] ?? 0}',
              CurrencyFormatter.exact(
                  (r['grossSales'] as num?)?.toDouble() ?? 0.0,
                  currency: cur),
              CurrencyFormatter.exact(
                  (r['cashSales'] as num?)?.toDouble() ?? 0.0,
                  currency: cur),
              CurrencyFormatter.exact(cb, currency: cur),
              CurrencyFormatter.exact(kh, currency: cur),
              CurrencyFormatter.exact(
                  (r['creditDue'] as num?)?.toDouble() ?? 0.0,
                  currency: cur),
              CurrencyFormatter.exact(ded, currency: cur),
              CurrencyFormatter.exact(
                  (r['netCashHandover'] as num?)?.toDouble() ?? 0.0,
                  currency: cur),
            ];
          }).toList(),
        ),
      ),
    );
  }

  String _buildHtmlForTab(int tabIndex) {
    final cur = widget.settings.currencySymbol;
    final periodStr = _formatPeriod();

    switch (tabIndex) {
      case 1:
        final invoices =
            ((_cashierCollectionReport['invoices'] as List?) ?? const [])
                .cast<Map<String, dynamic>>();
        return PrintService.generateSalesSummaryReportHtml(
          settings: widget.settings,
          reportData: _report,
          quotationStats: _quotationStats,
          invoices: invoices,
          period: periodStr,
        );
      case 4:
        final rawList = List<Map<String, dynamic>>.from(
            _report['topSellingProducts'] as List<dynamic>? ?? []);
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'Top Selling & Trending Products Report',
          subtitle: 'Period: $periodStr',
          summaryMetrics: {'Ranked SKUs': '${rawList.length}'},
          headers: const ['Rank', 'Product Name', 'SKU', 'Qty Sold', 'Revenue'],
          rows: rawList
              .asMap()
              .entries
              .map((e) => [
                    '#${e.key + 1}',
                    '${e.value['name'] ?? 'Product'}',
                    '${e.value['sku'] ?? '-'}',
                    ((e.value['qty'] ?? e.value['quantity']) as num? ?? 0)
                        .toDouble()
                        .toStringAsFixed(1),
                    CurrencyFormatter.exact(
                      ((e.value['revenue'] as num?)?.toDouble() ?? 0.0),
                      currency: cur,
                    ),
                  ])
              .toList(),
        );
      case 5:
        final sv = _report['stockValuation'] as Map<String, dynamic>? ?? {};
        final units = (sv['totalQuantity'] as num?)?.toDouble() ?? 0.0;
        final cost = (sv['stockValueCost'] as num?)?.toDouble() ?? 0.0;
        final retail = (sv['stockValueRetail'] as num?)?.toDouble() ?? 0.0;
        final profit = (sv['potentialProfit'] as num?)?.toDouble() ?? 0.0;
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'Inventory Valuation & Stock Audit Report',
          subtitle: 'Live Warehouse Snapshot',
          summaryMetrics: {
            'Total Units': '${units.toInt()}',
            'Cost Value': CurrencyFormatter.exact(cost, currency: cur),
            'Retail Value': CurrencyFormatter.exact(retail, currency: cur),
          },
          headers: const ['Valuation Metric', 'Value'],
          rows: [
            ['Total Physical Inventory Units', '${units.toInt()} Units'],
            [
              'Stock Asset Value (Purchase Cost)',
              CurrencyFormatter.exact(cost, currency: cur)
            ],
            [
              'Projected Realizable Value (Retail)',
              CurrencyFormatter.exact(retail, currency: cur)
            ],
            [
              'Estimated Unrealized Gross Profit',
              CurrencyFormatter.exact(profit, currency: cur)
            ],
            ['Low Stock Alert Items', '${_lowStock.length} items'],
          ],
        );
      case 6:
        final expList = _report['expenseCategories'] as List<dynamic>? ?? [];
        final totalExp = (_report['totalExpenses'] as double?) ?? 0.0;
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'Operating Expenses Breakdown Report',
          subtitle: 'Period: $periodStr',
          summaryMetrics: {
            'Total Expenses': CurrencyFormatter.exact(totalExp, currency: cur),
            'Categories': '${expList.length}',
          },
          headers: const ['Expense Category', 'Vouchers', 'Share', 'Amount'],
          rows: expList.map((item) {
            final amt = (item['amount'] as num?)?.toDouble() ?? 0.0;
            final cnt = item['count'] as int? ?? 0;
            final pct = totalExp > 0 ? (amt / totalExp) * 100 : 0.0;
            return [
              '${item['category'] ?? 'General'}',
              '$cnt vouchers',
              '${pct.toStringAsFixed(1)}%',
              CurrencyFormatter.exact(amt, currency: cur),
            ];
          }).toList(),
        );
      case 7:
        final outTax = (_report['outputTax'] as double?) ?? 0.0;
        final inTax = (_report['inputTax'] as double?) ?? 0.0;
        final netTax = (_report['netTaxPayable'] as double?) ?? 0.0;
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'Tax & GST Fiscal Statement',
          subtitle: 'Period: $periodStr',
          summaryMetrics: {
            'Output Tax': CurrencyFormatter.exact(outTax, currency: cur),
            'Input Tax': CurrencyFormatter.exact(inTax, currency: cur),
            'Net Payable': CurrencyFormatter.exact(netTax, currency: cur),
          },
          headers: const ['Tax Category', 'Amount'],
          rows: [
            [
              'Output Tax (Collected on Sales)',
              CurrencyFormatter.exact(outTax, currency: cur)
            ],
            [
              'Input Tax (Credit on Purchases)',
              '(${CurrencyFormatter.exact(inTax, currency: cur)})'
            ],
            ['Net Tax Payable', CurrencyFormatter.exact(netTax, currency: cur)],
          ],
        );
      case 9:
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'System Activity Logs & Audit Trail',
          subtitle: 'Latest ${_activityLogs.length} entries',
          headers: const ['Time', 'User', 'Action', 'Entity', 'Details'],
          rows: _activityLogs
              .map((l) => [
                    l.createdAt,
                    l.userName,
                    l.action.toUpperCase(),
                    l.entityType,
                    l.newValues.isNotEmpty
                        ? l.newValues
                        : (l.oldValues.isNotEmpty ? l.oldValues : '-'),
                  ])
              .toList(),
        );
      case 10:
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'Cheque Clearance & Status Statement',
          subtitle: 'Period: $periodStr',
          summaryMetrics: {
            'Pending': CurrencyFormatter.exact(
                (_chequeReportSummary['pendingAmount'] ?? 0).toDouble(),
                currency: cur),
            'Cleared': CurrencyFormatter.exact(
                (_chequeReportSummary['clearedAmount'] ?? 0).toDouble(),
                currency: cur),
            'Overdue': CurrencyFormatter.exact(
                (_chequeReportSummary['overdueAmount'] ?? 0).toDouble(),
                currency: cur),
          },
          headers: const [
            'Cheque #',
            'Party Name',
            'Bank',
            'Due Date',
            'Status',
            'Amount'
          ],
          rows: _chequeReportRows
              .map((c) => [
                    c.chequeNumber.isNotEmpty ? c.chequeNumber : c.refNo,
                    c.contactName,
                    c.bankName.isNotEmpty ? c.bankName : '-',
                    c.chequeDueDate.isNotEmpty ? c.chequeDueDate : '-',
                    c.isOverdueCheque
                        ? 'OVERDUE'
                        : c.chequeStatus.toUpperCase(),
                    CurrencyFormatter.exact(c.amount, currency: cur),
                  ])
              .toList(),
        );
      case 11:
        return PrintService.generateTabularReportHtml(
          settings: widget.settings,
          title: 'Sales Commission Agents Performance Report',
          subtitle: 'Period: $periodStr',
          summaryMetrics: {'Active Agents': '${_commissionReportRows.length}'},
          headers: const [
            'Agent Name',
            'Invoices',
            'Sales Volume',
            'Rate',
            'Earned Commission'
          ],
          rows: _commissionReportRows
              .map((row) => [
                    (row['agentName'] as String?) ?? '-',
                    '${row['saleCount'] ?? row['totalSalesCount'] ?? 0}',
                    CurrencyFormatter.exact(
                      ((row['totalSales'] ?? row['totalSalesVolume']) as num?)
                              ?.toDouble() ??
                          0.0,
                      currency: cur,
                    ),
                    '${((row['commissionPercent'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1)}%',
                    CurrencyFormatter.exact(
                      ((row['totalCommission'] ?? row['totalCommissionEarned'])
                                  as num?)
                              ?.toDouble() ??
                          0.0,
                      currency: cur,
                    ),
                  ])
              .toList(),
        );
      default:
        return PrintService.generateReportHtml(
          settings: widget.settings,
          reportData: _report,
          period: periodStr,
          paperSize: widget.settings.receiptPaperSize,
        );
    }
  }

  void _printActiveReport() {
    switch (_tabController.index) {
      case 0:
        _printExecutiveReport();
        break;
      case 2:
        final cashiers =
            ((_cashierCollectionReport['cashiers'] as List?) ?? const []);
        final invoices =
            ((_cashierCollectionReport['invoices'] as List?) ?? const []);
        if (cashiers.isNotEmpty || invoices.isNotEmpty) {
          _printCashierDailySales();
        } else {
          _printRegisterReport();
        }
        break;
      case 3:
        _printStockExpiryReport();
        break;
      case 8:
        final topDebtors = _report['topDebtors'] as List<dynamic>? ?? [];
        final defaulters = topDebtors
            .map((d) => Contact(
                  id: d['id'] as int?,
                  name: d['name'] as String? ?? 'Customer',
                  phone: d['phone'] as String? ?? '',
                  balance: (d['balance'] as num?)?.toDouble() ?? 0.0,
                  type: 'customer',
                ))
            .toList();
        final html = PrintService.generateDefaultersListHtml(
          defaulters: defaulters,
          settings: widget.settings,
        );
        showDialog(
          context: context,
          builder: (_) => UniversalPrintPreviewDialog(
            title: 'Customer Receivables & Defaulters List',
            htmlContent: html,
            defaultPaperSize: 'a4',
            settings: widget.settings,
            pdfGenerator: (_) => _buildPdfBytesForTab(8),
          ),
        );
        break;
      default:
        final tabTitles = [
          'Profit & Loss Statement',
          'Purchase & Sale Comparative Report',
          'Cash Register Shifts Audit',
          'Stock Expiry & Batches',
          'Top Selling & Trending Products',
          'Inventory Valuation & Audit',
          'Operating Expenses Breakdown',
          'Tax & GST Fiscal Statement',
          'Customer & Supplier Dues',
          'Activity Log & Audit Trail',
          'Cheques Status & Clearance',
          'Commission Agents Performance',
        ];
        final idx = _tabController.index.clamp(0, tabTitles.length - 1);
        final title = tabTitles[idx];
        showDialog(
          context: context,
          builder: (_) => UniversalPrintPreviewDialog(
            title: title,
            htmlContent: _buildHtmlForTab(idx),
            defaultPaperSize: 'a4',
            settings: widget.settings,
            pdfGenerator: (_) => _buildPdfBytesForTab(idx),
          ),
        );
    }
  }

  Future<void> _exportActiveReportPdf() async {
    final messenger = AppToast.of(context);
    final tabTitles = [
      'Executive_Profit_Loss_Report',
      'Purchase_Sale_Comparative_Report',
      'Register_Shifts_Audit_Report',
      'Stock_Expiry_Report',
      'Trending_Products_Report',
      'Inventory_Valuation_Report',
      'Operating_Expenses_Report',
      'Tax_GST_Fiscal_Report',
      'Customer_Supplier_Dues_Report',
      'Activity_Audit_Log_Report',
      'Cheques_Clearance_Report',
      'Commission_Agents_Report',
    ];
    final filename =
        tabTitles[_tabController.index.clamp(0, tabTitles.length - 1)];
    final bytes = await _buildPdfBytesForTab(_tabController.index);
    final file = await PdfExportService.savePdfFile(bytes, filename);
    await PdfExportService.openPdfFile(file);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Report PDF exported & opened: ${file.path}'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  void _showAiReportAnalysisModal() {
    bool analyzing = true;
    String aiResponse = '';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          if (analyzing && aiResponse.isEmpty) {
            AiAssistantService.explainBusinessReports(
              report: _report,
              expiries: _stockExpiryReports,
              lowStock: _lowStock,
              settings: widget.settings,
            ).then((res) {
              if (ctx.mounted) {
                setDlgState(() {
                  analyzing = false;
                  aiResponse = res;
                });
              }
            }).catchError((err) {
              if (ctx.mounted) {
                setDlgState(() {
                  analyzing = false;
                  aiResponse = 'Analysis error: $err';
                });
              }
            });
          }

          final isDark = Theme.of(context).brightness == Brightness.dark;

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3E8FF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.auto_awesome_rounded,
                      color: Color(0xFF7C3AED), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PosLocalization.tr(
                            'AI Business Intelligence & Advisory',
                            settings: widget.settings),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        PosLocalization.tr(
                            'Powered by Google Gemini / OpenAI - Executive Analysis in Roman Urdu',
                            settings: widget.settings),
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 680,
              height: 480,
              child: analyzing
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(
                              color: Color(0xFF7C3AED)),
                          const SizedBox(height: 16),
                          Text(
                            PosLocalization.tr(
                                'AI is analyzing your store sales, margins, expenses, and batch expirations...',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                          Text(
                              PosLocalization.tr(
                                  'Generating executive Roman Urdu summary and strategic advice...',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 11)),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0)),
                        ),
                        child: SelectableText(
                          aiResponse,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.6,
                            color: isDark
                                ? const Color(0xFFF1F5F9)
                                : const Color(0xFF1E293B),
                          ),
                        ),
                      ),
                    ),
            ),
            actions: [
              if (!analyzing && aiResponse.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: Text(PosLocalization.tr('Copy to Clipboard',
                      settings: widget.settings)),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: aiResponse));
                    AppToast.of(context).showSnackBar(
                      SnackBar(
                          content: Text(PosLocalization.tr(
                              'AI Summary copied to clipboard!',
                              settings: widget.settings)),
                          backgroundColor: const Color(0xFF10B981)),
                    );
                  },
                ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                    PosLocalization.tr('Close', settings: widget.settings)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final totalSales = (_report['totalSales'] as double?) ?? 0.0;
    final netProfit = (_report['netProfit'] as double?) ?? 0.0;
    final totalPurchases = (_report['totalPurchases'] as double?) ?? 0.0;
    final stockVal = _report['stockValuation'] as Map<String, dynamic>? ?? {};
    final stockCost = (stockVal['stockValueCost'] as double?) ?? 0.0;

    final user = AuthService.currentUser;
    if (user != null && !user.hasPermission('report.view')) {
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        body: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 480),
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEE2E2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_rounded,
                      size: 48, color: Color(0xFFDC2626)),
                ),
                const SizedBox(height: 20),
                Text(
                  PosLocalization.tr('Access Restricted',
                      settings: widget.settings),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  PosLocalization.tr(
                      'Your account does not have permission to view Business Intelligence, Profit/Loss, and Sales Reports. Please contact your Super Administrator.',
                      settings: widget.settings),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                      height: 1.4),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: Text(
                      PosLocalization.tr('Print My Daily Sales (Own Counter)',
                          settings: widget.settings),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (_) =>
                          MyDailySalesDialog(settings: widget.settings),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Header & Actions
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 12,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.analytics_rounded,
                            color: Color(0xFF4F46E5), size: 28),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            PosLocalization.tr(
                                'Business Intelligence & Advanced ERP Reports',
                                settings: widget.settings),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      PosLocalization.tr(
                          'Multi-dimensional business analytics: Profit & Loss, Purchases, Sales, Taxes, Dues, and Stock Valuation.',
                          settings: widget.settings),
                      style: TextStyle(
                          fontSize: 13,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: PosLocalization.tr('Refresh',
                          settings: widget.settings),
                      icon: const Icon(Icons.refresh_rounded),
                      color: const Color(0xFF4F46E5),
                      onPressed: _load,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Ask AI Business Advisor',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _showAiReportAnalysisModal,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Print Active Report',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _printActiveReport,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Export PDF Report',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _exportActiveReportPdf,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.copy_all_rounded, size: 18),
                      label: Text(
                          PosLocalization.tr('Export / Copy Report',
                              settings: widget.settings),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: _copyFullReportSummary,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 18),

            // 2. Date Range Filter Bar
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    const Icon(Icons.calendar_month_rounded,
                        size: 18, color: Color(0xFF4F46E5)),
                    const SizedBox(width: 8),
                    Text(
                      '${PosLocalization.tr('Period:', settings: widget.settings)} ',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF334155)),
                    ),
                    const SizedBox(width: 6),
                    _filterBtn('today',
                        PosLocalization.tr('Today', settings: widget.settings)),
                    const SizedBox(width: 6),
                    _filterBtn(
                        'yesterday',
                        PosLocalization.tr('Yesterday',
                            settings: widget.settings)),
                    const SizedBox(width: 6),
                    _filterBtn(
                        'week',
                        PosLocalization.tr('7 Days',
                            settings: widget.settings)),
                    const SizedBox(width: 6),
                    _filterBtn('month',
                        PosLocalization.tr('Month', settings: widget.settings)),
                    const SizedBox(width: 6),
                    _filterBtn(
                        'quarter',
                        PosLocalization.tr('Quarterly',
                            settings: widget.settings)),
                    const SizedBox(width: 6),
                    _filterBtn(
                        'year',
                        PosLocalization.tr('Yearly',
                            settings: widget.settings)),
                    const SizedBox(width: 6),
                    _filterBtn(
                        'single',
                        _dateFilter == 'single'
                            ? _formatPeriod()
                            : PosLocalization.tr('Pick Date',
                                settings: widget.settings),
                        isSingleDate: true),
                    const SizedBox(width: 6),
                    _filterBtn(
                        'custom',
                        _dateFilter == 'custom'
                            ? _formatPeriod()
                            : PosLocalization.tr('Date Range',
                                settings: widget.settings),
                        isCustom: true),
                    const SizedBox(width: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _formatPeriod(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF4F46E5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),

            // 3. Top KPI Metric Cards
            Row(
              children: [
                _topKpi(
                    'TOTAL SALES REVENUE',
                    CurrencyFormatter.compact(totalSales, currency: '$cur '),
                    PosLocalization.trParams(
                      '{count} Invoices ({amount})',
                      {
                        'count': '${_report['invoiceCount'] ?? 0}',
                        'amount':
                            CurrencyFormatter.exact(totalSales, currency: cur),
                      },
                      settings: widget.settings,
                    ),
                    const Color(0xFF4F46E5),
                    Icons.point_of_sale_rounded,
                    isDark),
                const SizedBox(width: 14),
                _topKpi(
                  'NET PROFIT / LOSS',
                  (user?.hasPermission('report.view_profit') ?? true)
                      ? CurrencyFormatter.compact(netProfit, currency: '$cur ')
                      : PosLocalization.tr('Restricted',
                          settings: widget.settings),
                  (user?.hasPermission('report.view_profit') ?? true)
                      ? PosLocalization.trParams(
                          'Gross Margin: {amount}',
                          {
                            'amount': CurrencyFormatter.compact(
                                (_report['grossProfit'] as double?) ?? 0.0,
                                currency: cur),
                          },
                          settings: widget.settings,
                        )
                      : PosLocalization.tr('Requires report.view_profit',
                          settings: widget.settings),
                  netProfit >= 0
                      ? const Color(0xFF10B981)
                      : const Color(0xFFEF4444),
                  Icons.trending_up_rounded,
                  isDark,
                ),
                const SizedBox(width: 14),
                _topKpi(
                    'TOTAL PURCHASES',
                    CurrencyFormatter.compact(totalPurchases,
                        currency: '$cur '),
                    PosLocalization.trParams(
                      '{count} POs ({amount})',
                      {
                        'count': '${_report['poCount'] ?? 0}',
                        'amount': CurrencyFormatter.exact(totalPurchases,
                            currency: cur),
                      },
                      settings: widget.settings,
                    ),
                    const Color(0xFFF59E0B),
                    Icons.shopping_cart_checkout_rounded,
                    isDark),
                const SizedBox(width: 14),
                _topKpi(
                  'INVENTORY ASSET VALUE',
                  (user?.hasPermission('report.view_cost_price') ?? true)
                      ? CurrencyFormatter.compact(stockCost, currency: '$cur ')
                      : PosLocalization.tr('Restricted',
                          settings: widget.settings),
                  PosLocalization.trParams(
                    '{count} Total Units',
                    {
                      'count': CurrencyFormatter.count(
                          (stockVal['totalQuantity'] as num?)?.toInt() ?? 0),
                    },
                    settings: widget.settings,
                  ),
                  const Color(0xFF0284C7),
                  Icons.inventory_2_rounded,
                  isDark,
                ),
              ],
            ),
            const SizedBox(height: 20),

            // 4. Tab Bar (9 Multi-Dimensional Executive Reports)
            TabBar(
              controller: _tabController,
              isScrollable: true,
              labelColor: const Color(0xFF4F46E5),
              unselectedLabelColor:
                  isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              indicatorColor: const Color(0xFF4F46E5),
              indicatorWeight: 3,
              tabs: [
                Tab(
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                    text: PosLocalization.tr('Profit & Loss Statement',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.compare_arrows_rounded),
                    text: PosLocalization.tr('Purchase & Sale Report',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.point_of_sale_rounded),
                    text: PosLocalization.tr('Cashier & Shifts',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.event_busy_rounded),
                    text: PosLocalization.tr('Stock Expiry & Batches',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.star_rounded),
                    text: PosLocalization.tr('Trending Top Products',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.inventory_2_outlined),
                    text: PosLocalization.tr('Stock Valuation & Audit',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.pie_chart_outline_rounded),
                    text: PosLocalization.tr('Expense Breakdown',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.receipt_long_rounded),
                    text: PosLocalization.tr('Tax / GST Report',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.people_alt_outlined),
                    text: PosLocalization.tr('Customer & Supplier Dues',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.history_edu_rounded),
                    text: PosLocalization.tr('Activity Log',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.account_balance_outlined),
                    text: PosLocalization.tr('Cheque Reports',
                        settings: widget.settings)),
                Tab(
                    icon: const Icon(Icons.badge_outlined),
                    text: PosLocalization.tr('Commission Agents',
                        settings: widget.settings)),
              ],
            ),
            const SizedBox(height: 16),

            // 5. Tab Views
            _loading
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: TableSkeletonView(rowCount: 6))
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final screenH = MediaQuery.sizeOf(context).height;
                      final dynamicTabHeight =
                          (screenH - 240).clamp(680.0, 1600.0);
                      return SizedBox(
                        height: dynamicTabHeight,
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            // Tab 1: Profit & Loss Statement
                            _buildProfitAndLossTab(cur, isDark),

                            // Tab 2: Purchase & Sale Comparison
                            _buildPurchaseAndSaleTab(cur, isDark),

                            // Tab 3: Cash Register Shifts (Phase 5.1)
                            _buildRegisterShiftTab(cur, isDark),

                            // Tab 4: Stock Expiry & Batches (Phase 5.2)
                            _buildStockExpiryTab(cur, isDark),

                            // Tab 5: Trending Top Products (Phase 5.3)
                            _buildTrendingProductsTab(cur, isDark),

                            // Tab 6: Stock Valuation
                            _buildStockValuationTab(cur, isDark),

                            // Tab 7: Expense Breakdown
                            _buildExpenseBreakdownTab(cur, isDark),

                            // Tab 8: Tax Report
                            _buildTaxReportTab(cur, isDark),

                            // Tab 9: Customer & Supplier Dues
                            _buildContactDuesTab(cur, isDark),

                            // Tab 10: Activity Log / Audit Trail
                            _buildActivityLogTab(isDark),

                            // Tab 11: Cheque Reports (Pending / Cleared)
                            _buildChequeReportTab(cur, isDark),

                            // Tab 12: Commission Agents Report
                            _buildCommissionReportTab(cur, isDark),
                          ],
                        ),
                      );
                    },
                  ),
          ],
        ),
      ),
    );
  }

  Widget _filterBtn(String id, String label,
      {bool isCustom = false, bool isSingleDate = false}) {
    final isSelected = _dateFilter == id;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        if (isSingleDate) {
          _selectSingleDate();
        } else if (isCustom) {
          _selectCustomDateRange();
        } else {
          _applyFilter(id);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF4F46E5) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: isSelected
                  ? const Color(0xFF4F46E5)
                  : (isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1))),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected
                ? Colors.white
                : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  Widget _topKpi(String label, String value, String sub, Color color,
      IconData icon, bool isDark) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PosLocalization.tr(label, settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF64748B))),
                  const SizedBox(height: 3),
                  Text(value,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: color),
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(sub,
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF94A3B8))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===================== TAB 1: PROFIT & LOSS =====================
  Widget _buildProfitAndLossTab(String cur, bool isDark) {
    final canViewProfit =
        AuthService.currentUser?.hasPermission('report.view_profit') ?? true;
    final canViewCost =
        AuthService.currentUser?.hasPermission('report.view_cost_price') ??
            true;
    if (!canViewProfit) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: const Center(
          child: Text(
            'Profit & Loss Statement is restricted. Requires "report.view_profit" permission.',
            style: TextStyle(
                fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
          ),
        ),
      );
    }

    final totalSales = (_report['totalSales'] as double?) ?? 0.0;
    final netSalesExTax = (_report['netSalesExTax'] as double?) ?? totalSales;
    final cogs = (_report['cogs'] as double?) ?? 0.0;
    final grossProfit = (_report['grossProfit'] as double?) ?? 0.0;
    final totalExpenses = (_report['totalExpenses'] as double?) ?? 0.0;
    final shrinkageLoss = (_report['stockAdjustmentLoss'] as double?) ?? 0.0;
    final recovered = (_report['recoveredAmount'] as double?) ?? 0.0;
    final netProfit = (_report['netProfit'] as double?) ?? 0.0;

    return SingleChildScrollView(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${PosLocalization.tr('Comprehensive Profit & Loss Statement', settings: widget.settings)} (${_formatPeriod()})',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6)),
                  child: Text(
                      PosLocalization.tr('Accrual & Cash Integrated',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF4F46E5))),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _reportRow('Net Sales Revenue (Ex-Tax, Net of Returns)',
                CurrencyFormatter.withCompactHint(netSalesExTax, currency: cur),
                isHeader: true),
            const Divider(),
            _reportRow(
              'Cost of Goods Sold (COGS based on purchase cost)',
              canViewCost
                  ? '(${CurrencyFormatter.withCompactHint(cogs, currency: cur)})'
                  : 'Restricted',
              color: Colors.red,
            ),
            const Divider(),
            _reportRow('Gross Profit (Net Sales Ex-Tax - COGS)',
                CurrencyFormatter.withCompactHint(grossProfit, currency: cur),
                isBold: true, color: const Color(0xFF10B981)),
            const Divider(),
            _reportRow('Total Operating Expenses',
                '(${CurrencyFormatter.withCompactHint(totalExpenses, currency: cur)})',
                color: Colors.red),
            const Divider(),
            _reportRow(
                PosLocalization.trParams(
                    'Net Stock Shrinkage Loss (After {amount} Recovered)',
                    {
                      'amount': CurrencyFormatter.withCompactHint(recovered,
                          currency: cur)
                    },
                    settings: widget.settings),
                '(${CurrencyFormatter.withCompactHint(shrinkageLoss, currency: cur)})',
                color:
                    shrinkageLoss > 0 ? Colors.red : const Color(0xFF0284C7)),
            const Divider(),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: netProfit >= 0
                    ? (isDark
                        ? const Color(0xFF064E3B).withValues(alpha: 0.35)
                        : const Color(0xFFECFDF5))
                    : (isDark
                        ? const Color(0xFF7F1D1D).withValues(alpha: 0.35)
                        : const Color(0xFFFEF2F2)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: netProfit >= 0
                        ? (isDark
                            ? const Color(0xFF059669)
                            : const Color(0xFFA7F3D0))
                        : (isDark
                            ? const Color(0xFFDC2626)
                            : const Color(0xFFFECACA))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr(
                                'NET BUSINESS PROFIT / OPERATING MARGIN:',
                                settings: widget.settings),
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: netProfit >= 0
                                    ? (isDark
                                        ? const Color(0xFF6EE7B7)
                                        : const Color(0xFF065F46))
                                    : (isDark
                                        ? const Color(0xFFFCA5A5)
                                        : const Color(0xFF991B1B)))),
                        const SizedBox(height: 2),
                        Text(
                            'Net Margin: ${totalSales > 0 ? ((netProfit / totalSales) * 100).toStringAsFixed(1) : "0.0"}% | Exact: ${CurrencyFormatter.exact(netProfit, currency: cur)}',
                            style: TextStyle(
                                fontSize: 11,
                                color: netProfit >= 0
                                    ? (isDark
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFF047857))
                                    : (isDark
                                        ? const Color(0xFFFECACA)
                                        : const Color(0xFFB91C1C)))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    CurrencyFormatter.compact(netProfit, currency: '$cur '),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: netProfit >= 0
                          ? (isDark
                              ? const Color(0xFF6EE7B7)
                              : const Color(0xFF065F46))
                          : (isDark
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFF991B1B)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===================== TAB 2: PURCHASE & SALE =====================
  Widget _buildPurchaseAndSaleTab(String cur, bool isDark) {
    final totalSales = (_report['totalSales'] as double?) ?? 0.0;
    final paidSales = (_report['totalPaidSales'] as double?) ?? 0.0;
    final dueSales = (_report['totalDueSales'] as double?) ?? 0.0;

    final totalPurchases = (_report['totalPurchases'] as double?) ?? 0.0;
    final paidPurchases = (_report['totalPaidPurchases'] as double?) ?? 0.0;
    final duePurchases = (_report['totalDuePurchases'] as double?) ?? 0.0;

    final netTradeDifference = totalSales - totalPurchases;

    return SingleChildScrollView(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                      '${PosLocalization.tr('Purchase & Sale Comparative Report', settings: widget.settings)} (${_formatPeriod()})',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 16),
                  label: Text(
                      PosLocalization.tr('Print Sales & Purchase',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12)),
                  onPressed: () {
                    final invoices =
                        ((_cashierCollectionReport['invoices'] as List?) ??
                                const [])
                            .cast<Map<String, dynamic>>();
                    showDialog(
                      context: context,
                      builder: (_) => UniversalPrintPreviewDialog(
                        title: 'Purchase & Sale Report (${_formatPeriod()})',
                        htmlContent:
                            PrintService.generateSalesSummaryReportHtml(
                          settings: widget.settings,
                          reportData: _report,
                          quotationStats: _quotationStats,
                          invoices: invoices,
                          period: _formatPeriod(),
                        ),
                        defaultPaperSize: 'a4',
                        settings: widget.settings,
                        pdfGenerator: (_) => _buildPdfBytesForTab(1),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                // Sales Box
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color:
                              const Color(0xFF4F46E5).withValues(alpha: 0.2)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr('SALES BREAKDOWN',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF4F46E5))),
                        const SizedBox(height: 12),
                        _miniPnl(
                            'Total Invoiced Sales',
                            CurrencyFormatter.withCompactHint(totalSales,
                                currency: cur),
                            isBold: true),
                        _miniPnl(
                            'Received / Paid Amount',
                            CurrencyFormatter.withCompactHint(paidSales,
                                currency: cur),
                            color: const Color(0xFF10B981)),
                        _miniPnl(
                            'Outstanding Sales Due',
                            CurrencyFormatter.withCompactHint(dueSales,
                                currency: cur),
                            color: const Color(0xFFEF4444)),
                        _miniPnl(
                            'Total Invoice Count',
                            PosLocalization.trParams(
                              '{count} invoices',
                              {
                                'count': CurrencyFormatter.count(
                                    _report['invoiceCount'] ?? 0),
                              },
                              settings: widget.settings,
                            )),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                // Purchases Box
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color:
                              const Color(0xFFF59E0B).withValues(alpha: 0.2)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr('PURCHASES BREAKDOWN',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD97706))),
                        const SizedBox(height: 12),
                        _miniPnl(
                            'Total Purchases (Stock)',
                            CurrencyFormatter.withCompactHint(totalPurchases,
                                currency: cur),
                            isBold: true),
                        _miniPnl(
                            'Paid to Suppliers',
                            CurrencyFormatter.withCompactHint(paidPurchases,
                                currency: cur),
                            color: const Color(0xFF10B981)),
                        _miniPnl(
                            'Supplier Due Payable',
                            CurrencyFormatter.withCompactHint(duePurchases,
                                currency: cur),
                            color: const Color(0xFFEF4444)),
                        _miniPnl(
                            'Total Purchase Orders',
                            PosLocalization.trParams(
                              '{count} orders',
                              {
                                'count': CurrencyFormatter.count(
                                    _report['poCount'] ?? 0),
                              },
                              settings: widget.settings,
                            )),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _reportRow(
                'Sales vs Purchase Net Trade Difference',
                CurrencyFormatter.exact((netTradeDifference).toDouble(),
                    currency: cur),
                isBold: true,
                color: netTradeDifference >= 0
                    ? const Color(0xFF10B981)
                    : Colors.red),
            const Divider(),
            _reportRow('Outstanding Trade Receivables (Customer Dues)',
                CurrencyFormatter.exact((dueSales).toDouble(), currency: cur),
                color: const Color(0xFFEF4444)),
            const Divider(),
            _reportRow(
                'Outstanding Trade Payables (Supplier Dues)',
                CurrencyFormatter.exact((duePurchases).toDouble(),
                    currency: cur),
                color: const Color(0xFFEF4444)),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0EA5E9).withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: const Color(0xFF0EA5E9).withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PosLocalization.tr('QUOTATION -> INVOICE CONVERSION FUNNEL',
                        settings: widget.settings),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0284C7)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _kpiBox(
                          'Total Quotations',
                          '${_quotationStats['totalQuotations'] ?? 0}',
                          isDark
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFF0F172A)),
                      const SizedBox(width: 12),
                      _kpiBox(
                          'Converted Invoices',
                          '${_quotationStats['convertedQuotations'] ?? 0}',
                          const Color(0xFF10B981)),
                      const SizedBox(width: 12),
                      _kpiBox(
                          'Pending Quotes',
                          '${_quotationStats['pendingQuotations'] ?? 0}',
                          const Color(0xFFF59E0B)),
                      const SizedBox(width: 12),
                      _kpiBox(
                        'Conversion Rate',
                        '${((_quotationStats['conversionRate'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1)}%',
                        const Color(0xFF4F46E5),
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

  Widget _buildCashierCollectionSection(String cur, bool isDark) {
    final summary = (_cashierCollectionReport['summary'] as Map?)
            ?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final rows = ((_cashierCollectionReport['cashiers'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final invoices =
        ((_cashierCollectionReport['invoices'] as List?) ?? const [])
            .cast<Map<String, dynamic>>();
    final allNames =
        ((_cashierCollectionReport['cashierNames'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
    final dropdownOptions = <String>['All', ...allNames];
    final safeValue = dropdownOptions.contains(_selectedCashierFilter)
        ? _selectedCashierFilter
        : 'All';

    final grossSales = (summary['grossSales'] as num?)?.toDouble() ?? 0.0;
    final totalCollection =
        (summary['totalCollection'] as num?)?.toDouble() ?? 0.0;
    final creditDue = (summary['creditDue'] as num?)?.toDouble() ?? 0.0;
    final cashRefunds = (summary['cashRefunds'] as num?)?.toDouble() ?? 0.0;
    final cashExpenses = (summary['cashExpenses'] as num?)?.toDouble() ?? 0.0;
    final netCashHandover =
        (summary['netCashHandover'] as num?)?.toDouble() ?? 0.0;
    final invoiceCount = (summary['invoiceCount'] as num?)?.toInt() ?? 0;

    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderCol),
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
                    Text(
                      PosLocalization.tr(
                          'Cashier Sales & Daily Collection Handover',
                          settings: widget.settings),
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: textPrimary),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      PosLocalization.trParams(
                        'Per-user sales, Cash/Card/Bank collections, Khata recoveries & Net Cash Handover ({period})',
                        {'period': _formatPeriod()},
                        settings: widget.settings,
                      ),
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 205,
                    child: SmartMenuDropdown<String>(
                      value: safeValue,
                      items: dropdownOptions,
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr(
                            'Filter by Cashier / User',
                            settings: widget.settings),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      labelBuilder: (name) => name == 'All'
                          ? PosLocalization.tr('All Cashiers / Users',
                              settings: widget.settings)
                          : name,
                      onChanged: (v) {
                        setState(() => _selectedCashierFilter = v);
                        _reloadCashierCollection();
                      },
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.print_rounded, size: 16),
                    label: Text(
                      _selectedCashierFilter == 'All'
                          ? PosLocalization.tr('Print Daily Cashier Sales',
                              settings: widget.settings)
                          : PosLocalization.trParams(
                              'Print {name} Sales',
                              {'name': _selectedCashierFilter},
                              settings: widget.settings,
                            ),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    onPressed: _printCashierDailySales,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _miniCollectionCard(
                PosLocalization.trParams(
                  'Gross Sales ({count} bills)',
                  {'count': '$invoiceCount'},
                  settings: widget.settings,
                ),
                CurrencyFormatter.exact(grossSales, currency: cur),
                const Color(0xFF4F46E5),
                isDark,
              ),
              _miniCollectionCard(
                'Total Collected (Cash + Bank)',
                CurrencyFormatter.exact(totalCollection, currency: cur),
                const Color(0xFF0284C7),
                isDark,
              ),
              _miniCollectionCard(
                'Credit / Udhaar Sales',
                CurrencyFormatter.exact(creditDue, currency: cur),
                const Color(0xFFD97706),
                isDark,
              ),
              _miniCollectionCard(
                'Cash Refunds + Cash Exp',
                CurrencyFormatter.exact(cashRefunds + cashExpenses,
                    currency: cur),
                const Color(0xFFDC2626),
                isDark,
              ),
              _miniCollectionCard(
                'NET CASH HANDOVER',
                CurrencyFormatter.exact(netCashHandover, currency: cur),
                const Color(0xFF059669),
                isDark,
                highlight: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                PosLocalization.tr(
                    'No cashier sales or collections recorded in this period.',
                    settings: widget.settings),
                style: TextStyle(color: textSecondary, fontSize: 12.5),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 38,
                dataRowMinHeight: 40,
                dataRowMaxHeight: 48,
                headingRowColor: WidgetStateProperty.all(
                  isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                ),
                columns: [
                  DataColumn(
                      label: Text(
                          PosLocalization.tr('Cashier / User',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Bills',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Gross Sales',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Cash Sales',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Card / Bank',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Khata Rec.',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Credit Due',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Cash Ref/Exp',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12))),
                  DataColumn(
                      numeric: true,
                      label: Text(
                          PosLocalization.tr('Net Cash Handover',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: Color(0xFF059669)))),
                ],
                rows: rows.map((r) {
                  final cardBank =
                      ((r['cardSales'] as num?)?.toDouble() ?? 0.0) +
                          ((r['bankOtherSales'] as num?)?.toDouble() ?? 0.0);
                  final khataRec =
                      ((r['khataCashCollected'] as num?)?.toDouble() ?? 0.0) +
                          ((r['khataBankCollected'] as num?)?.toDouble() ??
                              0.0);
                  final refExp =
                      ((r['cashRefunds'] as num?)?.toDouble() ?? 0.0) +
                          ((r['cashExpenses'] as num?)?.toDouble() ?? 0.0);
                  final handover =
                      (r['netCashHandover'] as num?)?.toDouble() ?? 0.0;
                  return DataRow(cells: [
                    DataCell(Text('${r['cashierName']}',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                            color: textPrimary))),
                    DataCell(Text('${r['invoiceCount']}')),
                    DataCell(Text(CurrencyFormatter.exact(
                        (r['grossSales'] as num?)?.toDouble() ?? 0.0,
                        currency: cur))),
                    DataCell(Text(CurrencyFormatter.exact(
                        (r['cashSales'] as num?)?.toDouble() ?? 0.0,
                        currency: cur))),
                    DataCell(
                        Text(CurrencyFormatter.exact(cardBank, currency: cur))),
                    DataCell(
                        Text(CurrencyFormatter.exact(khataRec, currency: cur))),
                    DataCell(Text(
                      CurrencyFormatter.exact(
                          (r['creditDue'] as num?)?.toDouble() ?? 0.0,
                          currency: cur),
                      style: const TextStyle(color: Color(0xFFD97706)),
                    )),
                    DataCell(Text(
                      CurrencyFormatter.exact(refExp, currency: cur),
                      style: const TextStyle(color: Color(0xFFDC2626)),
                    )),
                    DataCell(Text(
                      CurrencyFormatter.exact(handover, currency: cur),
                      style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF059669)),
                    )),
                  ]);
                }).toList(),
              ),
            ),
          if (invoices.isNotEmpty) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderCol),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Itemized Bills in Period (${invoices.length}${invoices.length >= 500 ? '+' : ''})',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                        ),
                      ),
                      Text(
                        _selectedCashierFilter == 'All'
                            ? 'Showing latest ${invoices.take(40).length} bills'
                            : 'Cashier: $_selectedCashierFilter',
                        style: TextStyle(fontSize: 11.5, color: textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowHeight: 34,
                      dataRowMinHeight: 34,
                      dataRowMaxHeight: 42,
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
                                PosLocalization.tr('Date & Time',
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
                                PosLocalization.tr('Cashier',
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
                      rows: invoices.take(40).map((inv) {
                        final dt =
                            DateTime.tryParse('${inv['created_at'] ?? ''}');
                        final dtLabel = dt != null
                            ? DateFormat('dd MMM, hh:mm a').format(dt)
                            : '${inv['created_at'] ?? '-'}';
                        final tot =
                            (inv['total_amount'] as num?)?.toDouble() ?? 0.0;
                        final paid =
                            (inv['paid_amount'] as num?)?.toDouble() ?? 0.0;
                        final due =
                            (inv['due_amount'] as num?)?.toDouble() ?? 0.0;
                        return DataRow(cells: [
                          DataCell(Text('${inv['invoice_no'] ?? '-'}',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: textPrimary))),
                          DataCell(Text(dtLabel,
                              style: const TextStyle(fontSize: 11.5))),
                          DataCell(Text('${inv['customer_name'] ?? 'Walk-in'}',
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text('${inv['cashier_name'] ?? 'Cashier'}',
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text(
                              '${inv['payment_method'] ?? 'cash'}'
                                  .toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w600))),
                          DataCell(Text(
                              CurrencyFormatter.exact(tot, currency: cur),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 12))),
                          DataCell(Text(
                              CurrencyFormatter.exact(paid, currency: cur),
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text(
                            due > 0.01
                                ? CurrencyFormatter.exact(due, currency: cur)
                                : '-',
                            style: TextStyle(
                              fontSize: 12,
                              color: due > 0.01
                                  ? const Color(0xFFD97706)
                                  : textSecondary,
                            ),
                          )),
                        ]);
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _miniCollectionCard(
    String label,
    String value,
    Color accent,
    bool isDark, {
    bool highlight = false,
  }) {
    return Container(
      constraints: const BoxConstraints(minWidth: 175),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: highlight
            ? accent.withValues(alpha: isDark ? 0.22 : 0.10)
            : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight
              ? accent.withValues(alpha: 0.55)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            PosLocalization.tr(label, settings: widget.settings),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: highlight
                  ? accent
                  : (isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B)),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  // ===================== TAB 3: CASH REGISTER & SHIFT AUDIT (PHASE 5.1) =====================
  Widget _buildRegisterShiftTab(String cur, bool isDark) {
    double totalCash = 0.0;
    double totalCard = 0.0;
    double totalVariance = 0.0;
    int openCount = 0;

    for (final r in _registerReports) {
      final status = (r['status'] as String?) ?? 'closed';
      final cash = (r['total_sales_cash'] as num?)?.toDouble() ?? 0.0;
      final card = (r['total_sales_card'] as num?)?.toDouble() ?? 0.0;
      final other = (r['total_sales_other'] as num?)?.toDouble() ?? 0.0;
      final diff = (r['difference'] as num?)?.toDouble() ?? 0.0;

      totalCash += cash;
      totalCard += (card + other);
      if (status == 'open') {
        openCount++;
      } else {
        totalVariance += diff;
      }
    }

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCashierCollectionSection(cur, isDark),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Row 1: Header & Print
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              PosLocalization.tr(
                                  'Cash Register Sessions & Shift Reconciliation Audit',
                                  settings: widget.settings),
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 3),
                          Text(
                              PosLocalization.trParams(
                                'Auditing cashier shifts, drawer cash floats, and discrepancy reconciliation in {period}',
                                {'period': _formatPeriod()},
                                settings: widget.settings,
                              ),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 16),
                      label: Text(
                          PosLocalization.tr('Print Shift Audit',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12)),
                      onPressed: _printRegisterReport,
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Row 2: KPI Mini Cards
                Row(
                  children: [
                    _kpiBox(
                        'Total Shifts Audited',
                        PosLocalization.trParams(
                          '{count} Shifts',
                          {'count': '${_registerReports.length}'},
                          settings: widget.settings,
                        ),
                        const Color(0xFF4F46E5)),
                    const SizedBox(width: 12),
                    _kpiBox(
                        'Active Open Shifts',
                        PosLocalization.trParams(
                          '{count} Active',
                          {'count': '$openCount'},
                          settings: widget.settings,
                        ),
                        openCount > 0
                            ? const Color(0xFF10B981)
                            : const Color(0xFF64748B)),
                    const SizedBox(width: 12),
                    _kpiBox(
                        'Total Cash Sales',
                        CurrencyFormatter.exact((totalCash).toDouble(),
                            currency: cur),
                        const Color(0xFF047857)),
                    const SizedBox(width: 12),
                    _kpiBox(
                        'Total Digital / Card',
                        CurrencyFormatter.exact((totalCard).toDouble(),
                            currency: cur),
                        const Color(0xFF0284C7)),
                    const SizedBox(width: 12),
                    _kpiBox(
                        'Net Cash Variance',
                        '${totalVariance >= 0 ? '+' : ''}${CurrencyFormatter.exact((totalVariance).toDouble(), currency: cur)}',
                        totalVariance >= 0
                            ? const Color(0xFF10B981)
                            : const Color(0xFFEF4444)),
                  ],
                ),
                const SizedBox(height: 14),

                // Row 3: Filter & Search Bar
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _statusChip(
                        'all',
                        PosLocalization.trParams(
                          'All Shifts ({count})',
                          {'count': '${_registerReports.length}'},
                          settings: widget.settings,
                        ),
                        _registerStatusFilter == 'all', (val) {
                      setState(() => _registerStatusFilter = val);
                      _reloadRegisters();
                    }),
                    _statusChip(
                        'open',
                        PosLocalization.trParams(
                          'Open Shifts ({count})',
                          {'count': '$openCount'},
                          settings: widget.settings,
                        ),
                        _registerStatusFilter == 'open', (val) {
                      setState(() => _registerStatusFilter = val);
                      _reloadRegisters();
                    }),
                    _statusChip(
                        'closed',
                        PosLocalization.trParams(
                          'Closed Shifts ({count})',
                          {'count': '${_registerReports.length - openCount}'},
                          settings: widget.settings,
                        ),
                        _registerStatusFilter == 'closed', (val) {
                      setState(() => _registerStatusFilter = val);
                      _reloadRegisters();
                    }),
                    SizedBox(
                      width: 240,
                      height: 36,
                      child: TextField(
                        controller: _registerSearchCtrl,
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr('Search Cashier Name...',
                              settings: widget.settings),
                          hintStyle: const TextStyle(fontSize: 12),
                          prefixIcon: const Icon(Icons.search, size: 16),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 10),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        onChanged: (_) => _reloadRegisters(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Row 4: Data Table
                _registerReports.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Center(
                          child: Text(PosLocalization.tr(
                              'No cash register shifts logged for this period.',
                              settings: widget.settings)),
                        ),
                      )
                    : AppResponsiveTable(
                        child: DataTable(
                          headingRowColor: WidgetStateProperty.all(isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC)),
                          columnSpacing: 18,
                          columns: [
                            DataColumn(
                                label: Text(
                                    PosLocalization.tr('# SHIFT',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                label: Text(
                                    PosLocalization.tr('CASHIER',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                label: Text(
                                    PosLocalization.tr('STATUS',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                label: Text(
                                    PosLocalization.tr('SHIFT STARTED',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                label: Text(
                                    PosLocalization.tr('SHIFT CLOSED',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                numeric: true,
                                label: Text(
                                    PosLocalization.tr('OPENING',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                numeric: true,
                                label: Text(
                                    PosLocalization.tr('CASH SALES',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                numeric: true,
                                label: Text(
                                    PosLocalization.tr('CARD / OTHER',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                numeric: true,
                                label: Text(
                                    PosLocalization.tr('TOTAL SALES',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                numeric: true,
                                label: Text(
                                    PosLocalization.tr('COUNTED CASH',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                numeric: true,
                                label: Text(
                                    PosLocalization.tr('VARIANCE',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                            DataColumn(
                                label: Text(
                                    PosLocalization.tr('ACTION',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11))),
                          ],
                          rows: _registerReports.map((r) {
                            final id = r['id'] ?? 0;
                            final cashier =
                                (r['cashier_name'] as String?) ?? 'Unknown';
                            final status = (r['status'] as String?) ?? 'closed';
                            final openedAt = (r['opened_at'] as String?) ?? '-';
                            final closedAt = (r['closed_at'] as String?) ??
                                (status == 'open' ? 'Active' : '-');
                            final opening =
                                (r['opening_amount'] as num?)?.toDouble() ??
                                    0.0;
                            final cash =
                                (r['total_sales_cash'] as num?)?.toDouble() ??
                                    0.0;
                            final card =
                                (r['total_sales_card'] as num?)?.toDouble() ??
                                    0.0;
                            final other =
                                (r['total_sales_other'] as num?)?.toDouble() ??
                                    0.0;
                            final totalSales =
                                (r['total_sales'] as num?)?.toDouble() ??
                                    (cash + card + other);
                            final closing =
                                (r['closing_amount'] as num?)?.toDouble() ??
                                    0.0;
                            final diff =
                                (r['difference'] as num?)?.toDouble() ?? 0.0;

                            return DataRow(
                              cells: [
                                DataCell(Text('#$id',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'monospace'))),
                                DataCell(Text(cashier,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                                DataCell(
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: status == 'open'
                                          ? const Color(0xFF10B981)
                                              .withValues(alpha: 0.15)
                                          : Colors.grey.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      status.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: status == 'open'
                                            ? (Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? const Color(0xFF34D399)
                                                : const Color(0xFF047857))
                                            : (Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? const Color(0xFFCBD5E1)
                                                : const Color(0xFF475569)),
                                      ),
                                    ),
                                  ),
                                ),
                                DataCell(Text(openedAt,
                                    style: const TextStyle(fontSize: 11))),
                                DataCell(Text(closedAt,
                                    style: const TextStyle(fontSize: 11))),
                                DataCell(Text(CurrencyFormatter.exact(
                                    (opening).toDouble(),
                                    currency: cur))),
                                DataCell(Text(
                                    CurrencyFormatter.exact((cash).toDouble(),
                                        currency: cur),
                                    style: TextStyle(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? const Color(0xFF34D399)
                                            : const Color(0xFF047857),
                                        fontWeight: FontWeight.bold))),
                                DataCell(Text(
                                    CurrencyFormatter.exact(
                                        ((card + other)).toDouble(),
                                        currency: cur),
                                    style: TextStyle(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? const Color(0xFF60A5FA)
                                            : const Color(0xFF1E40AF)))),
                                DataCell(Text(
                                    CurrencyFormatter.exact(
                                        (totalSales).toDouble(),
                                        currency: cur),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900))),
                                DataCell(Text(
                                    status == 'closed'
                                        ? CurrencyFormatter.exact(
                                            (closing).toDouble(),
                                            currency: cur)
                                        : '--',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                                DataCell(
                                  status == 'open'
                                      ? const Text('--')
                                      : Text(
                                          diff == 0.0
                                              ? 'Match'
                                              : (diff > 0
                                                  ? '+${CurrencyFormatter.exact((diff).toDouble(), currency: cur)}'
                                                  : '-${CurrencyFormatter.exact(((-diff)).toDouble(), currency: cur)}'),
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: diff == 0.0
                                                ? const Color(0xFF10B981)
                                                : (diff > 0
                                                    ? const Color(0xFF047857)
                                                    : const Color(0xFFEF4444)),
                                          ),
                                        ),
                                ),
                                DataCell(
                                  IconButton(
                                    tooltip: PosLocalization.tr(
                                        'View Shift Z-Report / Reconciliation',
                                        settings: widget.settings),
                                    icon: const Icon(Icons.receipt_long_rounded,
                                        size: 18, color: Color(0xFF4F46E5)),
                                    onPressed: () => _showShiftZReport(r),
                                  ),
                                ),
                              ],
                            );
                          }).toList(),
                        ),
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===================== TAB 4: STOCK EXPIRY & BATCHES (PHASE 5.2) =====================
  Widget _buildStockExpiryTab(String cur, bool isDark) {
    int expiredCount = 0;
    int criticalCount = 0;
    int warningCount = 0;
    double costAtRisk = 0.0;

    for (final item in _stockExpiryReports) {
      final days = item['days_remaining'] as int?;
      final cost = (item['stock_value_cost'] as num?)?.toDouble() ?? 0.0;
      if (days != null) {
        if (days < 0) {
          expiredCount++;
          costAtRisk += cost;
        } else if (days <= 30) {
          criticalCount++;
          costAtRisk += cost;
        } else if (days <= 60) {
          warningCount++;
        }
      }
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        PosLocalization.tr(
                            'Stock Expiry & Batch Traceability Report',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 3),
                    Text(
                        PosLocalization.tr(
                            'Track batches, expiry dates, and quarantined items with potential financial loss at risk.',
                            settings: widget.settings),
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B))),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.print_rounded, size: 16),
                label: Text(
                    PosLocalization.tr('Print Expiry List',
                        settings: widget.settings),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12)),
                onPressed: _printStockExpiryReport,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // KPI Cards
          Row(
            children: [
              _kpiBox(
                  'Already Expired',
                  PosLocalization.trParams(
                    '{count} Products',
                    {'count': '$expiredCount'},
                    settings: widget.settings,
                  ),
                  const Color(0xFFDC2626)),
              const SizedBox(width: 12),
              _kpiBox(
                  'Expiring in ≤ 30 Days',
                  PosLocalization.trParams(
                    '{count} Products',
                    {'count': '$criticalCount'},
                    settings: widget.settings,
                  ),
                  const Color(0xFFEA580C)),
              const SizedBox(width: 12),
              _kpiBox(
                  'Expiring in 31-60 Days',
                  PosLocalization.trParams(
                    '{count} Products',
                    {'count': '$warningCount'},
                    settings: widget.settings,
                  ),
                  const Color(0xFFCA8A04)),
              const SizedBox(width: 12),
              _kpiBox(
                  'Cost Value at Risk',
                  CurrencyFormatter.exact((costAtRisk).toDouble(),
                      currency: cur),
                  const Color(0xFFDC2626)),
              const SizedBox(width: 12),
              _kpiBox(
                  'Monitored Batches',
                  PosLocalization.trParams(
                    '{count} Items',
                    {'count': '${_stockExpiryReports.length}'},
                    settings: widget.settings,
                  ),
                  const Color(0xFF0284C7)),
            ],
          ),
          const SizedBox(height: 14),

          // Filter bar
          Wrap(
            spacing: 6,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _statusChip(
                  'all',
                  PosLocalization.trParams(
                    'All Tracked ({count})',
                    {'count': '${_stockExpiryReports.length}'},
                    settings: widget.settings,
                  ),
                  _stockExpiryFilter == 'all', (val) {
                setState(() => _stockExpiryFilter = val);
                _reloadStockExpiry();
              }),
              _statusChip(
                  'expired',
                  PosLocalization.tr('Already Expired',
                      settings: widget.settings),
                  _stockExpiryFilter == 'expired', (val) {
                setState(() => _stockExpiryFilter = val);
                _reloadStockExpiry();
              }),
              _statusChip(
                  '30_days',
                  PosLocalization.tr('Expiring in 30 Days',
                      settings: widget.settings),
                  _stockExpiryFilter == '30_days', (val) {
                setState(() => _stockExpiryFilter = val);
                _reloadStockExpiry();
              }),
              _statusChip(
                  '60_days',
                  PosLocalization.tr('Expiring in 60 Days',
                      settings: widget.settings),
                  _stockExpiryFilter == '60_days', (val) {
                setState(() => _stockExpiryFilter = val);
                _reloadStockExpiry();
              }),
              _statusChip(
                  '90_days',
                  PosLocalization.tr('Expiring in 90 Days',
                      settings: widget.settings),
                  _stockExpiryFilter == '90_days', (val) {
                setState(() => _stockExpiryFilter = val);
                _reloadStockExpiry();
              }),
              SizedBox(
                width: 240,
                height: 36,
                child: TextField(
                  controller: _stockExpirySearchCtrl,
                  decoration: InputDecoration(
                    hintText: PosLocalization.tr(
                        'Search Product, SKU, Batch...',
                        settings: widget.settings),
                    hintStyle: const TextStyle(fontSize: 12),
                    prefixIcon: const Icon(Icons.search, size: 16),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (_) => _reloadStockExpiry(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Table
          Expanded(
            child: _stockExpiryReports.isEmpty
                ? Center(
                    child: Text(PosLocalization.tr(
                        'No products matching expiry filter.',
                        settings: widget.settings)))
                : SingleChildScrollView(
                    child: AppResponsiveTable(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC)),
                        columnSpacing: 16,
                        columns: [
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('SKU / BARCODE',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('PRODUCT NAME',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('CATEGORY',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('BATCH #',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('EXPIRY DATE',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('STATUS / DAYS',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              numeric: true,
                              label: Text(
                                  PosLocalization.tr('STOCK',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              numeric: true,
                              label: Text(
                                  PosLocalization.tr('UNIT COST',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              numeric: true,
                              label: Text(
                                  PosLocalization.tr('COST AT RISK',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('ACTIONS',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                        ],
                        rows: _stockExpiryReports.map((item) {
                          final pId = item['product_id'] as int? ?? 0;
                          final sku = (item['sku'] as String?) ?? '-';
                          final name =
                              (item['product_name'] as String?) ?? 'Product';
                          final category =
                              (item['category_name'] as String?) ?? 'General';
                          final batch =
                              (item['batch_number'] as String?) ?? '-';
                          final exp = (item['expiry_date'] as String?) ?? '-';
                          final days = item['days_remaining'] as int?;
                          final qty =
                              (item['stock_quantity'] as num?)?.toDouble() ??
                                  0.0;
                          final cost =
                              (item['purchase_price'] as num?)?.toDouble() ??
                                  0.0;
                          final costAtRisk =
                              (item['stock_value_cost'] as num?)?.toDouble() ??
                                  (qty * cost);

                          Widget badge;
                          if (days == null) {
                            badge = const Text('--');
                          } else if (days < 0) {
                            badge = Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: const Color(0xFFFCA5A5))),
                              child: Text(
                                  PosLocalization.trParams(
                                    'EXPIRED ({days}d ago)',
                                    {'days': '${-days}'},
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFDC2626))),
                            );
                          } else if (days <= 30) {
                            badge = Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFFFEDD5),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: const Color(0xFFFDBA74))),
                              child: Text(
                                  PosLocalization.trParams(
                                    'CRITICAL ({days} days)',
                                    {'days': '$days'},
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFEA580C))),
                            );
                          } else if (days <= 60) {
                            badge = Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFFEF9C3),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: const Color(0xFFFDE047))),
                              child: Text(
                                  PosLocalization.trParams(
                                    'WARNING ({days} days)',
                                    {'days': '$days'},
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFCA8A04))),
                            );
                          } else {
                            badge = Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: const Color(0xFFA7F3D0))),
                              child: Text(
                                  PosLocalization.trParams(
                                    'VALID ({days} days)',
                                    {'days': '$days'},
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF047857))),
                            );
                          }

                          return DataRow(
                            cells: [
                              DataCell(Text(sku,
                                  style: const TextStyle(
                                      fontSize: 11, fontFamily: 'monospace'))),
                              DataCell(Text(name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold))),
                              DataCell(Text(category,
                                  style: const TextStyle(fontSize: 11))),
                              DataCell(Text(batch,
                                  style: const TextStyle(
                                      fontSize: 11, fontFamily: 'monospace'))),
                              DataCell(Text(exp,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold))),
                              DataCell(badge),
                              DataCell(Text('${qty.toInt()}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold))),
                              DataCell(Text(
                                (AuthService.currentUser?.hasPermission(
                                            'report.view_cost_price') ??
                                        true)
                                    ? CurrencyFormatter.exact((cost).toDouble(),
                                        currency: cur)
                                    : 'Restricted',
                              )),
                              DataCell(Text(
                                (AuthService.currentUser?.hasPermission(
                                            'report.view_cost_price') ??
                                        true)
                                    ? CurrencyFormatter.exact(
                                        (costAtRisk).toDouble(),
                                        currency: cur)
                                    : 'Restricted',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: (days != null && days <= 30)
                                        ? (isDark
                                            ? const Color(0xFFF87171)
                                            : const Color(0xFFDC2626))
                                        : (isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A))),
                              )),
                              DataCell(
                                IconButton(
                                  tooltip: PosLocalization.tr(
                                      'View Product Details',
                                      settings: widget.settings),
                                  icon: const Icon(Icons.visibility_rounded,
                                      size: 18, color: Color(0xFF4F46E5)),
                                  onPressed: () => _viewProductDetails(pId),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ===================== TAB 5: TRENDING TOP PRODUCTS (ENHANCED PHASE 5.3) =====================
  Widget _buildTrendingProductsTab(String cur, bool isDark) {
    final rawList = List<Map<String, dynamic>>.from(
        _report['topSellingProducts'] as List<dynamic>? ?? []);

    // Sort according to _trendingSort
    if (_trendingSort == 'rev') {
      rawList.sort((a, b) {
        final revA = (a['revenue'] as num?)?.toDouble() ?? 0.0;
        final revB = (b['revenue'] as num?)?.toDouble() ?? 0.0;
        return revB.compareTo(revA);
      });
    } else {
      rawList.sort((a, b) {
        final qtyA = (a['quantity'] as num?)?.toDouble() ?? 0.0;
        final qtyB = (b['quantity'] as num?)?.toDouble() ?? 0.0;
        return qtyB.compareTo(qtyA);
      });
    }

    final maxVal = rawList.isEmpty
        ? 1.0
        : (_trendingSort == 'rev'
            ? ((rawList.first['revenue'] as num?)?.toDouble() ?? 1.0)
            : ((rawList.first['quantity'] as num?)?.toDouble() ?? 1.0));

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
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
                    Text(
                        PosLocalization.tr(
                            'Top Selling & Trending Products Analysis',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 3),
                    Text(
                        PosLocalization.trParams(
                          'Ranked performance in {period}',
                          {'period': _formatPeriod()},
                          settings: widget.settings,
                        ),
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B))),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Segmented sorting toggle
              Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1)),
                ),
                padding: const EdgeInsets.all(2),
                child: Row(
                  children: [
                    _toggleBtn(
                        'qty',
                        PosLocalization.tr('By Units Sold (Volume)',
                            settings: widget.settings),
                        _trendingSort == 'qty',
                        (val) => setState(() => _trendingSort = val)),
                    _toggleBtn(
                        'rev',
                        PosLocalization.tr('By Revenue (Rs)',
                            settings: widget.settings),
                        _trendingSort == 'rev',
                        (val) => setState(() => _trendingSort = val)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: rawList.isEmpty
                ? Center(
                    child: Text(PosLocalization.tr(
                        'No sales records found for this period.',
                        settings: widget.settings)))
                : SingleChildScrollView(
                    child: AppResponsiveTable(
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC)),
                        columnSpacing: 20,
                        columns: [
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('# RANK',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('PRODUCT NAME',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('SKU / BARCODE',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              label: Text(
                                  PosLocalization.tr('MARKET SHARE',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              numeric: true,
                              label: Text(
                                  PosLocalization.tr('QUANTITY SOLD',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                          DataColumn(
                              numeric: true,
                              label: Text(
                                  PosLocalization.tr('TOTAL REVENUE',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11))),
                        ],
                        rows: List.generate(rawList.length, (idx) {
                          final item = rawList[idx];
                          final qty =
                              (item['quantity'] as num?)?.toDouble() ?? 0.0;
                          final rev =
                              (item['revenue'] as num?)?.toDouble() ?? 0.0;
                          final currentVal = _trendingSort == 'rev' ? rev : qty;
                          final pct = maxVal > 0
                              ? (currentVal / maxVal).clamp(0.0, 1.0)
                              : 0.0;

                          Color rankColor =
                              isDark ? Colors.white38 : Colors.grey;
                          if (idx == 0) {
                            rankColor = const Color(0xFFF59E0B); // Gold
                          } else if (idx == 1) {
                            rankColor = const Color(0xFF94A3B8); // Silver
                          } else if (idx == 2) {
                            rankColor = const Color(0xFFD97706); // Bronze
                          }

                          return DataRow(
                            cells: [
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: rankColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color:
                                            rankColor.withValues(alpha: 0.4)),
                                  ),
                                  child: Text(
                                    '#${idx + 1}',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: idx < 3
                                            ? rankColor
                                            : (isDark
                                                ? Colors.white70
                                                : Colors.black87)),
                                  ),
                                ),
                              ),
                              DataCell(
                                InkWell(
                                  onTap: () {
                                    final pid =
                                        (item['productId'] as num?)?.toInt() ??
                                            0;
                                    if (pid > 0) _viewProductDetails(pid);
                                  },
                                  child: Text(
                                    item['name'] as String,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF4F46E5),
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(Text(item['sku'] as String,
                                  style: const TextStyle(
                                      fontSize: 12, fontFamily: 'monospace'))),
                              DataCell(
                                SizedBox(
                                  width: 140,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value: pct,
                                          backgroundColor: isDark
                                              ? const Color(0xFF334155)
                                              : const Color(0xFFE2E8F0),
                                          valueColor: AlwaysStoppedAnimation<
                                                  Color>(
                                              idx == 0
                                                  ? const Color(0xFF10B981)
                                                  : const Color(0xFF4F46E5)),
                                          minHeight: 6,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                          '${(pct * 100).toStringAsFixed(1)}% of top seller',
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Color(0xFF94A3B8))),
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(Text('${qty.toInt()} units',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _trendingSort == 'qty'
                                          ? const Color(0xFF4F46E5)
                                          : null))),
                              DataCell(Text(
                                  CurrencyFormatter.exact((rev).toDouble(),
                                      currency: cur),
                                  style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: _trendingSort == 'rev'
                                          ? const Color(0xFF10B981)
                                          : null))),
                            ],
                          );
                        }),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _showShiftZReport(Map<String, dynamic> r) {
    final reg = CashRegister.fromMap(r);
    showDialog(
      context: context,
      builder: (_) => RegisterReportDialog(
        isZReport: reg.status == 'closed',
        register: reg,
        settings: widget.settings,
        actualCash: reg.status == 'closed' ? reg.closingAmount : null,
        closeNote: reg.note,
      ),
    );
  }

  Future<void> _viewProductDetails(int productId) async {
    final db = await DatabaseService.initialize();
    final p = await db.getProductById(productId);
    if (p != null && mounted) {
      showDialog(
        context: context,
        builder: (_) => ProductDetailDialog(
          product: p,
          settings: widget.settings,
        ),
      );
    }
  }

  Widget _statusChip(
      String val, String label, bool isSelected, Function(String) onSelect) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => onSelect(val),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF4F46E5) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color: isSelected
                  ? const Color(0xFF4F46E5)
                  : (isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1))),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected
                ? Colors.white
                : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  Widget _toggleBtn(
      String val, String label, bool isSelected, Function(String) onSelect) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => onSelect(val),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF4F46E5) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isSelected
                ? Colors.white
                : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
        ),
      ),
    );
  }

  // ===================== TAB 4: STOCK VALUATION & AUDIT =====================
  Widget _buildStockValuationTab(String cur, bool isDark) {
    final canViewCost =
        AuthService.currentUser?.hasPermission('report.view_cost_price') ??
            true;
    final canViewProfit =
        AuthService.currentUser?.hasPermission('report.view_profit') ?? true;
    final sv = _report['stockValuation'] as Map<String, dynamic>? ?? {};
    final totalUnits = (sv['totalQuantity'] as num?)?.toDouble() ?? 0.0;
    final stockCost = (sv['stockValueCost'] as double?) ?? 0.0;
    final stockRetail = (sv['stockValueRetail'] as double?) ?? 0.0;
    final potentialProfit = (sv['potentialProfit'] as double?) ?? 0.0;
    final costLabel = canViewCost
        ? CurrencyFormatter.compact(stockCost, currency: '$cur ')
        : 'Restricted';
    final profitLabel = canViewProfit
        ? CurrencyFormatter.compact(potentialProfit, currency: '$cur ')
        : 'Restricted';
    final costRowLabel = canViewCost
        ? CurrencyFormatter.withCompactHint(stockCost, currency: cur)
        : 'Restricted';
    final profitRowLabel = canViewProfit
        ? CurrencyFormatter.withCompactHint(potentialProfit, currency: cur)
        : 'Restricted';

    return SingleChildScrollView(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                PosLocalization.tr('Inventory Valuation & Stock Audit Report',
                    settings: widget.settings),
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Row(
              children: [
                _kpiBox(
                    'Total Stock Units',
                    PosLocalization.trParams(
                      '{count} units',
                      {'count': CurrencyFormatter.count(totalUnits.toInt())},
                      settings: widget.settings,
                    ),
                    const Color(0xFF004EEB)),
                const SizedBox(width: 12),
                _kpiBox(
                    'Stock Value by Cost', costLabel, const Color(0xFF64748B)),
                const SizedBox(width: 12),
                _kpiBox(
                    'Stock Value by Retail',
                    CurrencyFormatter.compact(stockRetail, currency: '$cur '),
                    const Color(0xFF10B981)),
                const SizedBox(width: 12),
                _kpiBox('Potential Retail Margin', profitLabel,
                    const Color(0xFF8B5CF6)),
              ],
            ),
            const SizedBox(height: 24),
            _reportRow(
                'Inventory Valuation at Purchase Price (Asset)', costRowLabel,
                isHeader: true),
            const Divider(),
            _reportRow('Projected Realizable Value at Selling Price',
                CurrencyFormatter.withCompactHint(stockRetail, currency: cur),
                isHeader: true),
            const Divider(),
            _reportRow('Estimated Unrealized Gross Margin', profitRowLabel,
                isBold: true, color: const Color(0xFF10B981)),
            const Divider(),
            _reportRow(
              'Margin Return on Inventory Investment',
              (canViewCost && canViewProfit)
                  ? '${stockCost > 0 ? ((potentialProfit / stockCost) * 100).toStringAsFixed(1) : "0.0"}%'
                  : PosLocalization.tr('Restricted', settings: widget.settings),
            ),
            const Divider(),
            _reportRow(
                'Products with Low Stock Alerts',
                PosLocalization.trParams(
                  '{count} items',
                  {'count': '${_lowStock.length}'},
                  settings: widget.settings,
                ),
                color: _lowStock.isNotEmpty ? Colors.red : Colors.green),
            if (_lowStock.isNotEmpty) ...[
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.warning_amber_rounded, size: 16),
                label: Text(
                    PosLocalization.trParams(
                      'View {count} Low Stock Alert Items',
                      {'count': '${_lowStock.length}'},
                      settings: widget.settings,
                    ),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12)),
                onPressed: _showLowStockModal,
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ===================== TAB 5: EXPENSE BREAKDOWN =====================
  Widget _buildExpenseBreakdownTab(String cur, bool isDark) {
    final expList = _report['expenseCategories'] as List<dynamic>? ?? [];
    final totalExpenses = (_report['totalExpenses'] as double?) ?? 0.0;

    return Material(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                      PosLocalization.tr('Operating Expenses by Category',
                          settings: widget.settings),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 12),
                Text(
                    PosLocalization.trParams(
                      'Total Expenses: {amount}',
                      {
                        'amount': CurrencyFormatter.exact(
                            (totalExpenses).toDouble(),
                            currency: cur),
                      },
                      settings: widget.settings,
                    ),
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, color: Colors.red)),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: expList.isEmpty
                  ? Center(
                      child: Text(PosLocalization.tr(
                          'No expense records logged for this period.',
                          settings: widget.settings)))
                  : ListView.separated(
                      itemCount: expList.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final item = expList[idx] as Map<String, dynamic>;
                        final amt = (item['amount'] as num?)?.toDouble() ?? 0.0;
                        final count = item['count'] as int? ?? 0;
                        final pct = totalExpenses > 0
                            ? (amt / totalExpenses) * 100
                            : 0.0;

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444)
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8)),
                                child: const Icon(Icons.money_off_rounded,
                                    color: Color(0xFFEF4444), size: 18),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item['category'] as String,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13)),
                                    const SizedBox(height: 2),
                                    Text(
                                        '$count vouchers  •  ${pct.toStringAsFixed(1)}% of total expenses',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF94A3B8))),
                                  ],
                                ),
                              ),
                              Text(
                                CurrencyFormatter.exact((amt).toDouble(),
                                    currency: cur),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                    color: Color(0xFFEF4444)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ===================== TAB 6: TAX / GST REPORT =====================
  Widget _buildTaxReportTab(String cur, bool isDark) {
    final outputTax = (_report['outputTax'] as double?) ?? 0.0;
    final inputTax = (_report['inputTax'] as double?) ?? 0.0;
    final netTaxPayable = (_report['netTaxPayable'] as double?) ?? 0.0;

    return SingleChildScrollView(
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                PosLocalization.tr('Tax / Sales Tax / VAT Summary',
                    settings: widget.settings),
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            _reportRow('Output Tax (Sales Tax Collected from Customers)',
                CurrencyFormatter.withCompactHint(outputTax, currency: cur),
                isHeader: true),
            const Divider(),
            _reportRow('Input Tax (Sales Tax Paid on Supplier Purchases)',
                '(${CurrencyFormatter.withCompactHint(inputTax, currency: cur)})',
                color: const Color(0xFF10B981)),
            const Divider(),
            _reportRow('Net Tax Payable to Tax Authorities (Output - Input)',
                CurrencyFormatter.withCompactHint(netTaxPayable, currency: cur),
                isBold: true,
                color: netTaxPayable >= 0
                    ? const Color(0xFFEF4444)
                    : const Color(0xFF10B981)),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: const Color(0xFF4F46E5).withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded,
                      color: Color(0xFF4F46E5)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      PosLocalization.tr(
                          'Net Tax Payable is calculated according to standard tax regulations (Output Tax on Sales minus Input Tax credit on Purchases).',
                          settings: widget.settings),
                      style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? Colors.white70
                              : const Color(0xFF334155)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===================== TAB 7: CONTACT DUES =====================
  Widget _buildContactDuesTab(String cur, bool isDark) {
    final custDue = (_report['totalCustomerDue'] as double?) ?? 0.0;
    final suppDue = (_report['totalSupplierPayable'] as double?) ?? 0.0;
    final topDebtors = _report['topDebtors'] as List<dynamic>? ?? [];
    final topCreditors = _report['topCreditors'] as List<dynamic>? ?? [];

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Customer Debtors
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                        PosLocalization.tr('Top Customer Debtors (Receivables)',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF4F46E5))),
                    Text(
                        PosLocalization.trParams(
                          'Total: {amount}',
                          {
                            'amount': CurrencyFormatter.exact(
                                (custDue).toDouble(),
                                currency: cur),
                          },
                          settings: widget.settings,
                        ),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFEF4444))),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: topDebtors.isEmpty
                      ? Center(
                          child: Text(PosLocalization.tr(
                              'No outstanding customer receivables.',
                              settings: widget.settings)))
                      : ListView.separated(
                          itemCount: topDebtors.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (itemCtx, idx) {
                            final d = topDebtors[idx] as Map<String, dynamic>;
                            final bal =
                                (d['balance'] as num?)?.toDouble() ?? 0.0;
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () async {
                                final contactId = d['id'] as int?;
                                if (contactId != null && contactId > 0) {
                                  final db = await DatabaseService.initialize();
                                  final contact =
                                      await db.getContactById(contactId);
                                  if (!mounted) return;
                                  if (contact != null) {
                                    showDialog(
                                      context: context,
                                      builder: (_) => ContactLedgerDialog(
                                        contact: contact,
                                        contactType: 'customer',
                                        settings: widget.settings,
                                        onPaymentRecorded: _load,
                                      ),
                                    );
                                  }
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 6, horizontal: 4),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: const Color(0xFF4F46E5)
                                          .withValues(alpha: 0.1),
                                      child: const Icon(
                                          Icons.person_outline_rounded,
                                          size: 15,
                                          color: Color(0xFF4F46E5)),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(d['name'] as String,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                          const SizedBox(height: 2),
                                          Text(d['phone'] as String,
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey)),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          CurrencyFormatter.exact(
                                              (bal).toDouble(),
                                              currency: cur),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13,
                                              color: Color(0xFFEF4444)),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          PosLocalization.tr('Ledger →',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Color(0xFF4F46E5),
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),
          // Supplier Creditors
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                        PosLocalization.tr('Top Supplier Creditors (Payables)',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFD97706))),
                    Text(
                        PosLocalization.trParams(
                          'Total: {amount}',
                          {
                            'amount': CurrencyFormatter.exact(
                                (suppDue).toDouble(),
                                currency: cur),
                          },
                          settings: widget.settings,
                        ),
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFEF4444))),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: topCreditors.isEmpty
                      ? Center(
                          child: Text(PosLocalization.tr(
                              'No outstanding supplier payables.',
                              settings: widget.settings)))
                      : ListView.separated(
                          itemCount: topCreditors.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (itemCtx, idx) {
                            final c = topCreditors[idx] as Map<String, dynamic>;
                            final bal =
                                (c['balance'] as num?)?.toDouble() ?? 0.0;
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () async {
                                final contactId = c['id'] as int?;
                                if (contactId != null && contactId > 0) {
                                  final db = await DatabaseService.initialize();
                                  final contact =
                                      await db.getContactById(contactId);
                                  if (!mounted) return;
                                  if (contact != null) {
                                    showDialog(
                                      context: context,
                                      builder: (_) => ContactLedgerDialog(
                                        contact: contact,
                                        contactType: 'supplier',
                                        settings: widget.settings,
                                        onPaymentRecorded: _load,
                                      ),
                                    );
                                  }
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 6, horizontal: 4),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: const Color(0xFFD97706)
                                          .withValues(alpha: 0.1),
                                      child: const Icon(
                                          Icons.storefront_outlined,
                                          size: 15,
                                          color: Color(0xFFD97706)),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(c['name'] as String,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                          const SizedBox(height: 2),
                                          Text(c['phone'] as String,
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey)),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          CurrencyFormatter.exact(
                                              (bal).toDouble(),
                                              currency: cur),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13,
                                              color: Color(0xFFEF4444)),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          PosLocalization.tr('Ledger →',
                                              settings: widget.settings),
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Color(0xFFD97706),
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportRow(String title, String val,
      {bool isHeader = false, bool isBold = false, Color? color}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(PosLocalization.tr(title, settings: widget.settings),
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: isHeader || isBold
                        ? FontWeight.bold
                        : FontWeight.normal)),
          ),
          const SizedBox(width: 12),
          Text(
            val,
            style: TextStyle(
              fontSize: 14,
              fontWeight:
                  isHeader || isBold ? FontWeight.bold : FontWeight.w600,
              color: color ?? (isDark ? Colors.white : const Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniPnl(String label, String val,
      {bool isBold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(PosLocalization.tr(label, settings: widget.settings),
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          Text(val,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
                  color: color)),
        ],
      ),
    );
  }

  Widget _kpiBox(String title, String val, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(PosLocalization.tr(title, settings: widget.settings),
                style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(val,
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildActivityLogTab(bool isDark) {
    final canViewAudit =
        AuthService.currentUser?.hasPermission('report.view_audit_log') ?? true;
    if (!canViewAudit) {
      return Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline_rounded,
                  size: 42, color: Color(0xFFDC2626)),
              const SizedBox(height: 10),
              Text(
                  PosLocalization.tr('Access Restricted',
                      settings: widget.settings),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(PosLocalization.tr(
                  'Permission "report.view_audit_log" is required to inspect system audit trails.',
                  settings: widget.settings)),
            ],
          ),
        ),
      );
    }

    Color actionColor(String action) {
      switch (action.toLowerCase()) {
        case 'created':
          return const Color(0xFF10B981);
        case 'deleted':
          return const Color(0xFFEF4444);
        default:
          return const Color(0xFF3B82F6);
      }
    }

    return Material(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        PosLocalization.tr('System Activity & Audit Trail',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    Text(
                      PosLocalization.trParams(
                        'Immutable CRUD history across sales, quotations, products, contacts, roles, and settings ({count} records)',
                        {'count': '${_activityLogs.length}'},
                        settings: widget.settings,
                      ),
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(
                      PosLocalization.tr('Refresh', settings: widget.settings)),
                  onPressed: _reloadActivityLogs,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 230,
                  child: SmartMenuDropdown<String>(
                    value: _activityEntityFilter,
                    items: const [
                      'All',
                      'sale',
                      'quotation',
                      'product',
                      'purchase',
                      'contact',
                      'customer_group',
                      'tax_group',
                      'user',
                      'role',
                      'business_settings',
                    ],
                    decoration: InputDecoration(
                        labelText: PosLocalization.tr('Entity Filter',
                            settings: widget.settings),
                        isDense: true),
                    labelBuilder: (val) => PosLocalization.tr(
                        switch (val) {
                          'All' => 'All Entities',
                          'sale' => 'Sales',
                          'quotation' => 'Quotations',
                          'product' => 'Products',
                          'purchase' => 'Purchases',
                          'contact' => 'Contacts',
                          'customer_group' => 'Customer Groups',
                          'tax_group' => 'Tax Groups',
                          'user' => 'Users',
                          'role' => 'Roles & RBAC',
                          'business_settings' => 'Settings',
                          _ => val,
                        },
                        settings: widget.settings),
                    onChanged: (val) {
                      setState(() => _activityEntityFilter = val);
                      _reloadActivityLogs();
                    },
                  ),
                ),
                SizedBox(
                  width: 185,
                  child: SmartMenuDropdown<String>(
                    value: _activityActionFilter,
                    items: const ['All', 'created', 'updated', 'deleted'],
                    decoration: InputDecoration(
                        labelText: PosLocalization.tr('Action Filter',
                            settings: widget.settings),
                        isDense: true),
                    labelBuilder: (val) => PosLocalization.tr(
                        switch (val) {
                          'All' => 'All Actions',
                          'created' => 'Created',
                          'updated' => 'Updated',
                          'deleted' => 'Deleted',
                          _ => val,
                        },
                        settings: widget.settings),
                    onChanged: (val) {
                      setState(() => _activityActionFilter = val);
                      _reloadActivityLogs();
                    },
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    controller: _activitySearchCtrl,
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Search actor / values',
                          settings: widget.settings),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _reloadActivityLogs(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Expanded(
              child: _activityLogs.isEmpty
                  ? Center(
                      child: Text(
                          PosLocalization.tr(
                              'No activity records matching filter.',
                              settings: widget.settings),
                          style: const TextStyle(color: Color(0xFF64748B))),
                    )
                  : ListView.separated(
                      itemCount: _activityLogs.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final entry = _activityLogs[idx];
                        final badgeCol = actionColor(entry.action);
                        return ListTile(
                          dense: true,
                          leading: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: badgeCol.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              entry.action.toUpperCase(),
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: badgeCol),
                            ),
                          ),
                          title: Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${entry.entityType}${entry.entityId != null ? " #${entry.entityId}" : ""}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              Text(
                                PosLocalization.trParams(
                                  'by {user}',
                                  {'user': entry.userName},
                                  settings: widget.settings,
                                ),
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            entry.newValues.isNotEmpty
                                ? entry.newValues
                                : (entry.oldValues.isNotEmpty
                                    ? entry.oldValues
                                    : entry.createdAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                entry.createdAt.length > 16
                                    ? entry.createdAt.substring(0, 16)
                                    : entry.createdAt,
                                style: const TextStyle(
                                    fontSize: 11, color: Color(0xFF64748B)),
                              ),
                              if ((entry.oldValues.isNotEmpty) ||
                                  (entry.newValues.isNotEmpty))
                                TextButton(
                                  onPressed: () {
                                    showDialog(
                                      context: context,
                                      builder: (dCtx) => AlertDialog(
                                        title: Text(
                                          '${entry.action.toUpperCase()} ${entry.entityType} #${entry.entityId ?? ""}',
                                        ),
                                        content: SizedBox(
                                          width: 460,
                                          child: SingleChildScrollView(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(PosLocalization.trParams(
                                                  'Actor: {user} ({date})',
                                                  {
                                                    'user': entry.userName,
                                                    'date': entry.createdAt,
                                                  },
                                                  settings: widget.settings,
                                                )),
                                                const SizedBox(height: 10),
                                                if (entry
                                                    .oldValues.isNotEmpty) ...[
                                                  Text(
                                                      PosLocalization.tr(
                                                          'Old Values:',
                                                          settings:
                                                              widget.settings),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  SelectableText(
                                                      entry.oldValues),
                                                  const SizedBox(height: 8),
                                                ],
                                                if (entry
                                                    .newValues.isNotEmpty) ...[
                                                  Text(
                                                      PosLocalization.tr(
                                                          'New Values:',
                                                          settings:
                                                              widget.settings),
                                                      style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold)),
                                                  SelectableText(
                                                      entry.newValues),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(dCtx),
                                            child: Text(PosLocalization.tr(
                                                'Close',
                                                settings: widget.settings)),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                  child: Text(
                                      PosLocalization.tr('Inspect Diff',
                                          settings: widget.settings),
                                      style: const TextStyle(fontSize: 11.5)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChequeReportTab(String cur, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _topKpi(
                'PENDING CHEQUES',
                CurrencyFormatter.exact(
                    (((_chequeReportSummary['pendingAmount'] ?? 0)).toDouble())
                        .toDouble(),
                    currency: cur),
                '${_chequeReportSummary['pendingCount'] ?? 0} Pending',
                const Color(0xFFF59E0B),
                Icons.pending_actions_rounded,
                isDark),
            const SizedBox(width: 12),
            _topKpi(
                'CLEARED CHEQUES',
                CurrencyFormatter.exact(
                    (((_chequeReportSummary['clearedAmount'] ?? 0)).toDouble())
                        .toDouble(),
                    currency: cur),
                '${_chequeReportSummary['clearedCount'] ?? 0} Cleared',
                const Color(0xFF10B981),
                Icons.check_circle_outline_rounded,
                isDark),
            const SizedBox(width: 12),
            _topKpi(
                'OVERDUE CHEQUES',
                CurrencyFormatter.exact(
                    (((_chequeReportSummary['overdueAmount'] ?? 0)).toDouble())
                        .toDouble(),
                    currency: cur),
                '${_chequeReportSummary['overdueCount'] ?? 0} Overdue',
                Colors.red,
                Icons.warning_amber_rounded,
                isDark),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            clipBehavior: Clip.antiAlias,
            child: _chequeReportRows.isEmpty
                ? Center(
                    child: Text(
                        PosLocalization.tr(
                            'No cheque transactions recorded in this system.',
                            settings: widget.settings),
                        style: const TextStyle(color: Colors.grey)))
                : ListView.separated(
                    itemCount: _chequeReportRows.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: borderColor),
                    itemBuilder: (_, idx) {
                      final c = _chequeReportRows[idx];
                      final st = c.isOverdueCheque
                          ? 'OVERDUE'
                          : c.chequeStatus.toUpperCase();
                      return ListTile(
                        dense: true,
                        title: Text(
                          '${c.chequeNumber.isNotEmpty ? "${PosLocalization.tr('Cheque', settings: widget.settings)} #${c.chequeNumber}" : c.refNo} • ${c.contactName}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        subtitle: Text(
                          PosLocalization.trParams(
                            'Bank: {bank} • Due: {due} • Status: {status}',
                            {
                              'bank': c.bankName.isEmpty ? '-' : c.bankName,
                              'due': c.chequeDueDate.isEmpty
                                  ? '-'
                                  : c.chequeDueDate,
                              'status': PosLocalization.tr(st,
                                  settings: widget.settings),
                            },
                            settings: widget.settings,
                          ),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: Text(
                            CurrencyFormatter.exact((c.amount).toDouble(),
                                currency: cur),
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13)),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildCommissionReportTab(String cur, bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: _commissionReportRows.isEmpty
          ? Center(
              child: Text(
                  PosLocalization.tr('No commission agents registered yet.',
                      settings: widget.settings),
                  style: const TextStyle(color: Colors.grey)))
          : ListView.separated(
              itemCount: _commissionReportRows.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: borderColor),
              itemBuilder: (_, idx) {
                final r = _commissionReportRows[idx];
                return ListTile(
                  dense: true,
                  title: Text(
                      '${r['agentName']} (${((r['commissionPercent'] as double?) ?? 0.0).toStringAsFixed(1)}%)',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: Text(
                    PosLocalization.trParams(
                      'Invoices: {count} • Total Sales: {total}',
                      {
                        'count': '${r['saleCount']}',
                        'total': CurrencyFormatter.exact(
                            (((r['totalSales'] as double?) ?? 0.0)).toDouble(),
                            currency: cur),
                      },
                      settings: widget.settings,
                    ),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  trailing: Text(
                    CurrencyFormatter.exact(
                        (((r['totalCommission'] as double?) ?? 0.0)).toDouble(),
                        currency: cur),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: Color(0xFF10B981)),
                  ),
                );
              },
            ),
    );
  }
}
