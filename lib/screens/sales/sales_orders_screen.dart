import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/auth_service.dart';
import '../../services/database_service.dart';
import '../../widgets/data_table_pagination_bar.dart';
import '../../widgets/searchable_select_dialog.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../services/localization_service.dart';
import '../../utils/currency_formatter.dart';
import '../../utils/input_validators.dart';

/// Step 6.1: Sales Orders Management Screen (Ordered -> Partial -> Completed).
class SalesOrdersScreen extends StatefulWidget {
  final BusinessSettings settings;

  const SalesOrdersScreen({super.key, required this.settings});

  @override
  State<SalesOrdersScreen> createState() => _SalesOrdersScreenState();
}

class _SalesOrdersScreenState extends State<SalesOrdersScreen> {
  bool _loading = true;
  String _orderStatusFilter = 'all'; // 'all', 'ordered', 'partial', 'completed'
  String _search = '';
  int _currentPage = 1;
  int _entriesPerPage = 25;
  int _totalCount = 0;

  List<Sale> _orders = [];
  Map<String, dynamic> _summary = {'count': 0, 'totalAmount': 0.0};
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await DatabaseService.initialize();
    final paged = await db.getSalesPaged(
      status: 'sales_order',
      search: _search,
      page: _currentPage,
      pageSize: _entriesPerPage,
    );
    final summary = await db.getPendingSalesOrdersSummary(limit: 5);

    List<Sale> filtered = paged.items;
    if (_orderStatusFilter != 'all') {
      filtered = filtered
          .where((o) =>
              (o.orderStatus.isEmpty ? 'ordered' : o.orderStatus) ==
              _orderStatusFilter)
          .toList();
    }

