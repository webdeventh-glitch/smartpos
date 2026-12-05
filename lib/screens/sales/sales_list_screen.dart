import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../services/messaging_service.dart';
import '../../services/pdf_export_service.dart';
import '../../widgets/data_table_pagination_bar.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../widgets/status_pill.dart';
import '../../widgets/pay_due_dialog.dart';
import '../pos/receipt_dialog.dart';
import '../returns/sales_return_dialog.dart';
import 'sell_details_dialog.dart';
import '../../services/print_service.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';
import '../../widgets/universal_print_preview_dialog.dart';

class SalesListScreen extends StatefulWidget {
  final BusinessSettings settings;
  final VoidCallback? onOpenPos;
  final Function(Sale)? onResumeInPos;

  const SalesListScreen({
    super.key,
    required this.settings,
    this.onOpenPos,
    this.onResumeInPos,
  });

  @override
  State<SalesListScreen> createState() => _SalesListScreenState();
}

class _SalesListScreenState extends State<SalesListScreen> {
  List<Sale> _sales = [];
  Sale? _viewingSale;
  Sale? _returningSale;
  List<BusinessLocation> _locations = [];
  List<Contact> _customers = [];
  Map<int, String> _locationNamesById = {};
  Map<int, String> _customerPhonesById = {};
  Map<int, double> _returnedAmountBySaleId = {};
  int? _selectedLocationId;
  int? _selectedCustomerId;
  String _selectedPaymentStatus = 'All';
  bool _showContactCol = true;
  bool _showLocationCol = true;
  bool _showMethodCol = true;
  bool _showPaidCol = true;
  bool _showDueCol = true;
  bool _filtersOpen = false;
  String _search = '';
  bool _loading = true;
  int _currentPage = 1;
  int _entriesPerPage = 25;
  int _totalFilteredCount = 0;
  String _activeTab = 'final'; // 'final', 'draft', 'quotation'
  String _quotationFilter = 'all'; // 'all', 'pending', 'converted'
  int _finalCount = 0;
  int _draftCount = 0;
  int _quotationCount = 0;
  Timer? _searchDebounce;
  final ScrollController _tableScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _tableScrollController.dispose();
    super.dispose();
  }

  Future<void> _load({bool refreshTabCounts = true}) async {
    final db = await DatabaseService.initialize();
    var paged = await db.getSalesPaged(
      status: _activeTab,
      search: _search,
      conversionFilter: _activeTab == 'quotation' ? _quotationFilter : 'all',
      locationId: _selectedLocationId,
      customerId: _selectedCustomerId,
      paymentStatus: _selectedPaymentStatus,
      page: _currentPage,
      pageSize: _entriesPerPage,
    );
    if (paged.items.isEmpty &&
        paged.totalCount > 0 &&
        _currentPage > paged.totalPages) {
      _currentPage = paged.totalPages;
      paged = await db.getSalesPaged(
        status: _activeTab,
        search: _search,
        conversionFilter: _activeTab == 'quotation' ? _quotationFilter : 'all',
        locationId: _selectedLocationId,
        customerId: _selectedCustomerId,
        paymentStatus: _selectedPaymentStatus,
        page: _currentPage,
        pageSize: _entriesPerPage,
      );
    }

    Map<String, int>? tabCounts;
    if (refreshTabCounts) {
      tabCounts = await db.getSalesTabCounts();
    }
    final locs =
        _locations.isEmpty ? await db.getBusinessLocations() : _locations;
    final custs = _customers.isEmpty
        ? await db.getContacts(type: 'customer')
        : _customers;

    final retMap = <int, double>{};
    final pageSaleIds =
        paged.items.where((s) => s.id != null).map((s) => s.id!).toList();
    if (pageSaleIds.isNotEmpty) {
      try {
        final ph = List.filled(pageSaleIds.length, '?').join(',');
        final retRows = await db.db.rawQuery(
          'SELECT sale_id, COALESCE(SUM(total_amount), 0.0) as ret_total '
          'FROM sale_returns WHERE sale_id IN ($ph) GROUP BY sale_id',
          pageSaleIds,
        );
        for (final r in retRows) {
          final sid = (r['sale_id'] as num?)?.toInt();
          final amt = (r['ret_total'] as num?)?.toDouble() ?? 0.0;
          if (sid != null && amt > 0.001) {
            retMap[sid] = amt;
          }
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _sales = paged.items;
        _returnedAmountBySaleId = retMap;
        _totalFilteredCount = paged.totalCount;
        _locations = locs;
        _customers = custs;
        _locationNamesById = {
          for (final l in locs)
            if (l.id != null) l.id!: l.name,
        };
        _customerPhonesById = {
          for (final c in custs)
            if (c.id != null && c.phone.trim().isNotEmpty) c.id!: c.phone,
        };
        if (tabCounts != null) {
          _finalCount = tabCounts['final'] ?? 0;
          _draftCount = tabCounts['draft'] ?? 0;
          _quotationCount = tabCounts['quotation'] ?? 0;
        }
        _loading = false;
      });
    }
  }

  bool _isEditWindowLocked(Sale s) {
    if (s.saleStatus != 'final') return false;
    final editDays = widget.settings.transactionEditDays;
    if (editDays <= 0) return false;
    final created = DateTime.tryParse(s.createdAt.replaceFirst(' ', 'T'));
    if (created == null) return false;
    return DateTime.now().difference(created).inDays > editDays;
  }

  void _resumeInPos(Sale s) async {
    if (_isEditWindowLocked(s)) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            PosLocalization.trParams(
              'Locked: Transaction edit limit ({days} days) expired for #{invoice}.',
              {
                'days': '${widget.settings.transactionEditDays}',
                'invoice': s.invoiceNo,
              },
              settings: widget.settings,
            ),
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }
    final db = await DatabaseService.initialize();
    final fullSale = await db.getSaleByInvoiceNo(s.invoiceNo);
    if (widget.onResumeInPos != null) {
      widget.onResumeInPos!(fullSale ?? s);
    } else if (widget.onOpenPos != null) {
      widget.onOpenPos!();
    }
  }

  Future<void> _showConvertQuotationDialog(Sale quotation) async {
    final currentUser = AuthService.currentUser;
    if (currentUser != null &&
        !currentUser.hasPermission('quotation.convert')) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Permission denied: Your role cannot convert quotations to invoices.',
              settings: widget.settings)),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (quotation.id == null || quotation.isConvertedQuotation) return;

    String paymentMethod = 'cash';
    final paidCtrl =
        TextEditingController(text: quotation.totalAmount.toStringAsFixed(2));
    final noteCtrl = TextEditingController(
        text: 'Converted from Quotation #${quotation.invoiceNo}');
    final cur = widget.settings.currencySymbol;
    bool isConverting = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              const Icon(Icons.receipt_long_rounded, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  PosLocalization.trParams(
                    'Convert Quotation #{invoice} to Invoice',
                    {'invoice': quotation.invoiceNo},
                    settings: widget.settings,
                  ),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  PosLocalization.trParams(
                    'Customer: {customer} • Total: {total}',
                    {
                      'customer': quotation.customerName,
                      'total': CurrencyFormatter.exact(
                          (quotation.totalAmount).toDouble(),
                          currency: cur),
                    },
                    settings: widget.settings,
                  ),
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                SmartMenuDropdown<String>(
                  value: paymentMethod,
                  items: const ['cash', 'card', 'bank_transfer', 'credit'],
                  decoration: InputDecoration(
                      labelText: PosLocalization.tr('Payment Method',
                          settings: widget.settings),
                      isDense: true),
                  labelBuilder: (val) => switch (val) {
                    'card' => PosLocalization.tr('Card / POS Machine',
                        settings: widget.settings),
                    'bank_transfer' => PosLocalization.tr('Bank Transfer',
                        settings: widget.settings),
                    'credit' => PosLocalization.tr(
                        'Credit / Customer Khata (Due)',
                        settings: widget.settings),
                    _ => PosLocalization.tr('Cash', settings: widget.settings),
                  },
                  onChanged: (val) {
                    setDlgState(() {
                      paymentMethod = val;
                      if (val == 'credit') {
                        paidCtrl.text = '0.00';
                      } else if ((double.tryParse(paidCtrl.text.trim()) ??
                              0.0) ==
                          0.0) {
                        paidCtrl.text =
                            quotation.totalAmount.toStringAsFixed(2);
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: paidCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: PosLocalization.trParams(
                      'Amount Paid Now ({currency})',
                      {'currency': cur},
                      settings: widget.settings,
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                      labelText: PosLocalization.tr('Invoice Note',
                          settings: widget.settings),
                      isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isConverting ? null : () => Navigator.pop(ctx),
              child:
                  Text(PosLocalization.tr('Cancel', settings: widget.settings)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: Text(isConverting
                  ? PosLocalization.tr('Converting...',
                      settings: widget.settings)
                  : PosLocalization.tr('Confirm & Finalize Invoice',
                      settings: widget.settings)),
              onPressed: isConverting
                  ? null
                  : () async {
                      setDlgState(() => isConverting = true);
                      final messenger = AppToast.of(context);
                      try {
                        final db = await DatabaseService.initialize();
                        final paidAmt =
                            double.tryParse(paidCtrl.text.trim()) ?? 0.0;
                        final invoice = await db.convertQuotationToInvoice(
                          quotationId: quotation.id!,
                          paymentMethod: paymentMethod,
                          paidAmount: paidAmt,
                          note: noteCtrl.text.trim(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _load();
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                PosLocalization.trParams(
                                  'Quotation #{quote} converted to Invoice #{invoice}!',
                                  {
                                    'quote': quotation.invoiceNo,
                                    'invoice': invoice.invoiceNo,
                                  },
                                  settings: widget.settings,
                                ),
                              ),
                              backgroundColor: const Color(0xFF10B981),
                            ),
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlgState(() => isConverting = false);
                        }
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                                content: Text(PosLocalization.trParams(
                                  'Conversion failed: {error}',
                                  {'error': '$e'},
                                  settings: widget.settings,
                                )),
                                backgroundColor: Colors.red),
                          );
                        }
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  void _deleteSaleRecord(Sale s) async {
    final currentUser = AuthService.currentUser;
    if (currentUser != null && !currentUser.hasPermission('sale.delete')) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Access Denied: You do not have permission to delete sales invoices. Contact Super Admin.',
              settings: widget.settings)),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    if (_isEditWindowLocked(s)) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
            PosLocalization.trParams(
              'Locked: Transaction edit limit ({days} days) expired for #{invoice}.',
              {
                'days': '${widget.settings.transactionEditDays}',
                'invoice': s.invoiceNo,
              },
              settings: widget.settings,
            ),
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(PosLocalization.trParams(
          'Delete {status} #{invoice}?',
          {
            'status': PosLocalization.tr(s.saleStatus.toUpperCase(),
                settings: widget.settings),
            'invoice': s.invoiceNo,
          },
          settings: widget.settings,
        )),
        content: Text(PosLocalization.trParams(
          'Are you sure you want to permanently delete this {status}?',
          {
            'status':
                PosLocalization.tr(s.saleStatus, settings: widget.settings),
          },
          settings: widget.settings,
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                  PosLocalization.tr('Cancel', settings: widget.settings))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                Text(PosLocalization.tr('Delete', settings: widget.settings)),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        final db = await DatabaseService.initialize();
        await db.deleteSale(s.id!);
        _load();
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  '${s.saleStatus.toUpperCase()} #${s.invoiceNo} deleted successfully.'),
              backgroundColor: const Color(0xFF10B981),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
                content: Text('$e'), backgroundColor: const Color(0xFFEF4444)),
          );
        }
      }
    }
  }

  Future<void> _showSaleDetailsDialog(Sale s) async {
    if (!mounted) return;
    setState(() => _viewingSale = s);
  }

  Future<void> _printPackingOrDeliverySlip(Sale s,
      {required String title}) async {
    final db = await DatabaseService.initialize();
    final items = await db.getSaleItems(s.id!);
    final rowsHtml = items.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final it = entry.value;
      final qtyStr = it.quantity % 1 == 0
          ? it.quantity.toInt().toString()
          : it.quantity.toStringAsFixed(2);
      final unitStr = (it.unitName != null && it.unitName!.isNotEmpty)
          ? it.unitName!
          : 'Pc';
      return '<tr>'
          '<td style="text-align:center;">$idx</td>'
          '<td><strong>${it.productName}</strong>${it.sku.isNotEmpty ? '<br><small style="color:#64748B;">SKU: ${it.sku}</small>' : ''}</td>'
          '<td style="text-align:center;font-weight:bold;">$qtyStr $unitStr</td>'
          '<td style="text-align:center;">[ &nbsp;&nbsp; ]</td>'
          '</tr>';
    }).join();

    final html = '''
<!DOCTYPE html>
<html>
<head>
<meta charset="UTF-8">
<style>
  body { font-family: 'Segoe UI', Arial, sans-serif; color: #0F172A; margin: 24px; font-size: 13px; }
  .hdr { display: flex; justify-content: space-between; border-bottom: 2px solid #0F172A; padding-bottom: 12px; margin-bottom: 16px; }
  .title { font-size: 20px; font-weight: 800; text-transform: uppercase; letter-spacing: 0.5px; }
  .meta { display: flex; justify-content: space-between; margin-bottom: 16px; background: #F8FAFC; padding: 12px; border-radius: 6px; border: 1px solid #E2E8F0; }
  table { width: 100%; border-collapse: collapse; margin-top: 8px; }
  th { background: #0F766E; color: #fff; padding: 8px; text-align: left; font-size: 12px; }
  td { padding: 8px; border-bottom: 1px solid #E2E8F0; }
  .sig { display: flex; justify-content: space-between; margin-top: 48px; }
  .sig-box { width: 200px; border-top: 1px solid #334155; padding-top: 6px; text-align: center; font-size: 12px; color: #475569; }
</style>
</head>
<body>
  <div class="hdr">
    <div>
      <div class="title">${widget.settings.businessName}</div>
      <div style="color:#475569;margin-top:4px;">${widget.settings.address} • ${widget.settings.phone}</div>
    </div>
    <div style="text-align:right;">
      <div class="title" style="color:#0F766E;">$title</div>
      <div style="margin-top:4px;"><strong>Invoice #:</strong> ${s.invoiceNo}</div>
      <div><strong>Date:</strong> ${s.createdAt}</div>
    </div>
  </div>
  <div class="meta">
    <div>
      <div><strong>Customer:</strong> ${s.customerName}</div>
      <div><strong>Location:</strong> ${_locationNamesById[s.locationId] ?? widget.settings.branchName}</div>
    </div>
    <div style="text-align:right;">
      <div><strong>Total Items:</strong> ${items.length}</div>
      ${s.note.isNotEmpty ? '<div><strong>Note:</strong> ${s.note}</div>' : ''}
    </div>
  </div>
  <table>
    <thead>
      <tr>
        <th style="width:45px;text-align:center;">#</th>
        <th>Product Description</th>
        <th style="width:130px;text-align:center;">Quantity</th>
        <th style="width:90px;text-align:center;">Checked</th>
      </tr>
    </thead>
    <tbody>$rowsHtml</tbody>
  </table>
  <div class="sig">
    <div class="sig-box">Prepared / Dispatched By</div>
    <div class="sig-box">Received By (Signature)</div>
  </div>
</body>
</html>
''';
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (_) => UniversalPrintPreviewDialog(
        title: '$title — ${s.invoiceNo}',
        htmlContent: html,
        defaultPaperSize: 'a4',
        settings: widget.settings,
      ),
    );
  }

  Future<void> _showEditShippingDialog(Sale s) async {
    final noteCtrl = TextEditingController(text: s.note);
    final shipCtrl = TextEditingController(text: s.shipping.toStringAsFixed(2));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
            PosLocalization.trParams(
              'Edit Shipping — {invoice}',
              {'invoice': s.invoiceNo},
              settings: widget.settings,
            ),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: shipCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: PosLocalization.trParams(
                    'Shipping Charges ({currency})',
                    {'currency': widget.settings.currencySymbol},
                    settings: widget.settings,
                  ),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: PosLocalization.tr(
                      'Shipping Address / Delivery Note',
                      settings: widget.settings),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                  PosLocalization.tr('Cancel', settings: widget.settings))),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
                PosLocalization.tr('Save Shipping', settings: widget.settings)),
          ),
        ],
      ),
    );
    if (saved == true && s.id != null) {
      final newShip = (double.tryParse(shipCtrl.text.trim()) ?? s.shipping)
          .clamp(0.0, 1e12);
      final delta = newShip - s.shipping;
      final newTotal = double.parse(
          (s.totalAmount + delta).clamp(0.0, 1e12).toStringAsFixed(2));
      final newDue = double.parse(
          (newTotal - s.paidAmount).clamp(0.0, 1e12).toStringAsFixed(2));
      final db = await DatabaseService.initialize();
      await db.db.update(
        'sales',
        {
          'shipping': newShip,
          'total_amount': newTotal,
          'due_amount': newDue,
          'note': noteCtrl.text.trim(),
        },
        where: 'id = ?',
        whereArgs: [s.id],
      );
      _load();
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(PosLocalization.trParams(
              'Shipping details updated for {invoice}.',
              {'invoice': s.invoiceNo},
              settings: widget.settings,
            )),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    }
  }

  void _printReceipt(Sale s) async {
    final db = await DatabaseService.initialize();
    final items = await db.getSaleItems(s.id!);
    final fullSale = Sale.fromMap(s.toMap(), items: items);

    if (mounted) {
      showDialog(
        context: context,
        builder: (_) => ReceiptDialog(
          sale: fullSale,
          settings: widget.settings,
          tenderedAmount: fullSale.paidAmount,
          changeReturn: 0.0,
        ),
      );
    }
  }

  void _sendWhatsAppBill(Sale s) async {
    final db = await DatabaseService.initialize();
    String customerPhone = '';
    if (s.customerId != null) {
      final contact = await db.getContactById(s.customerId!);
      customerPhone = contact?.phone ?? '';
    }

    final phoneCtrl = TextEditingController(text: customerPhone);
    final saleItems = s.items ?? await db.getSaleItems(s.id!);

    final text = MessagingService.formatSaleReceiptMessage(
      sale: s,
      settings: widget.settings,
      items: saleItems,
    );

    if (customerPhone.isNotEmpty) {
      phoneCtrl.dispose();
      MessagingService.sendWhatsAppDirect(
          to: customerPhone, message: text, recipientName: s.customerName);
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
              content: Text(PosLocalization.trParams(
                'Opening WhatsApp for {name}...',
                {'name': s.customerName},
                settings: widget.settings,
              )),
              backgroundColor: const Color(0xFF25D366)),
        );
      }
      return;
    }

    if (!mounted) {
      phoneCtrl.dispose();
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
            const SizedBox(width: 8),
            Text(PosLocalization.tr('Send WhatsApp Bill Receipt',
                settings: widget.settings)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(PosLocalization.trParams(
              'Enter WhatsApp mobile number for {name}:',
              {'name': s.customerName},
              settings: widget.settings,
            )),
            const SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              autofocus: true,
              decoration: InputDecoration(
                  labelText: PosLocalization.tr(
                      'WhatsApp Number (e.g. 03001234567)',
                      settings: widget.settings),
                  border: const OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                  PosLocalization.tr('Cancel', settings: widget.settings))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white),
            icon: const Icon(Icons.send_rounded, size: 16),
            label: Text(PosLocalization.tr('Send via WhatsApp',
                settings: widget.settings)),
            onPressed: () {
              final p = phoneCtrl.text.trim();
              if (p.isNotEmpty) {
                MessagingService.sendWhatsAppDirect(
                    to: p, message: text, recipientName: s.customerName);
                Navigator.pop(ctx);
                AppToast.of(context).showSnackBar(
                  SnackBar(
                      content: Text(PosLocalization.trParams(
                        'Opening WhatsApp for {name}...',
                        {'name': s.customerName},
                        settings: widget.settings,
                      )),
                      backgroundColor: const Color(0xFF25D366)),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showTransferSaleDialog(Sale s) async {
    final db = await DatabaseService.initialize();
    final allCustomers = await db.getContacts(type: 'customer');
    final selectableCustomers = allCustomers
        .where((c) =>
            !c.isDefaultWalkIn &&
            !c.name.toLowerCase().contains('walk-in') &&
            !c.name.toLowerCase().contains('walk in') &&
            !c.name.toLowerCase().contains('walkin'))
        .toList();

    if (!mounted) return;
    if (selectableCustomers.isEmpty) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'No registered khata customers found. Please add a customer first in Contacts > Customers.',
              settings: widget.settings)),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      return;
    }

    Contact? selectedCustomer = selectableCustomers.first;
    String searchQuery = '';
    final searchCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final filtered = selectableCustomers.where((c) {
              final q = searchQuery.toLowerCase();
              return c.name.toLowerCase().contains(q) ||
                  (c.phone.isNotEmpty && c.phone.contains(q));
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
                    child: const Icon(Icons.swap_horiz_rounded,
                        color: Color(0xFF0D9488), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            PosLocalization.tr('Transfer Bill to Khata Ledger',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        Text(
                          PosLocalization.tr(
                              'Assign this walk-in bill & payments to a customer ledger',
                              settings: widget.settings),
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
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
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    PosLocalization.trParams(
                                      'Invoice #{invoice}',
                                      {'invoice': s.invoiceNo},
                                      settings: widget.settings,
                                    ),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13)),
                                Text(
                                    PosLocalization.trParams(
                                      'Current on Bill: {name}',
                                      {'name': s.customerName},
                                      settings: widget.settings,
                                    ),
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.grey)),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                  PosLocalization.trParams(
                                    'Total: {amount}',
                                    {
                                      'amount': CurrencyFormatter.exact(
                                          (s.totalAmount).toDouble(),
                                          currency: currency)
                                    },
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13)),
                              if (s.dueAmount > 0)
                                Text(
                                    PosLocalization.trParams(
                                      'Due: {amount}',
                                      {
                                        'amount': CurrencyFormatter.exact(
                                            (s.dueAmount).toDouble(),
                                            currency: currency)
                                      },
                                      settings: widget.settings,
                                    ),
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFEF4444)))
                              else
                                Text(
                                    PosLocalization.tr('Paid in Full',
                                        settings: widget.settings),
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF059669))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: searchCtrl,
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr(
                            'Search customer name or phone...',
                            settings: widget.settings),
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
                    Text(
                        PosLocalization.tr('Select Target Customer:',
                            settings: widget.settings),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey)),
                    const SizedBox(height: 6),
                    Container(
                      height: 180,
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                  PosLocalization.tr(
                                      'No customers found matching search.',
                                      settings: widget.settings),
                                  style: const TextStyle(
                                      color: Colors.grey, fontSize: 12)))
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (c, idx) {
                                final cust = filtered[idx];
                                final isSel = selectedCustomer?.id == cust.id;
                                return ListTile(
                                  dense: true,
                                  selected: isSel,
                                  selectedTileColor: const Color(0xFF0D9488)
                                      .withValues(alpha: 0.12),
                                  leading: CircleAvatar(
                                    radius: 14,
                                    backgroundColor: isSel
                                        ? const Color(0xFF0D9488)
                                        : Colors.grey.shade400,
                                    child: Text(
                                      cust.name.isNotEmpty
                                          ? cust.name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  title: Text(cust.name,
                                      style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: isSel
                                              ? FontWeight.bold
                                              : FontWeight.normal)),
                                  subtitle: Text(
                                    'Phone: ${cust.phone.isNotEmpty ? cust.phone : 'N/A'} • Khata: ${CurrencyFormatter.exact((cust.balance).toDouble(), currency: currency)}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: isSel
                                      ? const Icon(Icons.check_circle_rounded,
                                          color: Color(0xFF0D9488), size: 18)
                                      : null,
                                  onTap: () {
                                    setDialogState(
                                        () => selectedCustomer = cust);
                                  },
                                );
                              },
                            ),
                    ),
                    if (s.dueAmount > 0) ...[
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
                                'Note: Outstanding balance of ${CurrencyFormatter.exact((s.dueAmount).toDouble(), currency: currency)} will be added to ${selectedCustomer?.name}\'s ledger balance.',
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
                  child: Text(
                      PosLocalization.tr('Cancel', settings: widget.settings)),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: Text(PosLocalization.tr('Confirm Transfer',
                      settings: widget.settings)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: selectedCustomer == null
                      ? null
                      : () => Navigator.pop(dialogCtx, true),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == true && selectedCustomer != null && s.id != null) {
      await db.transferSaleToCustomer(
        saleId: s.id!,
        contact: selectedCustomer!,
      );
      if (mounted) {
        AppToast.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Successfully transferred invoice #${s.invoiceNo} to ${selectedCustomer!.name}\'s Khata ledger!'),
            backgroundColor: const Color(0xFF0D9488),
          ),
        );
        _load();
      }
    }
  }

  void _printQuotation(Sale s) async {
    final db = await DatabaseService.initialize();
    final items = await db.getSaleItems(s.id!);
    final fullSale = Sale.fromMap(s.toMap(), items: items);
    final layout = await db.getDefaultInvoiceLayout();
    final prodImages = await db.getProductImagePathsByIds(
      items.map((i) => i.productId).whereType<int>(),
    );
    final html = PrintService.generateQuotationHtml(
      settings: widget.settings,
      sale: fullSale,
      paperSize: widget.settings.receiptPaperSize,
    );
    if (mounted) {
      showDialog(
        context: context,
        builder: (_) => UniversalPrintPreviewDialog(
          title: 'Quotation / Commercial Estimate - ${s.invoiceNo}',
          htmlContent: html,
          defaultPaperSize: 'a4',
          settings: widget.settings,
          pdfGenerator: (paper) => PdfExportService.generateSalePdf(
            sale: fullSale,
            settings: widget.settings,
            layout: layout,
            paperSizeOverride: paper,
            productImagePathsById: prodImages,
          ),
        ),
      );
    }
  }

  Future<void> _exportSalePdf(Sale s, {bool email = false}) async {
    final messenger = AppToast.of(context);
    final db = await DatabaseService.initialize();
    final items = await db.getSaleItems(s.id!);
    final fullSale = Sale.fromMap(s.toMap(), items: items);
    final layout = await db.getDefaultInvoiceLayout();
    final prodImages = await db.getProductImagePathsByIds(
      items.map((i) => i.productId).whereType<int>(),
    );
    final bytes = await PdfExportService.generateSalePdf(
      sale: fullSale,
      settings: widget.settings,
      layout: layout,
      paperSizeOverride: 'a4',
      productImagePathsById: prodImages,
    );
    final prefix = s.isQuotation ? 'Quotation' : 'Invoice';
    if (email) {
      String recipientEmail = '';
      if (s.customerId != null) {
        final cust = await db.getContactById(s.customerId!);
        recipientEmail = cust?.email ?? '';
      }
      final saved = await PdfExportService.emailPdfInvoice(
        bytes: bytes,
        baseName: '${prefix}_${s.invoiceNo}',
        recipientEmail: recipientEmail,
        subject: '${widget.settings.businessName} - $prefix #${s.invoiceNo}',
        body:
            'Dear ${s.customerName},\n\nPlease find attached your $prefix #${s.invoiceNo} for ${CurrencyFormatter.exact((s.totalAmount).toDouble(), currency: widget.settings.currencySymbol)}.\n\nRegards,\n${widget.settings.businessName}',
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text('Email draft launched! PDF saved: ${saved.path}'),
          backgroundColor: const Color(0xFF0284C7),
        ),
      );
    } else {
      final saved =
          await PdfExportService.savePdfFile(bytes, '${prefix}_${s.invoiceNo}');
      await PdfExportService.openPdfFile(saved);
      messenger.showSnackBar(
        SnackBar(
          content: Text('$prefix PDF saved & opened: ${saved.path}'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
  }

  Future<List<Sale>> _fetchAllFilteredSalesForExport() async {
    final db = await DatabaseService.initialize();
    final paged = await db.getSalesPaged(
      status: _activeTab,
      search: _search,
      conversionFilter: _activeTab == 'quotation' ? _quotationFilter : 'all',
      locationId: _selectedLocationId,
      customerId: _selectedCustomerId,
      paymentStatus: _selectedPaymentStatus,
      page: 1,
      pageSize: math.max(_totalFilteredCount, 10000),
    );
    return paged.items;
  }

  static String _htmlEsc(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  Future<void> _exportSalesCsv({bool isExcel = false}) async {
    final messenger = AppToast.of(context);
    try {
      final allSales = await _fetchAllFilteredSalesForExport();
      if (allSales.isEmpty) {
        messenger.showSnackBar(const SnackBar(
            content: Text('No sales records to export.'),
            backgroundColor: Colors.orange));
        return;
      }
      String esc(String v) {
        var safe = v;
        if (safe.isNotEmpty &&
            (safe.startsWith('=') ||
                safe.startsWith('+') ||
                safe.startsWith('-') ||
                safe.startsWith('@') ||
                safe.startsWith('\t') ||
                safe.startsWith('\r'))) {
          safe = "'$safe";
        }
        return '"${safe.replaceAll('"', '""')}"';
      }

      final buf = StringBuffer('\uFEFF')
        ..writeln(
            'Date,Invoice No,Customer,Contact Number,Location,Payment Status,Payment Method,Total,Paid,Due');
      for (final s in allSales) {
        final phone = _customerPhonesById[s.customerId] ?? '';
        final loc =
            _locationNamesById[s.locationId] ?? widget.settings.businessName;
        buf.writeln([
          esc(s.createdAt),
          esc(s.invoiceNo),
          esc(s.customerName),
          esc(phone),
          esc(loc),
          esc(s.paymentStatus),
          esc(s.paymentMethod),
          s.totalAmount.toStringAsFixed(2),
          s.paidAmount.toStringAsFixed(2),
          s.dueAmount.toStringAsFixed(2),
        ].join(','));
      }
      final dir = await Directory.systemTemp.createTemp('smartpos_export_');
      final file = File(
          '${dir.path}${Platform.pathSeparator}sales_${_activeTab}_${DateTime.now().millisecondsSinceEpoch}.csv');
      await file.writeAsString(buf.toString(), encoding: utf8, flush: true);
      await PdfExportService.openPdfFile(file);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              '${isExcel ? 'Excel-ready CSV' : 'CSV'} exported (${allSales.length} records): ${file.path}'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('CSV export failed: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _exportSalesListPdf({bool previewPrint = false}) async {
    final messenger = AppToast.of(context);
    final allSales = await _fetchAllFilteredSalesForExport();
    if (allSales.isEmpty) {
      messenger.showSnackBar(const SnackBar(
          content: Text('No sales records to export.'),
          backgroundColor: Colors.orange));
      return;
    }
    final currency = widget.settings.currencySymbol;
    final headers = <String>[
      'Date',
      'Invoice',
      'Customer',
      'Status',
      'Method',
      'Total',
      'Paid',
      'Due'
    ];
    final rows = allSales
        .map((s) => <String>[
              s.createdAt,
              s.invoiceNo,
              s.customerName,
              s.paymentStatus.toUpperCase(),
              s.paymentMethod.toUpperCase(),
              CurrencyFormatter.exact((s.totalAmount).toDouble(),
                  currency: currency),
              CurrencyFormatter.exact((s.paidAmount).toDouble(),
                  currency: currency),
              CurrencyFormatter.exact((s.dueAmount).toDouble(),
                  currency: currency),
            ])
        .toList();
    final totalSum =
        allSales.fold<double>(0.0, (sum, s) => sum + s.totalAmount);
    final dueSum = allSales.fold<double>(0.0, (sum, s) => sum + s.dueAmount);

    if (previewPrint && mounted) {
      final htmlBuf = StringBuffer()
        ..write(
            '<h2>Sales Register (${_htmlEsc(_activeTab.toUpperCase())})</h2>')
        ..write(
            '<table border="1" cellspacing="0" cellpadding="6" width="100%">')
        ..write(
            '<tr>${headers.map((h) => '<th>${_htmlEsc(h)}</th>').join()}</tr>');
      for (final r in rows) {
        htmlBuf.write(
            '<tr>${r.map((c) => '<td>${_htmlEsc(c)}</td>').join()}</tr>');
      }
      htmlBuf.write('</table>');
      showDialog(
        context: context,
        builder: (_) => UniversalPrintPreviewDialog(
          title: 'Sales Register (${_activeTab.toUpperCase()})',
          htmlContent: htmlBuf.toString(),
          defaultPaperSize: 'a4',
          settings: widget.settings,
          pdfGenerator: (_) => PdfExportService.generateReportPdf(
            title: 'Sales List Report (${_activeTab.toUpperCase()})',
            subtitle:
                '${widget.settings.businessName} • ${allSales.length} invoices',
            headers: headers,
            rows: rows,
            settings: widget.settings,
            summaryMetrics: {
              'Invoices': '${allSales.length}',
              'Total Sales': CurrencyFormatter.exact((totalSum).toDouble(),
                  currency: currency),
              'Total Due': CurrencyFormatter.exact((dueSum).toDouble(),
                  currency: currency),
            },
          ),
        ),
      );
      return;
    }

    final bytes = await PdfExportService.generateReportPdf(
      title: 'Sales List Report (${_activeTab.toUpperCase()})',
      subtitle: '${widget.settings.businessName} • ${allSales.length} invoices',
      headers: headers,
      rows: rows,
      settings: widget.settings,
      summaryMetrics: {
        'Invoices': '${allSales.length}',
        'Total Sales':
            CurrencyFormatter.exact((totalSum).toDouble(), currency: currency),
        'Total Due':
            CurrencyFormatter.exact((dueSum).toDouble(), currency: currency),
      },
    );
    final saved =
        await PdfExportService.savePdfFile(bytes, 'Sales_List_$_activeTab');
    await PdfExportService.openPdfFile(saved);
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
            'PDF saved & opened (${allSales.length} records): ${saved.path}'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  void _openColumnVisibilityDialog() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: Text(
              PosLocalization.tr('Column Visibility',
                  settings: widget.settings),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                dense: true,
                title: Text(PosLocalization.tr('Contact Number',
                    settings: widget.settings)),
                value: _showContactCol,
                onChanged: (v) {
                  setDlgState(() => _showContactCol = v ?? true);
                  setState(() {});
                },
              ),
              CheckboxListTile(
                dense: true,
                title: Text(
                    PosLocalization.tr('Location', settings: widget.settings)),
                value: _showLocationCol,
                onChanged: (v) {
                  setDlgState(() => _showLocationCol = v ?? true);
                  setState(() {});
                },
              ),
              CheckboxListTile(
                dense: true,
                title: Text(PosLocalization.tr('Payment Method',
                    settings: widget.settings)),
                value: _showMethodCol,
                onChanged: (v) {
                  setDlgState(() => _showMethodCol = v ?? true);
                  setState(() {});
                },
              ),
              CheckboxListTile(
                dense: true,
                title: Text(PosLocalization.tr('Total Paid',
                    settings: widget.settings)),
                value: _showPaidCol,
                onChanged: (v) {
                  setDlgState(() => _showPaidCol = v ?? true);
                  setState(() {});
                },
              ),
              CheckboxListTile(
                dense: true,
                title: Text(
                    PosLocalization.tr('Sell Due', settings: widget.settings)),
                value: _showDueCol,
                onChanged: (v) {
                  setDlgState(() => _showDueCol = v ?? true);
                  setState(() {});
                },
              ),
            ],
          ),
          actions: [
            ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                    PosLocalization.tr('Done', settings: widget.settings))),
          ],
        ),
      ),
    );
  }

  Widget _exportBtn(
      String label, IconData icon, bool isDark, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          side: BorderSide(
              color:
                  isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          foregroundColor: isDark ? Colors.white : const Color(0xFF334155),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        icon: Icon(icon,
            size: 14,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        label: Text(PosLocalization.tr(label, settings: widget.settings),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        onPressed: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_returningSale != null) {
      final retSale = _returningSale!;
      return SalesReturnDialog(
        settings: widget.settings,
        initialSale: retSale,
        locationId: retSale.locationId,
        asPage: true,
        onClose: () => setState(() => _returningSale = null),
        onReturnSuccess: () {
          setState(() => _returningSale = null);
          _load();
        },
      );
    }
    if (_viewingSale != null) {
      final sale = _viewingSale!;
      return SellDetailsDialog(
        sale: sale,
        settings: widget.settings,
        asPage: true,
        onClose: () {
          setState(() => _viewingSale = null);
          _load();
        },
        onPrintReceipt: () => _printReceipt(sale),
        onTransferToKhata: () {
          setState(() => _viewingSale = null);
          _showTransferSaleDialog(sale);
        },
      );
    }

    final currency = widget.settings.currencySymbol;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Title: POS (Matching Screenshot 3)
            Text(
              PosLocalization.tr('POS', settings: widget.settings),
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 16),

            // Collapsible Filters Panel (Screenshot 3)
            Material(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                initiallyExpanded: _filtersOpen,
                onExpansionChanged: (val) => setState(() => _filtersOpen = val),
                leading: const Icon(Icons.filter_alt_outlined,
                    color: Color(0xFF004EEB), size: 20),
                title: Text(
                  PosLocalization.tr('Filters', settings: widget.settings),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: SearchableDropdownField<BusinessLocation>(
                            label: PosLocalization.tr('Business Location',
                                settings: widget.settings),
                            selectedItem: _selectedLocationId == null
                                ? null
                                : _locations
                                    .where((l) => l.id == _selectedLocationId)
                                    .firstOrNull,
                            items: _locations,
                            labelBuilder: (loc) => loc.name,
                            placeholder: PosLocalization.tr('All Locations',
                                settings: widget.settings),
                            searchHint: PosLocalization.tr('Search location...',
                                settings: widget.settings),
                            prefixIcon: Icons.location_on_outlined,
                            height: 40,
                            allowClear: true,
                            clearLabel: PosLocalization.tr('All Locations',
                                settings: widget.settings),
                            onChanged: (val) {
                              setState(() {
                                _selectedLocationId = val?.id;
                                _currentPage = 1;
                              });
                              _load(refreshTabCounts: false);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SearchableDropdownField<Contact>(
                            label: PosLocalization.tr('Customer',
                                settings: widget.settings),
                            selectedItem: _selectedCustomerId == null
                                ? null
                                : _customers
                                    .where((c) => c.id == _selectedCustomerId)
                                    .firstOrNull,
                            items: _customers,
                            labelBuilder: (cust) => cust.name,
                            subtitleBuilder: (cust) =>
                                cust.phone.isNotEmpty ? cust.phone : null,
                            filter: (cust, q) =>
                                cust.name.toLowerCase().contains(q) ||
                                cust.phone.toLowerCase().contains(q),
                            placeholder: PosLocalization.tr('All Customers',
                                settings: widget.settings),
                            searchHint: PosLocalization.tr('Search customer...',
                                settings: widget.settings),
                            prefixIcon: Icons.person_outline_rounded,
                            height: 40,
                            allowClear: true,
                            clearLabel: PosLocalization.tr('All Customers',
                                settings: widget.settings),
                            onChanged: (val) {
                              setState(() {
                                _selectedCustomerId = val?.id;
                                _currentPage = 1;
                              });
                              _load(refreshTabCounts: false);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SmartMenuDropdown<String>(
                            value: _selectedPaymentStatus,
                            items: const ['All', 'Paid', 'Due', 'Partial'],
                            decoration: InputDecoration(
                                labelText: PosLocalization.tr('Payment Status',
                                    settings: widget.settings),
                                isDense: true),
                            labelBuilder: (val) => val == 'All'
                                ? PosLocalization.tr('All Payment Statuses',
                                    settings: widget.settings)
                                : PosLocalization.tr(val,
                                    settings: widget.settings),
                            onChanged: (val) {
                              setState(() {
                                _selectedPaymentStatus = val;
                                _currentPage = 1;
                              });
                              _load(refreshTabCounts: false);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Main Card: List POS (Screenshot 3)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(10),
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
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Row: List POS title + [+ Add] button
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        PosLocalization.tr('List POS',
                            settings: widget.settings),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 11),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          elevation: 1,
                        ),
                        icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                        label: Text(
                            PosLocalization.tr('POS Terminal',
                                settings: widget.settings),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13)),
                        onPressed: widget.onOpenPos,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Segmented Tabs: All Final Sales / Drafts / Quotations
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _tabButton('final', 'All Final Sales', _finalCount,
                              Icons.receipt_long_rounded, isDark),
                          const SizedBox(width: 4),
                          _tabButton('draft', 'Drafts', _draftCount,
                              Icons.edit_note_rounded, isDark),
                          const SizedBox(width: 4),
                          _tabButton(
                              'quotation',
                              'Quotations / Estimates',
                              _quotationCount,
                              Icons.assignment_outlined,
                              isDark),
                        ],
                      ),
                    ),
                  ),
                  if (_activeTab == 'quotation')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            PosLocalization.tr('Conversion Status:',
                                settings: widget.settings),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                          ChoiceChip(
                            label: Text(
                                PosLocalization.tr('All Quotations',
                                    settings: widget.settings),
                                style: const TextStyle(fontSize: 11.5)),
                            selected: _quotationFilter == 'all',
                            onSelected: (_) {
                              setState(() {
                                _quotationFilter = 'all';
                                _currentPage = 1;
                              });
                              _load(refreshTabCounts: false);
                            },
                          ),
                          ChoiceChip(
                            label: Text(
                                PosLocalization.tr('Pending Conversion',
                                    settings: widget.settings),
                                style: const TextStyle(fontSize: 11.5)),
                            selected: _quotationFilter == 'pending',
                            onSelected: (_) {
                              setState(() {
                                _quotationFilter = 'pending';
                                _currentPage = 1;
                              });
                              _load(refreshTabCounts: false);
                            },
                          ),
                          ChoiceChip(
                            label: Text(
                                PosLocalization.tr('Converted to Invoice',
                                    settings: widget.settings),
                                style: const TextStyle(fontSize: 11.5)),
                            selected: _quotationFilter == 'converted',
                            onSelected: (_) {
                              setState(() {
                                _quotationFilter = 'converted';
                                _currentPage = 1;
                              });
                              _load(refreshTabCounts: false);
                            },
                          ),
                        ],
                      ),
                    ),

                  // Actions and Export Buttons Toolbar (Adaptive)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final showDropdown = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                              '${PosLocalization.tr('Show', settings: widget.settings)} ',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B))),
                          Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : Colors.white,
                              border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1)),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: SmartMenuDropdown<int>(
                              value: _entriesPerPage,
                              items: const [10, 25, 50],
                              compact: true,
                              isExpanded: false,
                              menuMinWidth: 90,
                              textStyle: const TextStyle(fontSize: 12),
                              labelBuilder: (v) => '$v',
                              onChanged: (val) {
                                setState(() {
                                  _entriesPerPage = val;
                                  _currentPage = 1;
                                });
                                _load(refreshTabCounts: false);
                              },
                            ),
                          ),
                          Text(
                              ' ${PosLocalization.tr('entries', settings: widget.settings)}',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B))),
                        ],
                      );

                      final exportButtons = Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          showDropdown,
                          const SizedBox(width: 8),
                          _exportBtn('Export CSV', Icons.table_chart_outlined,
                              isDark, () => _exportSalesCsv()),
                          _exportBtn('Export Excel', Icons.description_outlined,
                              isDark, () => _exportSalesCsv(isExcel: true)),
                          _exportBtn('Print', Icons.print_outlined, isDark,
                              () => _exportSalesListPdf(previewPrint: true)),
                          _exportBtn(
                              'Column visibility',
                              Icons.view_column_outlined,
                              isDark,
                              _openColumnVisibilityDialog),
                          _exportBtn(
                              'Export PDF',
                              Icons.picture_as_pdf_outlined,
                              isDark,
                              () => _exportSalesListPdf()),
                        ],
                      );

                      final searchBox = Container(
                        width:
                            constraints.maxWidth < 600 ? double.infinity : 220,
                        height: 36,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1)),
                        ),
                        child: TextField(
                          style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A)),
                          onChanged: (val) {
                            _search = val;
                            _currentPage = 1;
                            _searchDebounce?.cancel();
                            if (Platform.environment
                                .containsKey('FLUTTER_TEST')) {
                              _load(refreshTabCounts: false);
                            } else {
                              _searchDebounce = Timer(
                                const Duration(milliseconds: 220),
                                () => _load(refreshTabCounts: false),
                              );
                            }
                          },
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'Search sales, invoices, customers...',
                                settings: widget.settings),
                            prefixIcon: const Icon(Icons.search,
                                size: 16, color: Color(0xFF94A3B8)),
                            hintStyle: const TextStyle(
                                fontSize: 12, color: Color(0xFF94A3B8)),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      );

                      if (constraints.maxWidth < 980) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            exportButtons,
                            const SizedBox(height: 12),
                            searchBox,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: exportButtons),
                          const SizedBox(width: 16),
                          searchBox,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // Data Table with Explicit Scrollbar and Compact Spacing
                  _loading
                      ? const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator()))
                      : _sales.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(40),
                              child: Center(
                                  child: Text(
                                      PosLocalization.tr('No POS records found',
                                          settings: widget.settings),
                                      style:
                                          const TextStyle(color: Colors.grey))),
                            )
                          : LayoutBuilder(
                              builder: (context, constraints) {
                                final double tableWidth =
                                    math.max(constraints.maxWidth, 1150.0);
                                return Scrollbar(
                                  controller: _tableScrollController,
                                  thumbVisibility: true,
                                  trackVisibility: true,
                                  interactive: true,
                                  thickness: 9,
                                  radius: const Radius.circular(5),
                                  child: SingleChildScrollView(
                                    controller: _tableScrollController,
                                    scrollDirection: Axis.horizontal,
                                    physics:
                                        const AlwaysScrollableScrollPhysics(),
                                    child: SizedBox(
                                      width: tableWidth,
                                      child: Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 12),
                                        child: Table(
                                          columnWidths: () {
                                            final colWidths =
                                                <int, TableColumnWidth>{
                                              0: const FlexColumnWidth(
                                                  1.5), // Date
                                              1: const FlexColumnWidth(
                                                  1.2), // Invoice No.
                                              2: const FlexColumnWidth(
                                                  1.8), // Customer name
                                            };
                                            int cIdx = 3;
                                            if (_showContactCol) {
                                              colWidths[cIdx++] =
                                                  const FlexColumnWidth(1.3);
                                            }
                                            if (_showLocationCol) {
                                              colWidths[cIdx++] =
                                                  const FlexColumnWidth(1.6);
                                            }
                                            colWidths[cIdx++] =
                                                const FlexColumnWidth(
                                                    1.2); // Payment Status
                                            if (_showMethodCol) {
                                              colWidths[cIdx++] =
                                                  const FlexColumnWidth(1.1);
                                            }
                                            colWidths[cIdx++] =
                                                const FlexColumnWidth(
                                                    1.3); // Total amount
                                            if (_showPaidCol) {
                                              colWidths[cIdx++] =
                                                  const FlexColumnWidth(1.3);
                                            }
                                            if (_showDueCol) {
                                              colWidths[cIdx++] =
                                                  const FlexColumnWidth(1.1);
                                            }
                                            colWidths[cIdx++] =
                                                const FlexColumnWidth(
                                                    1.5); // Actions
                                            return colWidths;
                                          }(),
                                          defaultVerticalAlignment:
                                              TableCellVerticalAlignment.middle,
                                          children: [
                                            TableRow(
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? const Color(0xFF0F172A)
                                                    : const Color(0xFFF8FAFC),
                                                border: Border(
                                                    bottom: BorderSide(
                                                        color: isDark
                                                            ? const Color(
                                                                0xFF334155)
                                                            : const Color(
                                                                0xFFE2E8F0),
                                                        width: 1.2)),
                                              ),
                                              children: [
                                                _th('Date ⇅', isDark),
                                                _th('Invoice No. ⇅', isDark),
                                                _th('Customer name ⇅', isDark),
                                                if (_showContactCol)
                                                  _th('Contact Number ⇅',
                                                      isDark),
                                                if (_showLocationCol)
                                                  _th('Location ⇅', isDark),
                                                _th('Payment Status ⇅', isDark),
                                                if (_showMethodCol)
                                                  _th('Payment Method', isDark),
                                                _th('Total amount ⇅', isDark),
                                                if (_showPaidCol)
                                                  _th('Total paid ⇅', isDark),
                                                if (_showDueCol)
                                                  _th('Sell Due', isDark),
                                                _th('Actions', isDark),
                                              ],
                                            ),
                                            ..._sales
                                                .asMap()
                                                .entries
                                                .map((entry) {
                                              final idx = entry.key;
                                              final s = entry.value;
                                              final rowBg = idx.isOdd
                                                  ? (isDark
                                                      ? const Color(0xFF1E293B)
                                                      : Colors.white)
                                                  : (isDark
                                                      ? const Color(0xFF172033)
                                                      : const Color(
                                                          0xFFFBFDFF));

                                              return TableRow(
                                                decoration: BoxDecoration(
                                                  color: rowBg,
                                                  border: Border(
                                                      bottom: BorderSide(
                                                          color: isDark
                                                              ? const Color(
                                                                      0xFF334155)
                                                                  .withValues(
                                                                      alpha:
                                                                          0.6)
                                                              : const Color(
                                                                  0xFFE2E8F0),
                                                          width: 0.8)),
                                                ),
                                                children: [
                                                  _td(Text(
                                                      widget.settings
                                                          .formatStoredDateTime(
                                                              s.createdAt,
                                                              multiline: true),
                                                      style: const TextStyle(
                                                          fontSize: 12))),
                                                  _td(() {
                                                    final retAmt = s.id != null
                                                        ? (_returnedAmountBySaleId[
                                                                s.id!] ??
                                                            0.0)
                                                        : 0.0;
                                                    return Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Wrap(
                                                          spacing: 4,
                                                          runSpacing: 2,
                                                          crossAxisAlignment:
                                                              WrapCrossAlignment
                                                                  .center,
                                                          children: [
                                                            Text(
                                                              s.invoiceNo,
                                                              style:
                                                                  const TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                fontSize: 12,
                                                              ),
                                                            ),
                                                            if (retAmt > 0)
                                                              Tooltip(
                                                                message:
                                                                    PosLocalization
                                                                        .trParams(
                                                                  'Returned: {amount}',
                                                                  {
                                                                    'amount': CurrencyFormatter.exact(
                                                                        retAmt,
                                                                        currency:
                                                                            currency)
                                                                  },
                                                                  settings: widget
                                                                      .settings,
                                                                ),
                                                                child:
                                                                    Container(
                                                                  padding:
                                                                      const EdgeInsets
                                                                          .all(
                                                                          2.5),
                                                                  decoration:
                                                                      const BoxDecoration(
                                                                    color: Color(
                                                                        0xFFEF4444),
                                                                    shape: BoxShape
                                                                        .circle,
                                                                  ),
                                                                  child:
                                                                      const Icon(
                                                                    Icons
                                                                        .undo_rounded,
                                                                    size: 10,
                                                                    color: Colors
                                                                        .white,
                                                                  ),
                                                                ),
                                                              ),
                                                          ],
                                                        ),
                                                        if (retAmt > 0)
                                                          Padding(
                                                            padding:
                                                                const EdgeInsets
                                                                    .only(
                                                                    top: 2),
                                                            child: Text(
                                                              PosLocalization
                                                                  .trParams(
                                                                'Ret: {amount}',
                                                                {
                                                                  'amount': CurrencyFormatter.exact(
                                                                      retAmt,
                                                                      currency:
                                                                          currency)
                                                                },
                                                                settings: widget
                                                                    .settings,
                                                              ),
                                                              style:
                                                                  const TextStyle(
                                                                fontSize: 10,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: Color(
                                                                    0xFFDC2626),
                                                              ),
                                                            ),
                                                          ),
                                                      ],
                                                    );
                                                  }()),
                                                  _td(Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                          s.customerName ==
                                                                  'Walk-in Customer'
                                                              ? PosLocalization.tr(
                                                                  'Walk-in Customer',
                                                                  settings: widget
                                                                      .settings)
                                                              : s.customerName,
                                                          style: const TextStyle(
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600),
                                                          overflow: TextOverflow
                                                              .ellipsis),
                                                      if (s.representativeName
                                                          .trim()
                                                          .isNotEmpty)
                                                        Text(
                                                          PosLocalization
                                                              .trParams(
                                                            'Rep: {name}',
                                                            {
                                                              'name': s
                                                                  .representativeName
                                                                  .trim()
                                                            },
                                                            settings:
                                                                widget.settings,
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 10.5,
                                                            color: Color(
                                                                0xFF0D9488),
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                    ],
                                                  )),
                                                  if (_showContactCol)
                                                    _td(Text(
                                                      _customerPhonesById[
                                                              s.customerId] ??
                                                          '—',
                                                      style: const TextStyle(
                                                          fontSize: 12,
                                                          color: Color(
                                                              0xFF64748B)),
                                                    )),
                                                  if (_showLocationCol)
                                                    _td(Text(
                                                      _locationNamesById[
                                                              s.locationId] ??
                                                          widget.settings
                                                              .businessName,
                                                      style: const TextStyle(
                                                          fontSize: 12),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    )),
                                                  _td(StatusPill(
                                                      status: s.paymentStatus)),
                                                  if (_showMethodCol)
                                                    _td(Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 3),
                                                      decoration: BoxDecoration(
                                                        color: isDark
                                                            ? const Color(
                                                                0xFF0F172A)
                                                            : const Color(
                                                                0xFFF1F5F9),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                        border: Border.all(
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFF334155)
                                                                : const Color(
                                                                    0xFFE2E8F0)),
                                                      ),
                                                      child: Text(
                                                        PosLocalization.tr(
                                                          s.paymentMethod
                                                              .toUpperCase(),
                                                          settings:
                                                              widget.settings,
                                                        ),
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFF94A3B8)
                                                              : const Color(
                                                                  0xFF475569),
                                                        ),
                                                      ),
                                                    )),
                                                  _td(Text(
                                                    CurrencyFormatter.exact(
                                                      s.totalAmount,
                                                      currency: '$currency ',
                                                      settings: widget.settings,
                                                    ),
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 13,
                                                      color: isDark
                                                          ? Colors.white
                                                          : const Color(
                                                              0xFF0F172A),
                                                    ),
                                                  )),
                                                  if (_showPaidCol)
                                                    _td(Text(
                                                      CurrencyFormatter.exact(
                                                        s.paidAmount,
                                                        currency: '$currency ',
                                                        settings:
                                                            widget.settings,
                                                      ),
                                                      style: const TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Color(
                                                              0xFF059669)),
                                                    )),
                                                  if (_showDueCol)
                                                    _td(Text(
                                                      CurrencyFormatter.exact(
                                                        s.dueAmount > 0
                                                            ? s.dueAmount
                                                            : 0.0,
                                                        currency: '$currency ',
                                                        settings:
                                                            widget.settings,
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: s
                                                                    .dueAmount >
                                                                0
                                                            ? FontWeight.bold
                                                            : FontWeight.normal,
                                                        color: s.dueAmount > 0
                                                            ? const Color(
                                                                0xFFEF4444)
                                                            : const Color(
                                                                0xFF94A3B8),
                                                      ),
                                                    )),
                                                  _buildSaleActionsCell(
                                                      s, isDark),
                                                ],
                                              );
                                            }),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                  if (!_loading && _sales.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DataTablePaginationBar(
                      currentPage: _currentPage,
                      pageSize: _entriesPerPage,
                      totalItems: _totalFilteredCount,
                      pageSizeOptions: const [10, 25, 50],
                      onPageChanged: (newPage) {
                        setState(() => _currentPage = newPage);
                        _load(refreshTabCounts: false);
                      },
                      onPageSizeChanged: (newSize) {
                        setState(() {
                          _entriesPerPage = newSize;
                          _currentPage = 1;
                        });
                        _load(refreshTabCounts: false);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _th(String label, bool isDark) {
    final hasSort = label.endsWith(' ⇅');
    final cleanLabel =
        hasSort ? label.substring(0, label.length - 2).trim() : label;
    final translated =
        PosLocalization.tr(cleanLabel, settings: widget.settings);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Text(
        hasSort ? '$translated ⇅' : translated,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: isDark ? Colors.white : const Color(0xFF1E293B),
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _buildSaleActionsCell(Sale s, bool isDark) {
    return _td(
      s.saleStatus != 'final'
          ? Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (s.saleStatus == 'quotation' && s.isConvertedQuotation)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: const Color(0xFF86EFAC)),
                    ),
                    child: Text(
                      PosLocalization.tr('Converted',
                          settings: widget.settings),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF15803D)),
                    ),
                  )
                else ...[
                  if (s.saleStatus == 'quotation')
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.receipt_long_rounded, size: 13),
                      label: Text(
                          PosLocalization.tr('Convert to Invoice',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.bold)),
                      onPressed: () => _showConvertQuotationDialog(s),
                    ),
                  if (AuthService.currentUser?.hasPermission('sale.edit') ??
                      true)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 14),
                      label: Text(
                          PosLocalization.tr('Resume in POS',
                              settings: widget.settings),
                          style: const TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.bold)),
                      onPressed: () => _resumeInPos(s),
                    ),
                ],
                Builder(builder: (context) {
                  final canDel =
                      AuthService.currentUser?.hasPermission('sale.delete') ??
                          false;
                  final canConvert = AuthService.currentUser
                          ?.hasPermission('quotation.convert') ??
                      false;
                  return SmartPopupMenu<String>(
                    tooltip: PosLocalization.tr('Actions'),
                    minWidth: 210,
                    onSelected: (val) {
                      if (val == 'convert') {
                        _showConvertQuotationDialog(s);
                      } else if (val == 'quotation') {
                        _printQuotation(s);
                      } else if (val == 'pdf') {
                        _exportSalePdf(s);
                      } else if (val == 'email') {
                        _exportSalePdf(s, email: true);
                      } else if (val == 'delete') {
                        _deleteSaleRecord(s);
                      } else if (val == 'transfer_ledger') {
                        _showTransferSaleDialog(s);
                      }
                    },
                    items: [
                      if (canConvert &&
                          s.saleStatus == 'quotation' &&
                          !s.isConvertedQuotation)
                        const SmartPopupMenuItem(
                            value: 'convert',
                            icon: Icons.receipt_long_outlined,
                            label: 'Convert to Invoice'),
                      const SmartPopupMenuItem(
                          value: 'quotation',
                          icon: Icons.print_outlined,
                          label: 'Print Quotation / Estimate'),
                      const SmartPopupMenuItem(
                          value: 'pdf',
                          icon: Icons.picture_as_pdf_outlined,
                          label: 'Export PDF'),
                      const SmartPopupMenuItem(
                          value: 'email',
                          icon: Icons.email_outlined,
                          label: 'Email PDF'),
                      if (canDel)
                        const SmartPopupMenuItem(
                          value: 'transfer_ledger',
                          icon: Icons.swap_horiz_rounded,
                          label: 'Transfer to Khata Ledger',
                          color: Color(0xFF0D9488),
                          fontWeight: FontWeight.bold,
                        ),
                      if (canDel)
                        const SmartPopupMenuItem(
                          value: 'delete',
                          icon: Icons.delete_outline,
                          label: 'Delete',
                          color: Color(0xFFEF4444),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.more_vert, size: 14),
                    ),
                  );
                }),
              ],
            )
          : Builder(builder: (context) {
              final canEdit =
                  AuthService.currentUser?.hasPermission('sale.edit') ?? true;
              final canReturn =
                  AuthService.currentUser?.hasPermission('sale.return') ?? true;
              final canDel =
                  AuthService.currentUser?.hasPermission('sale.delete') ??
                      false;
              return SmartPopupMenu<String>(
                tooltip: PosLocalization.tr('Actions'),
                minWidth: 230,
                onSelected: (val) {
                  if (val == 'view') {
                    _showSaleDetailsDialog(s);
                  } else if (val == 'edit') {
                    if (widget.onResumeInPos != null) {
                      widget.onResumeInPos!(s);
                    }
                  } else if (val == 'sell_return') {
                    setState(() => _returningSale = s);
                  } else if (val == 'edit_shipping') {
                    _showEditShippingDialog(s);
                  } else if (val == 'receipt') {
                    _printReceipt(s);
                  } else if (val == 'packing_slip') {
                    _printPackingOrDeliverySlip(s, title: 'Packing Slip');
                  } else if (val == 'delivery_note') {
                    _printPackingOrDeliverySlip(s, title: 'Delivery Note');
                  } else if (val == 'quotation') {
                    _printQuotation(s);
                  } else if (val == 'pay_due') {
                    showDialog(
                      context: context,
                      builder: (_) => PayDueDialog(
                        settings: widget.settings,
                        type: DuePaymentType.sale,
                        entityId: s.id!,
                        reference: s.invoiceNo,
                        contactName: s.customerName,
                        contactId: s.customerId,
                        totalAmount: s.totalAmount,
                        paidAmount: s.paidAmount,
                        dueAmount: s.dueAmount,
                        onPaymentSuccess: _load,
                      ),
                    );
                  } else if (val == 'whatsapp') {
                    _sendWhatsAppBill(s);
                  } else if (val == 'pdf') {
                    _exportSalePdf(s);
                  } else if (val == 'email') {
                    _exportSalePdf(s, email: true);
                  } else if (val == 'delete') {
                    _deleteSaleRecord(s);
                  } else if (val == 'transfer_ledger') {
                    _showTransferSaleDialog(s);
                  }
                },
                items: [
                  SmartPopupMenuItem(
                      value: 'view',
                      icon: Icons.visibility_outlined,
                      label: PosLocalization.tr('View',
                          settings: widget.settings)),
                  if (canEdit && widget.onResumeInPos != null)
                    SmartPopupMenuItem(
                        value: 'edit',
                        icon: Icons.edit_outlined,
                        label: PosLocalization.tr('Edit',
                            settings: widget.settings)),
                  if (canDel)
                    SmartPopupMenuItem(
                      value: 'delete',
                      icon: Icons.delete_outline,
                      label: PosLocalization.tr('Delete',
                          settings: widget.settings),
                      color: const Color(0xFFEF4444),
                    ),
                  if (canEdit)
                    SmartPopupMenuItem(
                        value: 'edit_shipping',
                        icon: Icons.local_shipping_outlined,
                        label: PosLocalization.tr('Edit Shipping',
                            settings: widget.settings)),
                  SmartPopupMenuItem(
                      value: 'receipt',
                      icon: Icons.print_outlined,
                      label: PosLocalization.tr('Print Invoice',
                          settings: widget.settings)),
                  SmartPopupMenuItem(
                      value: 'packing_slip',
                      icon: Icons.inventory_2_outlined,
                      label: PosLocalization.tr('Packing Slip',
                          settings: widget.settings)),
                  SmartPopupMenuItem(
                      value: 'delivery_note',
                      icon: Icons.assignment_outlined,
                      label: PosLocalization.tr('Delivery Note',
                          settings: widget.settings)),
                  if (s.dueAmount > 0)
                    SmartPopupMenuItem(
                      value: 'pay_due',
                      icon: Icons.payments_outlined,
                      label: PosLocalization.tr('Add / View Payments',
                          settings: widget.settings),
                      color: const Color(0xFF059669),
                      fontWeight: FontWeight.bold,
                    ),
                  if (canReturn)
                    SmartPopupMenuItem(
                      value: 'sell_return',
                      icon: Icons.assignment_return_outlined,
                      label: PosLocalization.tr('Sell Return',
                          settings: widget.settings),
                      color: const Color(0xFFDC2626),
                      fontWeight: FontWeight.bold,
                    ),
                  SmartPopupMenuItem(
                      value: 'pdf',
                      icon: Icons.picture_as_pdf_outlined,
                      label: PosLocalization.tr('Export PDF Invoice',
                          settings: widget.settings)),
                  SmartPopupMenuItem(
                      value: 'email',
                      icon: Icons.email_outlined,
                      label: PosLocalization.tr('Email PDF Invoice',
                          settings: widget.settings)),
                  SmartPopupMenuItem(
                    value: 'whatsapp',
                    icon: Icons.chat_rounded,
                    label: PosLocalization.tr('Send WhatsApp Bill',
                        settings: widget.settings),
                    color: const Color(0xFF25D366),
                    fontWeight: FontWeight.bold,
                  ),
                  SmartPopupMenuItem(
                      value: 'quotation',
                      icon: Icons.description_outlined,
                      label: PosLocalization.tr('Print Quotation / Estimate',
                          settings: widget.settings)),
                  if (canDel)
                    SmartPopupMenuItem(
                      value: 'transfer_ledger',
                      icon: Icons.swap_horiz_rounded,
                      label: PosLocalization.tr('Transfer to Khata Ledger',
                          settings: widget.settings),
                      color: const Color(0xFF0D9488),
                      fontWeight: FontWeight.bold,
                    ),
                ],
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF0F9FF),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.65),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          PosLocalization.tr('Actions'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0284C7),
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.arrow_drop_down_rounded,
                          size: 16,
                          color: Color(0xFF0284C7),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
    );
  }

  Widget _td(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: child,
    );
  }

  Widget _tabButton(
      String tabKey, String title, int count, IconData icon, bool isDark) {
    final isSelected = _activeTab == tabKey;
    return InkWell(
      onTap: () {
        setState(() {
          _activeTab = tabKey;
          _currentPage = 1;
          _loading = true;
        });
        _load(refreshTabCounts: false);
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? const Color(0xFF1E293B) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected
                  ? const Color(0xFF4F46E5)
                  : (isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B)),
            ),
            const SizedBox(width: 8),
            Text(
              PosLocalization.tr(title, settings: widget.settings),
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? (isDark ? Colors.white : const Color(0xFF0F172A))
                    : (isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B)),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF4F46E5).withValues(alpha: 0.15)
                    : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected
                      ? const Color(0xFF4F46E5)
                      : (isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF475569)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
