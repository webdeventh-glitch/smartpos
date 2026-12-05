import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/auth_service.dart';
import '../../../services/database_service.dart';
import '../../../services/localization_service.dart';
import '../../../utils/currency_formatter.dart';
import '../../../utils/input_validators.dart';

/// Quick price and stock checker modal helpers for PosTerminalScreen.
class PosPriceCheckDialogs {
  /// Quick Price & Stock Lookup (Ctrl+L) without adding to the active cart
  /// automatically.
  static void showQuickPriceCheck(
    BuildContext context, {
    required List<Product> initialProducts,
    required BusinessSettings settings,
    required Future<DatabaseService> dbFuture,
    required ValueChanged<Product> onAddToCart,
  }) {
    final queryCtrl = TextEditingController();
    List<Product> matches = initialProducts.take(8).toList();
    final currency = settings.currencySymbol;
    final canViewCost =
        AuthService.currentUser?.hasPermission('report.view_cost_price') ??
            true;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Dialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0284C7).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.price_check_rounded,
                            color: Color(0xFF0284C7),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                PosLocalization.tr(
                                    'Quick Price & Stock Check (Ctrl+L)',
                                    settings: settings),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                PosLocalization.tr(
                                    'Scan barcode or type product name / SKU to verify price & stock',
                                    settings: settings),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: queryCtrl,
                      autofocus: true,
                      inputFormatters: InputValidators.urduPhoneticFormatters,
                      decoration: InputDecoration(
                        hintText: PosLocalization.tr(
                            'Scan barcode or search item...',
                            settings: settings),
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (raw) async {
                        final q = raw.trim();
                        if (q.isEmpty) {
                          setDlg(
                            () => matches = initialProducts.take(8).toList(),
                          );
                          return;
                        }
                        final db = await dbFuture;
                        final res = await db.getProductsPaged(
                          search: q,
                          page: 1,
                          pageSize: 12,
                          includeTotalCount: false,
                        );
                        if (ctx.mounted) {
                          setDlg(() => matches = res.items);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: matches.isEmpty
                          ? Center(
                              child: Text(
                                PosLocalization.tr('No matching item found.',
                                    settings: settings),
                                style:
                                    const TextStyle(color: Color(0xFF64748B)),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: matches.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final p = matches[idx];
                                return ListTile(
                                  dense: true,
                                  title: Text(
                                    p.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  subtitle: Text(
                                    [
                                      PosLocalization.trParams(
                                          'SKU: {sku}', {'sku': p.sku},
                                          settings: settings),
                                      PosLocalization.trParams(
                                          'Stock: {qty} {unit}',
                                          {
                                            'qty': p.stockQuantity
                                                .toStringAsFixed(1),
                                            'unit': p.unit,
                                          },
                                          settings: settings),
                                      if (p.batchNumber?.isNotEmpty == true)
                                        PosLocalization.trParams(
                                            'Batch: {batch}',
                                            {'batch': p.batchNumber!},
                                            settings: settings),
                                      if (p.expiryDate?.isNotEmpty == true)
                                        PosLocalization.trParams('Exp: {exp}',
                                            {'exp': p.expiryDate!},
                                            settings: settings),
                                      if (canViewCost)
                                        PosLocalization.trParams(
                                            'Cost: {cost}',
                                            {
                                              'cost': CurrencyFormatter.exact(
                                                  (p.purchasePrice).toDouble(),
                                                  currency: currency),
                                            },
                                            settings: settings),
                                    ].join(' • '),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        CurrencyFormatter.exact(
                                            (p.sellingPrice).toDouble(),
                                            currency: currency),
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        tooltip: PosLocalization.tr(
                                            'Add to Cart',
                                            settings: settings),
                                        icon: const Icon(
                                          Icons.add_shopping_cart_rounded,
                                          size: 18,
                                          color: Color(0xFF4F46E5),
                                        ),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          onAddToCart(p);
                                        },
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
            ),
          );
        },
      ),
    );
  }

  /// Fast single-item barcode/SKU price & variation checker modal.
  static void showFastPriceChecker(
    BuildContext context, {
    required BusinessSettings settings,
    required Future<DatabaseService> dbFuture,
    required void Function(Product product, ProductVariation? variation)
        onAddToCart,
  }) {
    final codeCtrl = TextEditingController();
    final currency = settings.currencySymbol;
    Product? found;
    ProductVariation? foundVar;
    String status = 'Scan barcode or enter SKU to check live price & stock.';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> lookup(String query) async {
            final clean = query.trim();
            if (clean.isEmpty) return;
            final db = await dbFuture;
            final match = await db.getProductWithMatchedVariationByCode(clean);
            if (!ctx.mounted) return;
            if (match != null) {
              setModalState(() {
                found = match.$1;
                foundVar = match.$2;
                status = '';
              });
            } else {
              final paged = await db.getProductsPaged(
                search: clean,
                pageSize: 1,
                includeTotalCount: false,
              );
              if (!ctx.mounted) return;
              setModalState(() {
                found = paged.items.isNotEmpty ? paged.items.first : null;
                foundVar = null;
                status = found == null ? 'No product found for "$clean".' : '';
              });
            }
          }

          final effectivePrice =
              foundVar?.sellingPrice ?? found?.sellingPrice ?? 0.0;
          final effectiveStock =
              foundVar?.stockQuantity ?? found?.stockQuantity ?? 0.0;

          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            title: Row(
              children: [
                const Icon(Icons.qr_code_2_rounded, color: Color(0xFF0D9488)),
                const SizedBox(width: 8),
                Text(
                  PosLocalization.tr('Fast Price & Stock Checker',
                      settings: settings),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: codeCtrl,
                    autofocus: true,
                    inputFormatters: InputValidators.urduPhoneticFormatters,
                    decoration: InputDecoration(
                      labelText: PosLocalization.tr('Barcode / SKU / Name',
                          settings: settings),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: () => lookup(codeCtrl.text),
                      ),
                    ),
                    onSubmitted: lookup,
                  ),
                  const SizedBox(height: 16),
                  if (found != null) ...[
                    Builder(
                      builder: (_) {
                        final prod = found!;
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF0D9488).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.3),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                foundVar != null
                                    ? '${prod.name} (${foundVar!.name})'
                                    : prod.name,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'SKU: ${foundVar?.subSku ?? prod.sku} • Unit: ${prod.unit}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                              if ((prod.rackLocation ?? '').isNotEmpty)
                                Text(
                                  'Aisle / Rack: ${prod.rackLocation}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4F46E5),
                                  ),
                                ),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    CurrencyFormatter.exact(
                                        (effectivePrice).toDouble(),
                                        currency: currency),
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                  Text(
                                    'Stock: ${effectiveStock % 1 == 0 ? effectiveStock.toInt() : effectiveStock.toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: effectiveStock > 0
                                          ? (Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? Colors.white
                                              : const Color(0xFF0F172A))
                                          : const Color(0xFFDC2626),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ] else
                    Text(
                      status,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              if (found != null)
                ElevatedButton.icon(
                  icon: const Icon(Icons.add_shopping_cart, size: 16),
                  label: const Text('Add to Cart'),
                  onPressed: () {
                    final item = found!;
                    final itemVar = foundVar;
                    Navigator.pop(ctx);
                    onAddToCart(item, itemVar);
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