    if (!mounted) return;
    setState(() {
      _orders = filtered;
      _totalCount =
          _orderStatusFilter == 'all' ? paged.totalCount : filtered.length;
      _summary = summary;
      _loading = false;
    });
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'completed':
        return const Color(0xFF10B981);
      case 'partial':
        return const Color(0xFFF59E0B);
      case 'ordered':
      default:
        return const Color(0xFF4F46E5);
    }
  }

  Future<void> _showCreateOrderDialog() async {
    final db = await DatabaseService.initialize();
    final customers = await db.getContacts(type: 'customer');
    final agents = await db.getCommissionAgents(activeOnly: true);
    final productsResp = await db.getProductsPaged(page: 1, pageSize: 100);
    final products = productsResp.items;
    final nextOrderNo = await db.generateNextSalesOrderNo();
    if (!mounted) return;

    Contact? selectedCustomer = customers.isNotEmpty ? customers.first : null;
    CommissionAgent? selectedAgent;
    final orderNoCtrl = TextEditingController(text: nextOrderNo);
    final noteCtrl = TextEditingController();
    final List<Map<String, dynamic>> draftLines = [];
    Product? pickerProduct = products.isNotEmpty ? products.first : null;
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController(
      text: pickerProduct != null
          ? pickerProduct.sellingPrice.toStringAsFixed(2)
          : '0.00',
    );
    bool saving = false;
    String? errorMsg;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final total = draftLines.fold<double>(
            0.0,
            (s, l) => s + ((l['qty'] as double) * (l['price'] as double)),
          );
          final cur = widget.settings.currencySymbol;

          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.assignment_add, color: Color(0xFF4F46E5)),
                const SizedBox(width: 8),
                Text(PosLocalization.tr('Create New Sales Order'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: orderNoCtrl,
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr('Order Number'),
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: SearchableDropdownField<Contact>(
                            label: PosLocalization.tr('Customer'),
                            selectedItem: selectedCustomer,
                            items: customers,
                            labelBuilder: (c) => c.name,
                            subtitleBuilder: (c) =>
                                c.phone.isNotEmpty ? c.phone : null,
                            filter: (c, q) =>
                                c.name.toLowerCase().contains(q) ||
                                c.phone.toLowerCase().contains(q),
                            placeholder: 'Select Customer...',
                            searchHint: 'Search customer...',
                            prefixIcon: Icons.person_outline_rounded,
                            height: 40,
                            onChanged: (v) =>
                                setDlg(() => selectedCustomer = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SearchableDropdownField<CommissionAgent>(
                      label: PosLocalization.tr('Commission Agent (Optional)'),
                      selectedItem: selectedAgent,
                      items: agents,
                      labelBuilder: (a) =>
                          '${a.name} (${a.commissionPercent.toStringAsFixed(1)}%)',
                      placeholder: PosLocalization.tr('None'),
                      searchHint: 'Search agent...',
                      prefixIcon: Icons.badge_outlined,
                      height: 40,
                      allowClear: true,
                      clearLabel: PosLocalization.tr('None'),
                      onChanged: (v) => setDlg(() => selectedAgent = v),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: SearchableDropdownField<Product>(
                            label: PosLocalization.tr('Select Product'),
                            selectedItem: pickerProduct,
                            items: products,
                            labelBuilder: (p) => '${p.name} (${p.sku})',
                            filter: (p, q) =>
                                p.name.toLowerCase().contains(q) ||
                                p.sku.toLowerCase().contains(q) ||
                                p.barcode.toLowerCase().contains(q),
                            placeholder: 'Search & select product...',
                            searchHint:
                                'Search product by name, SKU, barcode...',
                            prefixIcon: Icons.inventory_2_outlined,
                            height: 40,
                            onChanged: (v) {
                              setDlg(() {
                                pickerProduct = v;
                                if (v != null) {
                                  priceCtrl.text =
                                      v.sellingPrice.toStringAsFixed(2);
                                }
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 75,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr('Qty'),
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 95,
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr('Price'),
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: pickerProduct == null
                              ? null
                              : () {
                                  final q =
                                      InputValidators.parseAmount(qtyCtrl.text);
                                  final p = InputValidators.parseAmount(
                                      priceCtrl.text);
                                  if (q <= 0 ||
                                      !q.isFinite ||
                                      p < 0 ||
                                      !p.isFinite) {
                                    return;
                                  }
                                  setDlg(() {
                                    draftLines.add({
                                      'product': pickerProduct!,
                                      'qty': q,
                                      'price': p,
                                    });
                                    errorMsg = null;
                                  });
                                },
                          child: Text(PosLocalization.tr('Add')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (draftLines.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: Text(
                              PosLocalization.tr(
                                  'Add at least one item to create a sales order.'),
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.grey)),
                        ),
                      )
                    else
                      Container(
                        constraints: const BoxConstraints(maxHeight: 170),
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: draftLines.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final line = draftLines[idx];
                            final prod = line['product'] as Product;
                            final q = line['qty'] as double;
                            final p = line['price'] as double;
                            return ListTile(
                              dense: true,
                              title: Text(prod.name,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                  '${q.toStringAsFixed(2)} x ${CurrencyFormatter.exact((p).toDouble(), currency: cur)} = ${CurrencyFormatter.exact(((q * p)).toDouble(), currency: cur)}',
                                  style: const TextStyle(fontSize: 11)),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    size: 18, color: Colors.red),
                                onPressed: () =>
                                    setDlg(() => draftLines.removeAt(idx)),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr(
                            'Order Note / Delivery Instructions'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'Order Total: ${CurrencyFormatter.exact((total).toDouble(), currency: cur)}',
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF4F46E5)),
                        ),
                      ],
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(errorMsg!,
                          style:
                              const TextStyle(color: Colors.red, fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel')),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.check, size: 16),
                label: Text(saving ? 'Saving...' : 'Save Sales Order'),
                onPressed: saving
                    ? null
                    : () async {
                        if (draftLines.isEmpty) {
                          setDlg(
                              () => errorMsg = 'Please add at least one item.');
                          return;
                        }
                        setDlg(() => saving = true);
                        final cartItems = draftLines.map((l) {
                          final prod = l['product'] as Product;
                          final q = l['qty'] as double;
                          final p = l['price'] as double;
                          return CartItem(
                            product: prod,
                            unitPrice: p,
                            quantity: q,
                          );
                        }).toList();
                        final commAmt = selectedAgent != null
                            ? double.parse(
                                ((total * selectedAgent!.commissionPercent) /
                                        100.0)
                                    .toStringAsFixed(2))
                            : 0.0;
                        final sale = Sale(
                          invoiceNo: orderNoCtrl.text.trim().isEmpty
                              ? nextOrderNo
                              : orderNoCtrl.text.trim(),
                          customerId: selectedCustomer?.id,
                          customerName:
                              selectedCustomer?.name ?? 'Walk-in Customer',
                          subtotal: total,
                          totalAmount: total,
                          paidAmount: 0.0,
                          paymentMethod: 'cash',
                          paymentStatus: 'due',
                          saleStatus: 'sales_order',
                          orderStatus: 'ordered',
                          note: noteCtrl.text.trim(),
                          createdAt: DateTime.now().toIso8601String(),
                          userName: AuthService.currentUser?.name ?? 'Cashier',
                          commissionAgentId: selectedAgent?.id,
                          commissionAgentName: selectedAgent?.name ?? '',
                          commissionPercent:
                              selectedAgent?.commissionPercent ?? 0.0,
                          commissionAmount: commAmt,
                        );
                        await db.createSale(sale: sale, items: cartItems);
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _load();
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showConvertOrderDialog(Sale order) async {
    if (order.id == null) return;
    final db = await DatabaseService.initialize();
    final items = await db.getSaleItems(order.id!);
    if (!mounted) return;

    final pendingItems = items.where((i) => i.remainingQuantity > 0).toList();
    if (pendingItems.isEmpty) {
      AppToast.of(context).showSnackBar(
        SnackBar(
            content: Text(PosLocalization.tr(
                'All items in this sales order are already invoiced.'))),
      );
      return;
    }

    final qtyCtrls = <int, TextEditingController>{
      for (final item in pendingItems)
        item.id!: TextEditingController(
            text: item.remainingQuantity.toStringAsFixed(2)),
    };
    String paymentMethod = 'cash';
    final paidCtrl = TextEditingController();
    final chequeNoCtrl = TextEditingController();
    final bankNameCtrl = TextEditingController();
    final chequeDueCtrl = TextEditingController(
      text: DateFormat('yyyy-MM-dd')
          .format(DateTime.now().add(const Duration(days: 7))),
    );
    final noteCtrl = TextEditingController(
      text: 'Converted from Sales Order #${order.invoiceNo}',
    );
    bool converting = false;

    double computePlannedTotal() {
      double invoiceSubtotal = 0.0;
      double invoiceTax = 0.0;
      final selectedItems = <SaleItem>[];
      for (final item in pendingItems) {
        final q = InputValidators.parseAmount(qtyCtrls[item.id!]!.text);
        final clamped = q.clamp(0.0, item.remainingQuantity);
        if (clamped <= 0) continue;
        selectedItems.add(item);
        final ratio = item.quantity > 0 ? (clamped / item.quantity) : 0.0;
        final lineSub =
            double.parse((item.unitPrice * clamped).toStringAsFixed(2));
        final lineDisc =
            double.parse((item.discount * ratio).toStringAsFixed(2));
        final netLineSub = double.parse((lineSub - lineDisc)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2));
        final lineTax =
            double.parse((item.taxAmount * ratio).toStringAsFixed(2));
        invoiceSubtotal =
            double.parse((invoiceSubtotal + netLineSub).toStringAsFixed(2));
        invoiceTax = double.parse((invoiceTax + lineTax).toStringAsFixed(2));
      }
      if (invoiceSubtotal <= 0) return 0.0;
      final orderNetItemsSum = items.fold<double>(0.0, (sum, it) {
        final net = it.subtotal > 0
            ? it.subtotal
            : ((it.unitPrice * it.quantity) - it.discount)
                .clamp(0.0, double.infinity);
        return sum + net;
      });
      final orderSubtotal =
          orderNetItemsSum > 0 ? orderNetItemsSum : order.subtotal;
      final orderScale = orderSubtotal > 0
          ? (invoiceSubtotal / orderSubtotal).clamp(0.0, 1.0)
          : 1.0;
      final invoiceOrderDiscount =
          double.parse((order.discount * orderScale).toStringAsFixed(2));
      final taxableBase =
          (invoiceSubtotal - invoiceOrderDiscount).clamp(0.0, double.infinity);
      final isTaxInclusiveOrder = selectedItems.isNotEmpty &&
          selectedItems.every((it) => it.taxInclusive);
      if (invoiceTax <= 0.0001) {
        if (order.taxRate > 0) {
          invoiceTax = isTaxInclusiveOrder
              ? double.parse(
                  (taxableBase -
                          (taxableBase / (1.0 + (order.taxRate / 100.0))))
                      .toStringAsFixed(2),
                )
              : double.parse(
                  (taxableBase * (order.taxRate / 100.0)).toStringAsFixed(2),
                );
        } else if (order.taxAmount > 0) {
          invoiceTax =
              double.parse((order.taxAmount * orderScale).toStringAsFixed(2));
        }
      }
      final isFirstConversion =
          order.orderStatus.trim().isEmpty || order.orderStatus == 'ordered';
      final invoiceShipping = isFirstConversion ? order.shipping : 0.0;
      return double.parse(
        (invoiceSubtotal -
                invoiceOrderDiscount +
                (isTaxInclusiveOrder ? 0.0 : invoiceTax) +
                invoiceShipping)
            .clamp(0.0, double.infinity)
            .toStringAsFixed(2),
      );
    }

    paidCtrl.text = computePlannedTotal().toStringAsFixed(2);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final planned = computePlannedTotal();
          final cur = widget.settings.currencySymbol;
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.receipt_long_rounded,
                    color: Color(0xFF10B981)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Convert ${order.invoiceNo} to Invoice',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Customer: ${order.customerName} • Status: ${(order.orderStatus.isEmpty ? 'ordered' : order.orderStatus).toUpperCase()}',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 200),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: pendingItems.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final item = pendingItems[idx];
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(item.displayName,
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600)),
                                      Text(
                                        'Ordered: ${item.quantity.toStringAsFixed(1)} | Fulfilled: ${item.fulfilledQuantity.toStringAsFixed(1)} | Rem: ${item.remainingQuantity.toStringAsFixed(1)}',
                                        style: const TextStyle(
                                            fontSize: 11, color: Colors.grey),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SizedBox(
                                  width: 90,
                                  child: TextField(
                                    controller: qtyCtrls[item.id!],
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: InputDecoration(
                                      labelText:
                                          PosLocalization.tr('Invoice Qty'),
                                      isDense: true,
                                      border: const OutlineInputBorder(),
                                    ),
                                    onChanged: (_) => setDlg(() {
                                      paidCtrl.text = computePlannedTotal()
                                          .toStringAsFixed(2);
                                    }),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: SmartMenuDropdown<String>(
                            value: paymentMethod,
                            items: const [
                              'cash',
                              'card',
                              'bank_transfer',
                              'cheque'
                            ],
                            decoration: InputDecoration(
                              labelText: PosLocalization.tr('Payment Method'),
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                            labelBuilder: (val) =>
                                PosLocalization.tr(switch (val) {
                              'card' => 'Card',
                              'bank_transfer' => 'Bank Transfer',
                              'cheque' => 'Cheque',
                              _ => 'Cash',
                            }),
                            onChanged: (v) => setDlg(() => paymentMethod = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: paidCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters:
                                InputValidators.currencyInputFormatters,
                            decoration: InputDecoration(
                              labelText:
                                  'Paid (${CurrencyFormatter.exact((planned).toDouble(), currency: cur)})',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (paymentMethod == 'cheque') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: chequeNoCtrl,
                              decoration: InputDecoration(
                                labelText: PosLocalization.tr('Cheque No.'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: bankNameCtrl,
                              decoration: InputDecoration(
                                labelText: PosLocalization.tr('Bank Name'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: chequeDueCtrl,
                              decoration: InputDecoration(
                                labelText:
                                    PosLocalization.tr('Due Date (YYYY-MM-DD)'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: PosLocalization.tr('Invoice Note'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: converting ? null : () => Navigator.pop(ctx),
                child: Text(PosLocalization.tr('Cancel')),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white),
                icon: const Icon(Icons.check_circle_outline, size: 16),
                label: Text(converting
                    ? 'Converting...'
                    : 'Create Invoice (${CurrencyFormatter.exact((planned).toDouble(), currency: cur)})'),
                onPressed: converting
                    ? null
                    : () async {
                        setDlg(() => converting = true);
                        final map = <int, double>{};
                        for (final item in pendingItems) {
                          map[item.id!] = InputValidators.parseAmount(
                              qtyCtrls[item.id!]!.text);
                        }
                        final rawPaid = paidCtrl.text.trim();
                        final resolvedPaid = rawPaid.isEmpty
                            ? 0.0
                            : InputValidators.parseAmount(rawPaid);
                        try {
                          final inv = await db.convertSalesOrderToInvoice(
                            orderId: order.id!,
                            fulfillQuantitiesByItemId: map,
                            paymentMethod: paymentMethod,
                            paidAmount: resolvedPaid < 0 ? 0.0 : resolvedPaid,
                            note: noteCtrl.text.trim(),
                            chequeNumber: chequeNoCtrl.text.trim(),
                            bankName: bankNameCtrl.text.trim(),
                            chequeDueDate: chequeDueCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            AppToast.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                    'Generated Invoice ${inv.invoiceNo} from Sales Order ${order.invoiceNo}'),
                                backgroundColor: const Color(0xFF10B981),
                              ),
                            );
                          }
                          await _load();
                        } catch (e) {
                          if (ctx.mounted) setDlg(() => converting = false);
                          if (mounted) {
                            AppToast.of(context).showSnackBar(
                              SnackBar(
                                  content: Text('$e'),
                                  backgroundColor: Colors.red),
                            );
                          }
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cur = widget.settings.currencySymbol;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF1F5F9),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.assignment_turned_in_rounded,
                    color: Color(0xFF4F46E5), size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PosLocalization.tr('Sales Orders'),
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A))),
                      Text(
                        PosLocalization.tr(
                            'Manage advance customer orders (Ordered -> Partial -> Completed) & convert to final invoices'),
                        style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                  ),
                  onPressed: _showCreateOrderDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(PosLocalization.tr('New Sales Order')),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      _kpiCard('Pending Orders', '${_summary['count'] ?? 0}',
                          const Color(0xFF4F46E5), cardBg, borderColor),
                      _kpiCard(
                        'Pending Order Value',
                        CurrencyFormatter.exact(
                            (((_summary['totalAmount'] as num?)?.toDouble() ??
                                    0.0))
                                .toDouble(),
                            currency: cur),
                        const Color(0xFFF59E0B),
                        cardBg,
                        borderColor,
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final st in const [
                        ('all', 'All'),
                        ('ordered', 'Ordered'),
                        ('partial', 'Partial'),
                        ('completed', 'Completed'),
                      ])
                        ChoiceChip(
                          label: Text(PosLocalization.tr(st.$2,
                              settings: widget.settings)),
                          selected: _orderStatusFilter == st.$1,
                          onSelected: (_) {
                            setState(() {
                              _orderStatusFilter = st.$1;
                              _currentPage = 1;
                            });
                            _load();
                          },
                        ),
                      SizedBox(
                        width: 240,
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: PosLocalization.tr(
                                'Search order # or customer...'),
                            prefixIcon: const Icon(Icons.search, size: 18),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            _search = v;
                            _currentPage = 1;
                            _load();
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Material(
                color: cardBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: borderColor),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _orders.isEmpty
                              ? Center(
                                  child: Text(
                                      PosLocalization.tr(
                                          'No sales orders found.'),
                                      style:
                                          const TextStyle(color: Colors.grey)))
                              : ListView.separated(
                                  itemCount: _orders.length,
                                  separatorBuilder: (_, __) =>
                                      Divider(height: 1, color: borderColor),
                                  itemBuilder: (_, idx) {
                                    final order = _orders[idx];
                                    final st = order.orderStatus.isEmpty
                                        ? 'ordered'
                                        : order.orderStatus;
                                    final stColor = _statusColor(st);
                                    return ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor:
                                            stColor.withValues(alpha: 0.14),
                                        child: Icon(Icons.shopping_bag_outlined,
                                            color: stColor, size: 18),
                                      ),
                                      title: Row(
                                        children: [
                                          Text(order.invoiceNo,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13)),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: stColor.withValues(
                                                  alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Text(st.toUpperCase(),
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: stColor)),
                                          ),
                                          if (order.commissionAgentName
                                              .isNotEmpty) ...[
                                            const SizedBox(width: 8),
                                            Text(
                                                PosLocalization.trParams(
                                                    'Agent: {name}', {
                                                  'name':
                                                      order.commissionAgentName
                                                }),
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Colors.grey)),
                                          ],
                                        ],
                                      ),
                                      subtitle: Text(
                                        PosLocalization.trParams(
                                          'Customer: {customer} • Date: {date}',
                                          {
                                            'customer': order.customerName,
                                            'date': order.createdAt.length >= 10
                                                ? order.createdAt
                                                    .substring(0, 10)
                                                : order.createdAt,
                                          },
                                        ),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            CurrencyFormatter.exact(
                                                (order.totalAmount).toDouble(),
                                                currency: cur),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14),
                                          ),
                                          const SizedBox(width: 12),
                                          if (st != 'completed')
                                            ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    const Color(0xFF10B981),
                                                foregroundColor: Colors.white,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 8),
                                              ),
                                              onPressed: () =>
                                                  _showConvertOrderDialog(
                                                      order),
                                              icon: const Icon(
                                                  Icons.receipt_long,
                                                  size: 15),
                                              label: Text(st == 'partial'
                                                  ? PosLocalization.tr(
                                                      'Convert Remaining',
                                                      settings: widget.settings)
                                                  : PosLocalization.tr(
                                                      'Convert to Invoice',
                                                      settings:
                                                          widget.settings)),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                    ),
                    DataTablePaginationBar(
                      totalItems: _totalCount,
                      currentPage: _currentPage,
                      pageSize: _entriesPerPage,
                      onPageChanged: (p) {
                        setState(() => _currentPage = p);
                        _load();
                      },
                      onPageSizeChanged: (r) {
                        setState(() {
                          _entriesPerPage = r;
                          _currentPage = 1;
                        });
                        _load();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpiCard(
      String label, String val, Color color, Color bg, Color border) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(PosLocalization.tr(label, settings: widget.settings),
              style: const TextStyle(
                  fontSize: 11,
                  color: Colors.grey,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(val,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}
