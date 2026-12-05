import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/auth_service.dart';
import '../../widgets/data_table_pagination_bar.dart';
import '../../widgets/status_pill.dart';
import '../../widgets/pay_due_dialog.dart';
import 'add_purchase_screen.dart';
import 'purchase_detail_screen.dart';
import '../products/print_labels_screen.dart';
import '../returns/purchase_return_screen.dart';
import '../../services/localization_service.dart';
import '../../widgets/smart_menu_dropdown.dart';
import '../../utils/currency_formatter.dart';

class PurchasesListScreen extends StatefulWidget {
  final BusinessSettings settings;
  final VoidCallback? onNavigateToAddPurchase;

  const PurchasesListScreen({
    super.key,
    required this.settings,
    this.onNavigateToAddPurchase,
  });

  @override
  State<PurchasesListScreen> createState() => _PurchasesListScreenState();
}

class _PurchasesListScreenState extends State<PurchasesListScreen> {
  List<Purchase> _purchases = [];
  Purchase? _viewingPurchase;
  Purchase? _editingPurchase;
  Purchase? _returningPurchase;
  bool _loading = true;
  String _searchQuery = '';
  String _statusFilter = 'all';
  String _paymentFilter = 'all';
  int _currentPage = 1;
  int _pageSize = 25;
  int _totalFilteredCount = 0;
  int _totalOrdersCount = 0;
  int _receivedCount = 0;
  int _pendingCount = 0;
  int _orderedCount = 0;
  double _totalPurchasesAmount = 0.0;
  double _totalDueAmount = 0.0;
  Timer? _searchDebounce;
  final ScrollController _hScroll = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _hScroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool refreshStats = true}) async {
    final db = await DatabaseService.initialize();
    var paged = await db.getPurchasesPaged(
      status: _statusFilter,
      paymentStatus: _paymentFilter,
      search: _searchQuery,
      purchaseOrdersOnly: false,
      page: _currentPage,
      pageSize: _pageSize,
    );
    if (paged.items.isEmpty &&
        paged.totalCount > 0 &&
        _currentPage > paged.totalPages) {
      _currentPage = paged.totalPages;
      paged = await db.getPurchasesPaged(
        status: _statusFilter,
        paymentStatus: _paymentFilter,
        search: _searchQuery,
        purchaseOrdersOnly: false,
        page: _currentPage,
        pageSize: _pageSize,
      );
    }

    Map<String, num>? stats;
    if (refreshStats) {
      stats = await db.getPurchaseSummaryStats();
    }

    if (mounted) {
      setState(() {
        _purchases = paged.items;
        _totalFilteredCount = paged.totalCount;
        if (stats != null) {
          _totalOrdersCount = stats['totalCount']?.toInt() ?? 0;
          _totalPurchasesAmount = stats['totalAmount']?.toDouble() ?? 0.0;
          _totalDueAmount = stats['totalDue']?.toDouble() ?? 0.0;
          _receivedCount = stats['receivedCount']?.toInt() ?? 0;
          _pendingCount = stats['pendingCount']?.toInt() ?? 0;
          _orderedCount = stats['orderedCount']?.toInt() ?? 0;
        }
        _loading = false;
      });
    }
  }

  void _openAddPurchase() {
    if (widget.onNavigateToAddPurchase != null) {
      widget.onNavigateToAddPurchase!();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AddPurchaseScreen(
            settings: widget.settings,
            onPurchaseSaved: _load,
          ),
        ),
      );
    }
  }

  Future<void> _deletePurchase(Purchase p) async {
    final currentUser = AuthService.currentUser;
    if (currentUser != null && !currentUser.hasPermission('purchase.delete')) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Access Denied: You do not have permission to delete purchase invoices.')),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(PosLocalization.tr('Delete Purchase Invoice?')),
        content: Text(
          'Are you sure you want to delete purchase invoice "${p.refNo}" from ${p.supplierName}?\n\n'
          'This will automatically reverse the added stock quantity, subtract the payable from the supplier ledger, '
          'and restore any payment recorded in the linked Payment Account ledger.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(PosLocalization.tr('Cancel'))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(PosLocalization.tr('Delete Invoice')),
          ),
        ],
      ),
    );

    if (confirmed == true && p.id != null) {
      try {
        final db = await DatabaseService.initialize();
        final ok = await db.deletePurchase(p.id!);
        if (ok) {
          _load();
          if (mounted) {
            AppToast.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  PosLocalization.trParams(
                    'Purchase invoice {ref} deleted and stock reversed.',
                    {'ref': p.refNo},
                  ),
                ),
                backgroundColor: const Color(0xFF10B981),
              ),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Bad state: ', '')),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }
    }
  }

  Future<void> _openUpdateStatusDialog(Purchase p) async {
    final currentUser = AuthService.currentUser;
    if (currentUser != null && !currentUser.hasPermission('purchase.edit')) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
              'Access Denied: You do not have permission to edit purchases.')),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }
    String selectedStatus = p.status.toLowerCase();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.edit_note_rounded,
                      color: Color(0xFF4F46E5), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PosLocalization.tr('Update Purchase Status'),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      Text(
                          PosLocalization.trParams(
                            'Invoice: {ref} • {supplier}',
                            {'ref': p.refNo, 'supplier': p.supplierName},
                          ),
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PosLocalization.tr('Select New Status:'),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  SmartMenuDropdown<String>(
                    value: selectedStatus,
                    items: [
                      if (selectedStatus == 'partial') 'partial',
                      'received',
                      'pending',
                      'ordered',
                    ],
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    labelBuilder: (val) => PosLocalization.tr(switch (val) {
                      'received' => 'Received (Goods In Store)',
                      'partial' => 'Partially Received',
                      'pending' => 'Pending (Awaiting Delivery)',
                      _ => 'Ordered (Purchase Order)',
                    }),
                    selectedBuilder: (ctx, val) => _purchaseStatusRow(val),
                    itemBuilder: (ctx, val, _) => _purchaseStatusRow(val),
                    onChanged: (val) => setDlgState(() => selectedStatus = val),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: selectedStatus == 'received'
                          ? (isDark
                              ? const Color(0xFF064E3B).withValues(alpha: 0.35)
                              : const Color(0xFFECFDF5))
                          : (isDark
                              ? const Color(0xFF78350F).withValues(alpha: 0.3)
                              : const Color(0xFFFFFBEB)),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selectedStatus == 'received'
                            ? (isDark
                                ? const Color(0xFF065F46)
                                : const Color(0xFFA7F3D0))
                            : (isDark
                                ? const Color(0xFF92400E)
                                : const Color(0xFFFDE68A)),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: selectedStatus == 'received'
                              ? (isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF047857))
                              : (isDark
                                  ? const Color(0xFFFBBF24)
                                  : const Color(0xFFB45309)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedStatus == 'received'
                                ? 'Marking as "Received" automatically adds line item quantities to inventory stock and posts payable due to the supplier ledger.'
                                : 'Status "${selectedStatus.toUpperCase()}" records the order without affecting physical inventory stock or supplier payable balance.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: selectedStatus == 'received'
                                  ? (isDark
                                      ? const Color(0xFFA7F3D0)
                                      : const Color(0xFF065F46))
                                  : (isDark
                                      ? const Color(0xFFFDE68A)
                                      : const Color(0xFF92400E)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(PosLocalization.tr('Cancel')),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: Text(PosLocalization.tr('Apply Status')),
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          );
        },
      ),
    );

    if (updated == true &&
        selectedStatus != p.status.toLowerCase() &&
        p.id != null) {
      try {
        final db = await DatabaseService.initialize();
        final success = await db.updatePurchaseStatus(p.id!, selectedStatus);
        if (success) {
          _load();
          if (mounted) {
            AppToast.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  PosLocalization.trParams(
                    'Purchase {ref} status updated to {status}!',
                    {
                      'ref': p.refNo,
                      'status':
                          PosLocalization.tr(selectedStatus.toUpperCase()),
                    },
                  ),
                ),
                backgroundColor: const Color(0xFF10B981),
              ),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          AppToast.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceFirst('Bad state: ', '')),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_returningPurchase != null) {
      return PurchaseReturnScreen(
        settings: widget.settings,
        initialPurchase: _returningPurchase,
        onBack: () {
          setState(() => _returningPurchase = null);
          _load();
        },
      );
    }
    if (_editingPurchase != null) {
      return AddPurchaseScreen(
        settings: widget.settings,
        purchaseToEdit: _editingPurchase,
        onPurchaseSaved: () {
          setState(() => _editingPurchase = null);
          _load();
        },
      );
    }
    if (_viewingPurchase != null) {
      final vp = _viewingPurchase!;
      final canEdit =
          AuthService.currentUser?.hasPermission('purchase.edit') ?? true;
      return PurchaseDetailScreen(
        purchase: vp,
        settings: widget.settings,
        onBack: () {
          setState(() => _viewingPurchase = null);
          _load();
        },
        onEdit: canEdit
            ? () {
                setState(() {
                  _viewingPurchase = null;
                  _editingPurchase = vp;
                });
              }
            : null,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currency = widget.settings.currencySymbol;
    final filteredPurchases = _purchases;
    final totalPurchases = _totalPurchasesAmount;
    final totalDue = _totalDueAmount;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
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
                        PosLocalization.tr('Purchases & Restocking'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
                            'Manage incoming supplier shipments, purchase invoices, and vendor payables.'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 19),
                  label: Text(PosLocalization.tr('Add Purchase'),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13)),
                  onPressed: _openAddPurchase,
                ),
              ],
            ),
            const SizedBox(height: 20),

            LayoutBuilder(
              builder: (context, constraints) {
                final c1 = _miniCard(
                    'Total Purchases',
                    CurrencyFormatter.exact(totalPurchases,
                        currency: '$currency '),
                    const Color(0xFF4F46E5),
                    isDark: isDark);
                final c2 = _miniCard(
                    'Total Payables Due',
                    CurrencyFormatter.exact(totalDue, currency: '$currency '),
                    const Color(0xFFEF4444),
                    isDark: isDark);
                final c3 = _miniCard(
                    'Purchase Orders',
                    PosLocalization.trParams(
                        '{count} orders', {'count': '$_totalOrdersCount'}),
                    const Color(0xFF10B981),
                    isDark: isDark);

                if (constraints.maxWidth < 650) {
                  return Column(
                    children: [
                      c1,
                      const SizedBox(height: 10),
                      c2,
                      const SizedBox(height: 10),
                      c3,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: c1),
                    const SizedBox(width: 14),
                    Expanded(child: c2),
                    const SizedBox(width: 14),
                    Expanded(child: c3),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),

            // Status Segmented Quick Filter Tabs
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildSegmentTab(
                      label: 'All Purchases',
                      count: _totalOrdersCount,
                      isActive: _statusFilter == 'all',
                      activeColor: const Color(0xFF4F46E5),
                      isDark: isDark,
                      onTap: () {
                        setState(() {
                          _statusFilter = 'all';
                          _currentPage = 1;
                        });
                        _load(refreshStats: false);
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildSegmentTab(
                      label: 'Received (In Store)',
                      count: _receivedCount,
                      isActive: _statusFilter == 'received',
                      activeColor: const Color(0xFF10B981),
                      isDark: isDark,
                      onTap: () {
                        setState(() {
                          _statusFilter = 'received';
                          _currentPage = 1;
                        });
                        _load(refreshStats: false);
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildSegmentTab(
                      label: 'Pending Delivery',
                      count: _pendingCount,
                      isActive: _statusFilter == 'pending',
                      activeColor: const Color(0xFFD97706),
                      isDark: isDark,
                      onTap: () {
                        setState(() {
                          _statusFilter = 'pending';
                          _currentPage = 1;
                        });
                        _load(refreshStats: false);
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildSegmentTab(
                      label: 'Purchase Orders (PO)',
                      count: _orderedCount,
                      isActive: _statusFilter == 'ordered',
                      activeColor: const Color(0xFF6366F1),
                      isDark: isDark,
                      onTap: () {
                        setState(() {
                          _statusFilter = 'ordered';
                          _currentPage = 1;
                        });
                        _load(refreshStats: false);
                      },
                    ),
                  ],
                ),
              ),
            ),

            // Search & Filter Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (val) {
                        setState(() {
                          _searchQuery = val.trim();
                          _currentPage = 1;
                        });
                        _searchDebounce?.cancel();
                        if (Platform.environment.containsKey('FLUTTER_TEST')) {
                          _load(refreshStats: false);
                        } else {
                          _searchDebounce = Timer(
                            const Duration(milliseconds: 220),
                            () => _load(refreshStats: false),
                          );
                        }
                      },
                      style: TextStyle(
                          fontSize: 13,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A)),
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr(
                            'Search purchases by Ref No, Supplier, Location...'),
                        hintStyle: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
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
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Status Filter Dropdown
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                    child: SmartMenuDropdown<String>(
                      value: _statusFilter,
                      items: const [
                        'all',
                        'received',
                        'partial',
                        'pending',
                        'ordered'
                      ],
                      compact: true,
                      isExpanded: false,
                      menuMinWidth: 160,
                      textStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      labelBuilder: (val) => PosLocalization.tr(switch (val) {
                        'received' => 'Received',
                        'partial' => 'Partial',
                        'pending' => 'Pending',
                        'ordered' => 'Ordered',
                        _ => 'Status: All',
                      }),
                      onChanged: (val) {
                        setState(() {
                          _statusFilter = val;
                          _currentPage = 1;
                        });
                        _load(refreshStats: false);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Payment Status Filter Dropdown
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                    child: SmartMenuDropdown<String>(
                      value: _paymentFilter,
                      items: const ['all', 'paid', 'due', 'partial'],
                      compact: true,
                      isExpanded: false,
                      menuMinWidth: 160,
                      textStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      labelBuilder: (val) => PosLocalization.tr(switch (val) {
                        'paid' => 'Paid',
                        'due' => 'Due / Unpaid',
                        'partial' => 'Partial',
                        _ => 'Payment: All',
                      }),
                      onChanged: (val) {
                        setState(() {
                          _paymentFilter = val;
                          _currentPage = 1;
                        });
                        _load(refreshStats: false);
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(
                          child: CircularProgressIndicator(
                              color: Color(0xFF4F46E5))))
                  : filteredPurchases.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(40),
                          child: Center(
                            child: Text(
                              _purchases.isEmpty
                                  ? 'No purchase records yet.'
                                  : 'No purchases match your filter.',
                              style: TextStyle(
                                  color: isDark
                                      ? const Color(0xFF64748B)
                                      : Colors.grey),
                            ),
                          ),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final double tableWidth =
                                  math.max(constraints.maxWidth, 1100.0);
                              return Scrollbar(
                                controller: _hScroll,
                                thumbVisibility: true,
                                trackVisibility: true,
                                thickness: 9,
                                radius: const Radius.circular(5),
                                child: SingleChildScrollView(
                                  controller: _hScroll,
                                  scrollDirection: Axis.horizontal,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  child: SizedBox(
                                    width: tableWidth,
                                    child: Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 12),
                                      child: Table(
                                        columnWidths: const {
                                          0: FlexColumnWidth(1.4), // REF NO
                                          1: FlexColumnWidth(1.6), // DATE
                                          2: FlexColumnWidth(1.8), // LOCATION
                                          3: FlexColumnWidth(2.0), // SUPPLIER
                                          4: FlexColumnWidth(1.5), // STATUS
                                          5: FlexColumnWidth(1.1), // PAYMENT
                                          6: FlexColumnWidth(
                                              1.4), // TOTAL AMOUNT
                                          7: FlexColumnWidth(
                                              1.4), // PAID AMOUNT
                                          8: FlexColumnWidth(
                                              1.2), // BALANCE DUE
                                          9: FixedColumnWidth(112), // ACTIONS
                                        },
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
                                              _th('REF NO', isDark),
                                              _th('DATE', isDark),
                                              _th('LOCATION', isDark),
                                              _th('SUPPLIER', isDark),
                                              _th('STATUS', isDark),
                                              _th('PAYMENT', isDark),
                                              _th('TOTAL AMOUNT', isDark),
                                              _th('PAID AMOUNT', isDark),
                                              _th('BALANCE DUE', isDark),
                                              _th('ACTIONS', isDark),
                                            ],
                                          ),
                                          ...filteredPurchases
                                              .asMap()
                                              .entries
                                              .map((entry) {
                                            final idx = entry.key;
                                            final p = entry.value;
                                            final rowBg = idx.isOdd
                                                ? (isDark
                                                    ? const Color(0xFF1E293B)
                                                    : Colors.white)
                                                : (isDark
                                                    ? const Color(0xFF172033)
                                                    : const Color(0xFFFBFDFF));

                                            return TableRow(
                                              decoration: BoxDecoration(
                                                color: rowBg,
                                                border: Border(
                                                    bottom: BorderSide(
                                                        color: isDark
                                                            ? const Color(
                                                                    0xFF334155)
                                                                .withValues(
                                                                    alpha: 0.6)
                                                            : const Color(
                                                                0xFFE2E8F0),
                                                        width: 0.8)),
                                              ),
                                              children: [
                                                _td(Text(
                                                  p.refNo,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF818CF8)
                                                        : const Color(
                                                            0xFF4F46E5),
                                                  ),
                                                )),
                                                _td(Text(
                                                  widget.settings
                                                      .formatStoredDateTime(
                                                          p.createdAt,
                                                          multiline: true),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF94A3B8)
                                                        : const Color(
                                                            0xFF64748B),
                                                  ),
                                                )),
                                                _td(Text(
                                                  p.locationName,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFFCBD5E1)
                                                        : const Color(
                                                            0xFF475569),
                                                  ),
                                                )),
                                                _td(Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      p.supplierName,
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: isDark
                                                            ? Colors.white
                                                            : const Color(
                                                                0xFF0F172A),
                                                      ),
                                                    ),
                                                    if (p.representativeName
                                                        .trim()
                                                        .isNotEmpty)
                                                      Text(
                                                        PosLocalization
                                                            .trParams(
                                                          'Rep: {name}',
                                                          {
                                                            'name': p
                                                                .representativeName
                                                                .trim()
                                                          },
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          color:
                                                              Color(0xFF0D9488),
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                  ],
                                                )),
                                                _td(
                                                  InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            20),
                                                    onTap: () =>
                                                        _openUpdateStatusDialog(
                                                            p),
                                                    child: Tooltip(
                                                      message: PosLocalization
                                                          .trParams(
                                                        'Click to update status ({status})',
                                                        {
                                                          'status': PosLocalization.tr(
                                                              p.status
                                                                  .toUpperCase(),
                                                              settings: widget
                                                                  .settings)
                                                        },
                                                        settings:
                                                            widget.settings,
                                                      ),
                                                      child: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        alignment: Alignment
                                                            .centerLeft,
                                                        child: Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            StatusPill(
                                                                status:
                                                                    p.status),
                                                            const SizedBox(
                                                                width: 4),
                                                            Icon(
                                                              Icons
                                                                  .arrow_drop_down_rounded,
                                                              size: 16,
                                                              color: isDark
                                                                  ? const Color(
                                                                      0xFF94A3B8)
                                                                  : const Color(
                                                                      0xFF64748B),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                _td(StatusPill(
                                                    status: p.paymentStatus)),
                                                _td(Text(
                                                  CurrencyFormatter.exact(
                                                      p.totalAmount,
                                                      currency: '$currency '),
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                    color: isDark
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF0F172A),
                                                  ),
                                                )),
                                                _td(Text(
                                                  CurrencyFormatter.exact(
                                                      p.paidAmount,
                                                      currency: '$currency '),
                                                  style: const TextStyle(
                                                      color: Color(0xFF10B981),
                                                      fontWeight:
                                                          FontWeight.bold),
                                                )),
                                                _td(Text(
                                                  p.dueAmount > 0
                                                      ? CurrencyFormatter.exact(
                                                          p.dueAmount,
                                                          currency:
                                                              '$currency ')
                                                      : '-',
                                                  style: TextStyle(
                                                    color: p.dueAmount > 0
                                                        ? const Color(
                                                            0xFFEF4444)
                                                        : (isDark
                                                            ? const Color(
                                                                0xFF64748B)
                                                            : Colors.grey),
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                )),
                                                _td(
                                                  _buildActionsMenu(
                                                      p, isDark, currency),
                                                ),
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
                        ),
            ),
            if (!_loading && _purchases.isNotEmpty) ...[
              const SizedBox(height: 12),
              DataTablePaginationBar(
                currentPage: _currentPage,
                pageSize: _pageSize,
                totalItems: _totalFilteredCount,
                onPageChanged: (newPage) {
                  setState(() => _currentPage = newPage);
                  _load(refreshStats: false);
                },
                onPageSizeChanged: (newSize) {
                  setState(() {
                    _pageSize = newSize;
                    _currentPage = 1;
                  });
                  _load(refreshStats: false);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniCard(String label, String value, Color color,
      {required bool isDark}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PosLocalization.tr(label, settings: widget.settings),
            style: TextStyle(
              fontSize: 11,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }

  Widget _th(String label, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Text(
        PosLocalization.tr(label, settings: widget.settings),
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _td(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: child,
    );
  }

  Widget _buildSegmentTab({
    required String label,
    required int count,
    required bool isActive,
    required Color activeColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isActive
              ? (isDark
                  ? activeColor.withValues(alpha: 0.25)
                  : activeColor.withValues(alpha: 0.1))
              : (isDark ? const Color(0xFF1E293B) : Colors.white),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive
                ? activeColor
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              PosLocalization.tr(label, settings: widget.settings),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                color: isActive
                    ? (isDark ? Colors.white : activeColor)
                    : (isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B)),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isActive
                    ? activeColor
                    : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                count.toString(),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: isActive
                      ? Colors.white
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

  Widget _buildActionsMenu(Purchase p, bool isDark, String currency) {
    final canEdit =
        AuthService.currentUser?.hasPermission('purchase.edit') ?? true;
    final canDelete =
        AuthService.currentUser?.hasPermission('purchase.delete') ?? true;

    return SmartPopupMenu<String>(
      tooltip: PosLocalization.tr('Actions'),
      minWidth: 210,
      onSelected: (action) {
        switch (action) {
          case 'view':
          case 'print':
            setState(() => _viewingPurchase = p);
            break;
          case 'edit':
            setState(() => _editingPurchase = p);
            break;
          case 'delete':
            _deletePurchase(p);
            break;
          case 'labels':
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(
                    title: Text(PosLocalization.tr('Print Barcode Labels')),
                  ),
                  body: PrintLabelsScreen(settings: widget.settings),
                ),
              ),
            );
            break;
          case 'payments':
            _openPaymentsDialog(p, currency, isDark);
            break;
          case 'return':
            setState(() => _returningPurchase = p);
            break;
          case 'status':
            _openUpdateStatusDialog(p);
            break;
        }
      },
      items: [
        SmartPopupMenuItem(
          value: 'view',
          icon: Icons.visibility_outlined,
          label: PosLocalization.tr('View'),
        ),
        SmartPopupMenuItem(
          value: 'print',
          icon: Icons.print_outlined,
          label: PosLocalization.tr('Print'),
        ),
        if (canEdit)
          SmartPopupMenuItem(
            value: 'edit',
            icon: Icons.edit_outlined,
            label: PosLocalization.tr('Edit'),
          ),
        if (canDelete)
          SmartPopupMenuItem(
            value: 'delete',
            icon: Icons.delete_outline_rounded,
            label: PosLocalization.tr('Delete'),
            color: const Color(0xFFEF4444),
          ),
        SmartPopupMenuItem(
          value: 'labels',
          icon: Icons.qr_code_2_rounded,
          label: PosLocalization.tr('Labels'),
        ),
        const SmartPopupMenuDivider(),
        SmartPopupMenuItem(
          value: 'payments',
          icon: Icons.payments_outlined,
          label: p.dueAmount > 0
              ? PosLocalization.tr('Pay / View Payments')
              : PosLocalization.tr('View Payments'),
          color: p.dueAmount > 0 ? const Color(0xFF059669) : null,
        ),
        SmartPopupMenuItem(
          value: 'return',
          icon: Icons.assignment_return_outlined,
          label: PosLocalization.tr('Purchase Return'),
        ),
        if (canEdit)
          SmartPopupMenuItem(
            value: 'status',
            icon: Icons.edit_note_rounded,
            label: PosLocalization.tr('Update Status'),
          ),
      ],
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF0F9FF),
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
  }

  void _openPaymentsDialog(Purchase p, String currency, bool isDark) {
    if (p.dueAmount > 0 && p.id != null) {
      showDialog(
        context: context,
        builder: (_) => PayDueDialog(
          settings: widget.settings,
          type: DuePaymentType.purchase,
          entityId: p.id!,
          reference: p.referenceNo,
          contactName: p.supplierName,
          contactId: p.supplierId,
          locationId: p.locationId,
          totalAmount: p.totalAmount,
          paidAmount: p.paidAmount,
          dueAmount: p.dueAmount,
          onPaymentSuccess: _load,
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text('${PosLocalization.tr('View Payments')} • ${p.refNo}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${PosLocalization.tr('Supplier')}: ${p.supplierName}'),
            const SizedBox(height: 6),
            Text(
                '${PosLocalization.tr('Total Amount')}: ${CurrencyFormatter.exact(p.totalAmount, currency: '$currency ')}'),
            Text(
                '${PosLocalization.tr('Paid Amount')}: ${CurrencyFormatter.exact(p.paidAmount, currency: '$currency ')}'),
            Text(
                '${PosLocalization.tr('Balance Due')}: ${CurrencyFormatter.exact(p.dueAmount, currency: '$currency ')}'),
            const SizedBox(height: 6),
            Text(
                '${PosLocalization.tr('Payment Method')}: ${p.paymentMethod.toUpperCase()}'),
            if (p.paymentNote.isNotEmpty)
              Text('${PosLocalization.tr('Note')}: ${p.paymentNote}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(PosLocalization.tr('Close')),
          ),
        ],
      ),
    );
  }

  Widget _purchaseStatusRow(String status) {
    final (icon, color, label) = switch (status) {
      'received' => (
          Icons.check_circle_rounded,
          const Color(0xFF10B981),
          'Received (Goods In Store)'
        ),
      'partial' => (
          Icons.incomplete_circle_rounded,
          const Color(0xFF3B82F6),
          'Partially Received'
        ),
      'pending' => (
          Icons.hourglass_bottom_rounded,
          const Color(0xFFD97706),
          'Pending (Awaiting Delivery)'
        ),
      _ => (
          Icons.assignment_rounded,
          const Color(0xFF6366F1),
          'Ordered (Purchase Order)'
        ),
    };
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            PosLocalization.tr(label),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
