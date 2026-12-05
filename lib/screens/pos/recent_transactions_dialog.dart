import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:flutter/services.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import 'receipt_dialog.dart';
import 'my_daily_sales_dialog.dart';
import '../returns/sales_return_dialog.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';

class RecentTransactionsDialog extends StatefulWidget {
  final BusinessSettings settings;
  final String initialStatus;

  const RecentTransactionsDialog({
    super.key,
    required this.settings,
    this.initialStatus = 'all',
  });

  @override
  State<RecentTransactionsDialog> createState() =>
      _RecentTransactionsDialogState();
}

class _RecentTransactionsDialogState extends State<RecentTransactionsDialog> {
  bool _loading = true;
  List<Sale> _allSales = [];
  List<Sale> _filteredSales = [];
  String _selectedMethod = 'all';
  late String _selectedStatus; // 'all', 'final', 'draft', 'quotation'

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedStatus = widget.initialStatus;
    _loadRecentSales();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRecentSales() async {
    setState(() => _loading = true);
    final db = await DatabaseService.initialize();
    final sales = await db.getSales(limit: 50);
    if (mounted) {
      setState(() {
        _allSales = sales;
        _applyFilter();
        _loading = false;
      });
    }
  }

  void _applyFilter() {
    final query = _searchCtrl.text.trim().toLowerCase();
    setState(() {
      _filteredSales = _allSales.where((s) {
        if (_selectedStatus != 'all' && s.saleStatus != _selectedStatus) {
          return false;
        }
        if (_selectedMethod != 'all' &&
            s.paymentMethod.toLowerCase() != _selectedMethod) {
          return false;
        }
        if (query.isNotEmpty) {
          final inv = s.invoiceNo.toLowerCase();
          final cust = s.customerName.toLowerCase();
          return inv.contains(query) || cust.contains(query);
        }
        return true;
      }).toList();
    });
  }

