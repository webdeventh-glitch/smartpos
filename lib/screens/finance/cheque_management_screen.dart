import 'package:flutter/material.dart';
import '../../widgets/app_toast.dart';
import '../../models/models.dart';
import '../../services/database_service.dart';
import '../../services/localization_service.dart';
import '../../services/regional_data_service.dart';
import '../../utils/currency_formatter.dart';
import '../../widgets/cheque_attachment_picker.dart';

/// Step 6.3: Cheque Management Screen (Due dates, Pending / Cleared / Bounced / Overdue workflow).
class ChequeManagementScreen extends StatefulWidget {
  final BusinessSettings settings;

  const ChequeManagementScreen({super.key, required this.settings});

  @override
  State<ChequeManagementScreen> createState() => _ChequeManagementScreenState();
}

class _ChequeManagementScreenState extends State<ChequeManagementScreen> {
  bool _loading = true;
  String _statusFilter =
      'all'; // 'all', 'pending', 'overdue', 'cleared', 'bounced'
  String _search = '';
  List<PaymentTransaction> _cheques = [];
  Map<String, num> _summary = {};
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
    final rows = await db.getCheques(status: _statusFilter, search: _search);
    final summary = await db.getChequeSummary();
    if (!mounted) return;
    setState(() {
      _cheques = rows;
      _summary = summary;
      _loading = false;
    });
  }

  Future<void> _changeStatus(PaymentTransaction txn, String newStatus) async {
    if (txn.id == null) return;
    final db = await DatabaseService.initialize();
    await db.updateChequeStatus(transactionId: txn.id!, newStatus: newStatus);
    if (mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Cheque ${txn.chequeNumber.isNotEmpty ? "#${txn.chequeNumber}" : txn.refNo} marked as ${newStatus.toUpperCase()}'),
          backgroundColor:
              newStatus == 'cleared' ? const Color(0xFF10B981) : Colors.orange,
        ),
      );
    }
    await _load();
  }

  Future<void> _attachPhoto(PaymentTransaction txn) async {
    if (txn.id == null) return;
    final picked = await NativeFileHelper.pickPaymentDocument();
    if (picked == null || picked.trim().isEmpty) return;
    final db = await DatabaseService.initialize();
    await db.updateChequeDocumentPath(
      transactionId: txn.id!,
      documentPath: picked.trim(),
    );
    if (mounted) {
      AppToast.of(context).showSnackBar(
        SnackBar(
          content: Text(PosLocalization.tr(
            'Cheque attachment saved successfully.',
            settings: widget.settings,
          )),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    }
    await _load();
  }

  Color _statusColor(PaymentTransaction t) {
    if (t.isOverdueCheque) return Colors.red;
    switch (t.chequeStatus) {
      case 'cleared':
        return const Color(0xFF10B981);
      case 'bounced':
        return Colors.red;
      case 'cancelled':
        return Colors.grey;
      case 'pending':
      default:
        return const Color(0xFFF59E0B);
    }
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
                const Icon(Icons.account_balance_wallet_rounded,
                    color: Color(0xFF0038B8), size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PosLocalization.tr('Cheque Management'),
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A))),
                      Text(
                          PosLocalization.tr(
                              'Track customer & supplier cheques, due dates, overdue alerts, and bank clearance status'),
                          style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B))),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: PosLocalization.tr('Refresh Cheques'),
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _metricCard(
                    'Pending Cheques',
                    '${_summary['pendingCount'] ?? 0}',
                    CurrencyFormatter.exact(
                        ((_summary['pendingAmount'] ?? 0.0).toDouble())
                            .toDouble(),
                        currency: cur),
                    const Color(0xFFF59E0B),
                    cardBg,
                    borderColor),
                const SizedBox(width: 12),
                _metricCard(
                    'Overdue Cheques',
                    '${_summary['overdueCount'] ?? 0}',
                    CurrencyFormatter.exact(
                        ((_summary['overdueAmount'] ?? 0.0).toDouble())
                            .toDouble(),
                        currency: cur),
                    Colors.red,
                    cardBg,
                    borderColor),
                const SizedBox(width: 12),
                _metricCard(
                    'Cleared Cheques',
                    '${_summary['clearedCount'] ?? 0}',
                    CurrencyFormatter.exact(
                        ((_summary['clearedAmount'] ?? 0.0).toDouble())
                            .toDouble(),
                        currency: cur),
                    const Color(0xFF10B981),
                    cardBg,
                    borderColor),
                const SizedBox(width: 12),
                _metricCard(
                    'Bounced Cheques',
                    '${_summary['bouncedCount'] ?? 0}',
                    CurrencyFormatter.exact(
                        ((_summary['bouncedAmount'] ?? 0.0).toDouble())
                            .toDouble(),
                        currency: cur),
                    Colors.deepOrange,
                    cardBg,
                    borderColor),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final f in const [
                  ('all', 'All'),
                  ('pending', 'Pending'),
                  ('overdue', 'Overdue'),
                  ('cleared', 'Cleared'),
                  ('bounced', 'Bounced'),
                ])
                  ChoiceChip(
                    label: Text(
                        PosLocalization.tr(f.$2, settings: widget.settings)),
                    selected: _statusFilter == f.$1,
                    onSelected: (_) {
                      setState(() => _statusFilter = f.$1);
                      _load();
                    },
                  ),
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: PosLocalization.tr(
                          'Search cheque #, bank, contact...'),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (v) {
                      _search = v;
                      _load();
                    },
                  ),
                ),
              ],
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
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _cheques.isEmpty
                        ? Center(
                            child: Text(
                                PosLocalization.tr('No cheque records found.'),
                                style: const TextStyle(color: Colors.grey)))
                        : ListView.separated(
                            itemCount: _cheques.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: borderColor),
                            itemBuilder: (_, idx) {
                              final c = _cheques[idx];
                              final col = _statusColor(c);
                              final statusText = c.isOverdueCheque
                                  ? 'OVERDUE'
                                  : c.chequeStatus.toUpperCase();
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: col.withValues(alpha: 0.14),
                                  child: Icon(Icons.article_outlined,
                                      color: col, size: 18),
                                ),
                                title: Row(
                                  children: [
                                    Text(
                                      c.chequeNumber.isNotEmpty
                                          ? PosLocalization.trParams(
                                              'Cheque #{number}',
                                              {'number': c.chequeNumber},
                                              settings: widget.settings,
                                            )
                                          : PosLocalization.trParams(
                                              'Ref: {ref}',
                                              {'ref': c.refNo},
                                              settings: widget.settings,
                                            ),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: col.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(statusText,
                                          style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: col)),
                                    ),
                                    if (c.bankName.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Text('• ${c.bankName}',
                                          style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey)),
                                    ],
                                  ],
                                ),
                                subtitle: Text(
                                  PosLocalization.trParams(
                                    '{contact} ({type}) • Due: {due}',
                                    {
                                      'contact': c.contactName,
                                      'type': PosLocalization.tr(
                                        c.transactionType.replaceAll('_', ' '),
                                        settings: widget.settings,
                                      ),
                                      'due': c.chequeDueDate.isNotEmpty
                                          ? c.chequeDueDate
                                          : PosLocalization.tr('Not set',
                                              settings: widget.settings),
                                    },
                                    settings: widget.settings,
                                  ),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                        CurrencyFormatter.exact(
                                            (c.amount).toDouble(),
                                            currency: cur),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14)),
                                    const SizedBox(width: 10),
                                    if (c.documentPath.trim().isNotEmpty)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor:
                                              const Color(0xFF0038B8),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 8),
                                        ),
                                        onPressed: () =>
                                            showChequeAttachmentPreviewDialog(
                                          context,
                                          documentPath: c.documentPath,
                                          settings: widget.settings,
                                          title: c.chequeNumber.isNotEmpty
                                              ? PosLocalization.trParams(
                                                  'Cheque #{number}',
                                                  {'number': c.chequeNumber},
                                                  settings: widget.settings,
                                                )
                                              : PosLocalization.tr(
                                                  'Cheque Attachment',
                                                  settings: widget.settings,
                                                ),
                                        ),
                                        icon: const Icon(
                                            Icons.visibility_outlined,
                                            size: 16),
                                        label: Text(PosLocalization.tr(
                                          'View Cheque',
                                          settings: widget.settings,
                                        )),
                                      ),
                                    IconButton(
                                      tooltip: PosLocalization.tr(
                                        c.documentPath.trim().isEmpty
                                            ? 'Attach Cheque Photo'
                                            : 'Update Cheque Photo',
                                        settings: widget.settings,
                                      ),
                                      onPressed: () => _attachPhoto(c),
                                      icon: const Icon(
                                        Icons.add_a_photo_outlined,
                                        size: 18,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    if (c.chequeStatus != 'cleared')
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFF10B981),
                                            foregroundColor: Colors.white),
                                        onPressed: () =>
                                            _changeStatus(c, 'cleared'),
                                        child: Text(PosLocalization.tr('Clear',
                                            settings: widget.settings)),
                                      ),
                                    if (c.chequeStatus == 'pending') ...[
                                      const SizedBox(width: 6),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.red),
                                        onPressed: () =>
                                            _changeStatus(c, 'bounced'),
                                        child: Text(PosLocalization.tr(
                                            'Bounced',
                                            settings: widget.settings)),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricCard(String title, String count, String amount, Color color,
      Color bg, Color border) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(PosLocalization.tr(title, settings: widget.settings),
                style: const TextStyle(
                    fontSize: 11,
                    color: Colors.grey,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(amount,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: color)),
                Text(
                    PosLocalization.trParams('{count} chq', {'count': count},
                        settings: widget.settings),
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