  Future<void> _reprintReceipt(Sale summarySale) async {
    final db = await DatabaseService.initialize();
    final fullSale = await db.getSaleByInvoiceNo(summarySale.invoiceNo);
    if (!mounted) return;

    if (fullSale == null) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Could not load sale details for printing.')),
            backgroundColor: Colors.red),
      );
      return;
    }

    double? custPrevBal;
    if (fullSale.customerId != null) {
      final cust = await db.getContactById(fullSale.customerId!);
      if (cust != null) {
        custPrevBal = fullSale.saleStatus == 'final'
            ? (cust.balance - fullSale.dueAmount)
            : cust.balance;
      }
    }
    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReceiptDialog(
        sale: fullSale,
        settings: widget.settings,
        tenderedAmount: fullSale.paidAmount,
        changeReturn: 0.0,
        customerPreviousBalance: custPrevBal,
      ),
    );
  }

  Future<void> _initiateReturn(Sale summarySale) async {
    if (summarySale.saleStatus != 'final') {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Returns can only be processed for finalized sales.')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    final db = await DatabaseService.initialize();
    final fullSale = await db.getSaleByInvoiceNo(summarySale.invoiceNo);
    if (!mounted) return;

    if (fullSale == null) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'Could not load sale items for return processing.')),
            backgroundColor: Colors.red),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (_) => SalesReturnDialog(
        settings: widget.settings,
        initialSale: fullSale,
        onReturnSuccess: () {
          _loadRecentSales();
          AppToast.of(context).showSnackBar(
            SnackBar(
                content:
                    Text(PosLocalization.tr('Return processed successfully!')),
                backgroundColor: Colors.green),
          );
        },
      ),
    );
  }

  Future<void> _transferSaleToLedger(Sale sale) async {
    final db = await DatabaseService.initialize();
    final contacts = await db.getContacts(type: 'customer');
    if (!mounted) return;

    Contact? selectedContact;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final bg = isDark ? const Color(0xFF1E293B) : Colors.white;
            final textCol = isDark ? Colors.white : const Color(0xFF0F172A);

            return AlertDialog(
              backgroundColor: bg,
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
                    child: const Icon(Icons.account_balance_wallet_outlined,
                        color: Color(0xFF0D9488), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      PosLocalization.tr('Transfer Invoice to Customer Ledger'),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: textCol),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Assign invoice ${sale.invoiceNo} (Total: ${CurrencyFormatter.exact((sale.totalAmount).toDouble(), currency: widget.settings.currencySymbol)}) to an existing customer account/khata ledger. Outstanding balance (${CurrencyFormatter.exact((sale.dueAmount).toDouble(), currency: widget.settings.currencySymbol)}) will be linked directly to their customer balance.',
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF475569)),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      PosLocalization.tr('Select Target Customer Account:'),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: textCol),
                    ),
                    const SizedBox(height: 8),
                    Autocomplete<Contact>(
                      displayStringForOption: (c) =>
                          '${c.name} (${c.phone.isNotEmpty ? c.phone : "No Phone"})',
                      optionsBuilder: (textEditingValue) {
                        if (textEditingValue.text.isEmpty) {
                          return contacts;
                        }
                        return contacts.where((c) =>
                            c.name.toLowerCase().contains(
                                textEditingValue.text.toLowerCase()) ||
                            c.phone.contains(textEditingValue.text));
                      },
                      onSelected: (c) {
                        setDialogState(() {
                          selectedContact = c;
                        });
                      },
                      fieldViewBuilder:
                          (context, controller, focusNode, onFieldSubmitted) {
                        return TextField(
                          controller: controller,
                          focusNode: focusNode,
                          autofocus: true,
                          style: TextStyle(color: textCol, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'Type customer name or phone...'),
                            prefixIcon:
                                const Icon(Icons.person_search, size: 20),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                          ),
                        );
                      },
                    ),
                    if (selectedContact != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF0D9488).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_outline,
                                color: Color(0xFF0D9488), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Will transfer to: ${selectedContact!.name} (Current Balance: ${CurrencyFormatter.exact((selectedContact!.balance).toDouble(), currency: widget.settings.currencySymbol)})',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0D9488)),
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
                  child: Text(PosLocalization.tr('Cancel')),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: selectedContact == null
                      ? null
                      : () => Navigator.pop(dialogCtx, true),
                  child: Text(PosLocalization.tr('Confirm Transfer')),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == true && selectedContact != null && sale.id != null) {
      await db.transferSaleToCustomer(
          saleId: sale.id!, contact: selectedContact!);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Successfully transferred invoice ${sale.invoiceNo} to ${selectedContact!.name}\'s ledger!',
            ),
            backgroundColor: const Color(0xFF0D9488),
          ),
        );
        _loadRecentSales();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;

    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final bgHeader = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Center(
        child: Container(
          width: 960,
          constraints: const BoxConstraints(maxHeight: 760),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Bar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                decoration: BoxDecoration(
                  color: bgHeader,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(16),
                  ),
                  border: Border(bottom: BorderSide(color: borderColor)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4F46E5).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.history_rounded,
                          color: Color(0xFF4F46E5), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PosLocalization.tr('Recent POS Transactions'),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            PosLocalization.tr(
                                'Review recent customer sales, reprint 80mm/58mm/A4 invoices, or initiate returns.'),
                            style:
                                TextStyle(fontSize: 12, color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4F46E5),
                        side: const BorderSide(color: Color(0xFF4F46E5)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                      icon: const Icon(Icons.summarize_outlined, size: 16),
                      label: Text(
                        PosLocalization.tr('My Daily Sales',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) =>
                              MyDailySalesDialog(settings: widget.settings),
                        );
                      },
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      tooltip: PosLocalization.tr('Reload Transactions'),
                      onPressed: _loadRecentSales,
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      tooltip: '${PosLocalization.tr('Close')} (ESC)',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // Status Tabs (All / Final / Drafts / Quotations)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  border: Border(bottom: BorderSide(color: borderColor)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildStatusChip('all', 'All (${_allSales.length})'),
                      const SizedBox(width: 8),
                      _buildStatusChip('final',
                          'Final Sales (${_allSales.where((s) => s.saleStatus == 'final').length})'),
                      const SizedBox(width: 8),
                      _buildStatusChip('draft',
                          'Drafts (${_allSales.where((s) => s.saleStatus == 'draft').length})',
                          color: const Color(0xFF0284C7)),
                      const SizedBox(width: 8),
                      _buildStatusChip('quotation',
                          'Quotations (${_allSales.where((s) => s.saleStatus == 'quotation').length})',
                          color: const Color(0xFF8B5CF6)),
                    ],
                  ),
                ),
              ),

              // Filter & Search Toolbar
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                decoration: BoxDecoration(
                  color: cardBg,
                  border: Border(bottom: BorderSide(color: borderColor)),
                ),
                child: Row(
                  children: [
                    // Search Field
                    Expanded(
                      flex: 4,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (val) => _applyFilter(),
                        style: TextStyle(fontSize: 13, color: textPrimary),
                        decoration: InputDecoration(
                          hintText: PosLocalization.tr(
                              'Search by Invoice No (e.g. INV-1001) or Customer Name...'),
                          hintStyle:
                              TextStyle(fontSize: 13, color: textSecondary),
                          prefixIcon: const Icon(Icons.search, size: 18),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Method Filter Chips
                    Wrap(
                      spacing: 6,
                      children: [
                        _buildFilterChip('all', 'All Methods'),
                        _buildFilterChip('cash', 'Cash'),
                        _buildFilterChip('card', 'Card'),
                        _buildFilterChip('credit', 'Khata / Due'),
                        _buildFilterChip('split', 'Split Pay'),
                      ],
                    ),
                  ],
                ),
              ),

              // Transactions Table
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _filteredSales.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.receipt_long_outlined,
                                    size: 48,
                                    color:
                                        textSecondary.withValues(alpha: 0.5)),
                                const SizedBox(height: 12),
                                Text(
                                  PosLocalization.tr('No transactions found'),
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: textPrimary),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  PosLocalization.tr(
                                      'Completed sales made in the POS terminal will appear here.'),
                                  style: TextStyle(
                                      fontSize: 12, color: textSecondary),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            itemCount: _filteredSales.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: borderColor),
                            itemBuilder: (context, index) {
                              final sale = _filteredSales[index];
                              final isDue = sale.dueAmount > 0;

                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 10),
                                child: Row(
                                  children: [
                                    // Invoice Icon & No
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF5B6DF0)
                                            .withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(Icons.receipt_rounded,
                                          color: Color(0xFF5B6DF0), size: 20),
                                    ),
                                    const SizedBox(width: 14),

                                    // Invoice & Date
                                    Expanded(
                                      flex: 3,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                sale.invoiceNo,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13,
                                                  color: textPrimary,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              InkWell(
                                                onTap: () {
                                                  Clipboard.setData(
                                                      ClipboardData(
                                                          text:
                                                              sale.invoiceNo));
                                                  AppToast.of(context)
                                                      .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                          PosLocalization.tr(
                                                              'Invoice copied to clipboard')),
                                                      duration: const Duration(
                                                          seconds: 1),
                                                    ),
                                                  );
                                                },
                                                child: Icon(Icons.copy_rounded,
                                                    size: 13,
                                                    color: textSecondary),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            sale.createdAt,
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),

                                    // Customer
                                    Expanded(
                                      flex: 3,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            sale.customerName,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                              color: textPrimary,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 2),
                                          _methodPill(sale.paymentMethod),
                                        ],
                                      ),
                                    ),

                                    // Amount & Payment Status
                                    Expanded(
                                      flex: 3,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            CurrencyFormatter.exact(
                                                (sale.totalAmount).toDouble(),
                                                currency: currency),
                                            style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 14,
                                              color: textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          isDue
                                              ? Text(
                                                  'Due: ${CurrencyFormatter.exact((sale.dueAmount).toDouble(), currency: currency)}',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFFEF4444),
                                                  ),
                                                )
                                              : Text(
                                                  PosLocalization.tr(
                                                      'Fully Paid'),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF10B981),
                                                  ),
                                                ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 20),

                                    // Actions
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (sale.saleStatus != 'final') ...[
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF10B981),
                                              foregroundColor: Colors.white,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                              elevation: 0,
                                            ),
                                            icon: const Icon(
                                                Icons
                                                    .shopping_cart_checkout_rounded,
                                                size: 15),
                                            label: Text(
                                                sale.saleStatus == 'draft'
                                                    ? 'Resume Draft'
                                                    : 'Load Quotation',
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            onPressed: () async {
                                              final db = await DatabaseService
                                                  .initialize();
                                              final fullSale =
                                                  await db.getSaleByInvoiceNo(
                                                      sale.invoiceNo);
                                              if (context.mounted) {
                                                Navigator.pop(
                                                    context, fullSale ?? sale);
                                              }
                                            },
                                          ),
                                          const SizedBox(width: 8),
                                          IconButton(
                                            icon: const Icon(
                                                Icons.delete_outline,
                                                size: 18,
                                                color: Color(0xFFEF4444)),
                                            tooltip: PosLocalization.trParams(
                                              'Delete {status}',
                                              {
                                                'status': PosLocalization.tr(
                                                    sale.saleStatus
                                                        .toUpperCase())
                                              },
                                            ),
                                            onPressed: () async {
                                              final db = await DatabaseService
                                                  .initialize();
                                              await db.deleteSale(sale.id!);
                                              _loadRecentSales();
                                            },
                                          ),
                                        ] else ...[
                                          // Reprint Button
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8),
                                              side: BorderSide(
                                                  color: const Color(0xFF4F46E5)
                                                      .withValues(alpha: 0.5)),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(
                                                Icons.print_outlined,
                                                size: 15,
                                                color: Color(0xFF4F46E5)),
                                            label: Text(
                                              PosLocalization.tr('Reprint'),
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF4F46E5)),
                                            ),
                                            onPressed: () =>
                                                _reprintReceipt(sale),
                                          ),
                                          const SizedBox(width: 8),

                                          // Return Button
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8),
                                              side: BorderSide(
                                                  color: const Color(0xFFF59E0B)
                                                      .withValues(alpha: 0.5)),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(
                                                Icons.keyboard_return_rounded,
                                                size: 15,
                                                color: Color(0xFFD97706)),
                                            label: Text(
                                              PosLocalization.tr('Refund'),
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFFD97706)),
                                            ),
                                            onPressed: () =>
                                                _initiateReturn(sale),
                                          ),
                                          const SizedBox(width: 8),

                                          // Transfer to Ledger Button
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8),
                                              side: BorderSide(
                                                  color: const Color(0xFF0D9488)
                                                      .withValues(alpha: 0.5)),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                            ),
                                            icon: const Icon(
                                                Icons
                                                    .account_balance_wallet_outlined,
                                                size: 15,
                                                color: Color(0xFF0D9488)),
                                            label: Text(
                                              PosLocalization.tr('To Ledger'),
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF0D9488)),
                                            ),
                                            onPressed: () =>
                                                _transferSaleToLedger(sale),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
              ),

              // Bottom Stats Summary
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                decoration: BoxDecoration(
                  color: bgHeader,
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                  border: Border(top: BorderSide(color: borderColor)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Showing ${_filteredSales.length} of ${_allSales.length} recorded transactions',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    Row(
                      children: [
                        Text(
                          PosLocalization.tr('Total Filtered Volume: '),
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                        Text(
                          CurrencyFormatter.exact(
                              (_filteredSales.fold(
                                      0.0, (sum, s) => sum + s.totalAmount))
                                  .toDouble(),
                              currency: currency),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: textPrimary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip(String status, String label,
      {Color color = const Color(0xFF4F46E5)}) {
    final isSelected = _selectedStatus == status;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
      selected: isSelected,
      onSelected: (_) {
        setState(() {
          _selectedStatus = status;
          _applyFilter();
        });
      },
      selectedColor: color,
      labelStyle: TextStyle(color: isSelected ? Colors.white : null),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildFilterChip(String method, String label) {
    final isSelected = _selectedMethod == method;
    return ChoiceChip(
      label: Text(label,
          style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
      selected: isSelected,
      onSelected: (_) {
        setState(() {
          _selectedMethod = method;
          _applyFilter();
        });
      },
      selectedColor: const Color(0xFF4F46E5),
      labelStyle: TextStyle(color: isSelected ? Colors.white : null),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _methodPill(String method) {
    Color bg;
    Color fg;
    String label = method.toUpperCase();

    switch (method.toLowerCase()) {
      case 'cash':
        bg = const Color(0xFF10B981).withValues(alpha: 0.12);
        fg = const Color(0xFF059669);
        break;
      case 'card':
        bg = const Color(0xFF3B82F6).withValues(alpha: 0.12);
        fg = const Color(0xFF2563EB);
        break;
      case 'credit':
        bg = const Color(0xFFF59E0B).withValues(alpha: 0.15);
        fg = const Color(0xFFD97706);
        label = 'KHATA / CREDIT';
        break;
      case 'split':
        bg = const Color(0xFF8B5CF6).withValues(alpha: 0.12);
        fg = const Color(0xFF7C3AED);
        label = 'SPLIT PAY';
        break;
      default:
        bg = Colors.grey.withValues(alpha: 0.12);
        fg = Colors.grey.shade700;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(
        label,
        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: fg),
      ),
    );
  }
}
