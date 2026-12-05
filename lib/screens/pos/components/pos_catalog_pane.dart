import 'package:flutter/material.dart';
import '../../../models/models.dart';
import '../../../services/localization_service.dart';
import '../../../widgets/product_thumbnail.dart';
import '../../products/add_product_dialog.dart';
import 'pos_ui_widgets.dart';
import '../../../utils/currency_formatter.dart';

/// Right-hand product catalog pane for PosTerminalScreen, supporting category/brand/featured
/// filters, switchable Grid & List views, and infinite pagination.
class PosCatalogPane extends StatelessWidget {
  final BusinessSettings settings;
  final List<Product> products;
  final Map<int, double> locationStocks;
  final Map<int, double> locationSellingPrices;
  final List<Category> categories;
  final List<Brand> brands;
  final int? selectedCategoryId;
  final int? selectedBrandId;
  final bool filterFeatured;
  final bool isGridView;
  final bool loadingCatalog;
  final bool loadingMoreCatalog;
  final ScrollController catalogScrollController;
  final bool isDark;
  final bool isSmallScreen;
  final Color subtleBg;
  final Color borderColor;
  final Color inputBorder;
  final Color cardBg;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onOpenCategoryFilter;
  final VoidCallback onClearCategory;
  final VoidCallback onOpenBrandFilter;
  final VoidCallback onClearBrand;
  final VoidCallback onToggleFeatured;
  final VoidCallback onToggleProductLayout;
  final Future<void> Function() onReloadCatalogFromScratch;
  final ValueChanged<Product> onProductTap;
  final int? Function(String? expiryDate) getDaysUntilExpiry;

  const PosCatalogPane({
    super.key,
    required this.settings,
    required this.products,
    required this.locationStocks,
    required this.locationSellingPrices,
    required this.categories,
    required this.brands,
    required this.selectedCategoryId,
    required this.selectedBrandId,
    required this.filterFeatured,
    required this.isGridView,
    required this.loadingCatalog,
    required this.loadingMoreCatalog,
    required this.catalogScrollController,
    required this.isDark,
    required this.isSmallScreen,
    required this.subtleBg,
    required this.borderColor,
    required this.inputBorder,
    required this.cardBg,
    required this.textPrimary,
    required this.textSecondary,
    required this.onOpenCategoryFilter,
    required this.onClearCategory,
    required this.onOpenBrandFilter,
    required this.onClearBrand,
    required this.onToggleFeatured,
    required this.onToggleProductLayout,
    required this.onReloadCatalogFromScratch,
    required this.onProductTap,
    required this.getDaysUntilExpiry,
  });

  Widget _filterBtn({
    required IconData icon,
    required String label,
    int? count,
    bool isSelected = false,
    VoidCallback? onTap,
    VoidCallback? onClear,
    bool isDark = false,
  }) =>
      PosFilterBtn(
        icon: icon,
        label: label,
        count: count,
        isSelected: isSelected,
        onTap: onTap,
        onClear: onClear,
        isDark: isDark,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      color: subtleBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 2: Filter Pills & View Layout Switcher (Directly above products)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
              border: Border(
                bottom: BorderSide(color: borderColor, width: 0.8),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _filterBtn(
                          icon: Icons.grid_view_outlined,
                          label: selectedCategoryId != null
                              ? '${PosLocalization.tr('Category', settings: settings)}: ${categories.firstWhere((c) => c.id == selectedCategoryId, orElse: () => Category(name: PosLocalization.tr('Category', settings: settings), code: '')).name}'
                              : PosLocalization.tr('Category',
                                  settings: settings),
                          count: selectedCategoryId != null
                              ? null
                              : categories.length,
                          isSelected: selectedCategoryId != null,
                          onTap: onOpenCategoryFilter,
                          onClear: selectedCategoryId != null
                              ? onClearCategory
                              : null,
                          isDark: isDark,
                        ),
                        const SizedBox(width: 8),
                        _filterBtn(
                          icon: Icons.branding_watermark_outlined,
                          label: selectedBrandId != null
                              ? '${PosLocalization.tr('Brands', settings: settings)}: ${brands.firstWhere((b) => b.id == selectedBrandId, orElse: () => Brand(name: 'Brand')).name}'
                              : PosLocalization.tr('Brands',
                                  settings: settings),
                          count: selectedBrandId != null ? null : brands.length,
                          isSelected: selectedBrandId != null,
                          onTap: onOpenBrandFilter,
                          onClear:
                              selectedBrandId != null ? onClearBrand : null,
                          isDark: isDark,
                        ),
                        const SizedBox(width: 8),
                        _filterBtn(
                          icon: Icons.star_border,
                          label: PosLocalization.tr('Featured Products',
                              settings: settings),
                          count: null,
                          isSelected: filterFeatured,
                          onTap: onToggleFeatured,
                          isDark: isDark,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Segmented Layout Switcher: [ ⊞ Grid ] [ List ]
                Container(
                  height: 30,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: inputBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Grid View Button
                      Tooltip(
                        message: PosLocalization.tr('Grid View [F5]',
                            settings: settings),
                        child: InkWell(
                          onTap: () {
                            if (!isGridView) {
                              onToggleProductLayout();
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: isGridView
                                  ? const Color(0xFF4F46E5)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.grid_view_rounded,
                                  size: 13,
                                  color:
                                      isGridView ? Colors.white : textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  PosLocalization.tr('Grid',
                                      settings: settings),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isGridView
                                        ? Colors.white
                                        : textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),

                      // List View Button
                      Tooltip(
                        message: PosLocalization.tr('List View [F5]',
                            settings: settings),
                        child: InkWell(
                          onTap: () {
                            if (isGridView) {
                              onToggleProductLayout();
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: !isGridView
                                  ? const Color(0xFF4F46E5)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.format_list_bulleted_rounded,
                                  size: 14,
                                  color: !isGridView
                                      ? Colors.white
                                      : textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  PosLocalization.tr('List',
                                      settings: settings),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: !isGridView
                                        ? Colors.white
                                        : textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Switchable Product Layout: Grid OR List View
          Expanded(
            child: loadingCatalog
                ? const Center(child: CircularProgressIndicator())
                : products.isEmpty
                    ? Center(
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 450),
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderColor),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF4F46E5)
                                      .withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.point_of_sale_rounded,
                                    color: Color(0xFF4F46E5), size: 30),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                PosLocalization.tr('No Products in Catalog Yet',
                                    settings: settings),
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                PosLocalization.tr(
                                    'Add products with selling price and initial stock to start billing immediately!',
                                    settings: settings),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: textSecondary,
                                    height: 1.4),
                              ),
                              const SizedBox(height: 18),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F46E5),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 12),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: Text(
                                  PosLocalization.tr('Add First Product',
                                      settings: settings),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13),
                                ),
                                onPressed: () {
                                  showDialog(
                                    context: context,
                                    builder: (_) => AddProductDialog(
                                      onProductSaved: () async {
                                        await onReloadCatalogFromScratch();
                                      },
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      )
                    : isGridView
                        ? LayoutBuilder(
                            builder: (context, constraints) {
                              final width = constraints.maxWidth;
                              // High-density responsive column count:
                              final int crossAxisCount = width >= 1100
                                  ? 6
                                  : (width >= 880
                                      ? 5
                                      : (width >= 660
                                          ? 4
                                          : (width >= 440 ? 3 : 2)));
                              // Text-scale-aware compact height so cards never clip/overflow
                              final textScale = MediaQuery.textScalerOf(context)
                                  .scale(1.0)
                                  .clamp(1.0, 1.35);
                              final double cardHeight = 134.0 * textScale;

                              return GridView.builder(
                                controller: catalogScrollController,
                                padding: const EdgeInsets.all(8),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  mainAxisExtent: cardHeight,
                                  crossAxisSpacing: 6,
                                  mainAxisSpacing: 6,
                                ),
                                itemCount: products.length +
                                    (loadingMoreCatalog ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= products.length) {
                                    return const Center(
                                      child: Padding(
                                        padding: EdgeInsets.all(12),
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      ),
                                    );
                                  }
                                  final p = products[index];
                                  final currency = settings.currencySymbol;
                                  final stock =
                                      locationStocks[p.id] ?? p.stockQuantity;
                                  final sellingPrice =
                                      locationSellingPrices[p.id] ??
                                          p.sellingPrice;
                                  final isOutOfStock =
                                      p.manageStock && stock <= 0;
                                  final isLowStock =
                                      !isOutOfStock && stock <= 5;

                                  return Material(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(6),
                                    elevation: 0,
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => onProductTap(p),
                                      borderRadius: BorderRadius.circular(6),
                                      hoverColor: const Color(0xFF4F46E5)
                                          .withValues(alpha: 0.04),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 6),
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border:
                                              Border.all(color: borderColor),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            // Top Row: Stock Badge & Unit
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Flexible(
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 4,
                                                        vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: isOutOfStock
                                                          ? (isDark
                                                              ? const Color(
                                                                  0xFF450A0A)
                                                              : const Color(
                                                                  0xFFFEE2E2))
                                                          : (isLowStock
                                                              ? (isDark
                                                                  ? const Color(
                                                                      0xFF451A03)
                                                                  : const Color(
                                                                      0xFFFEF3C7))
                                                              : (isDark
                                                                  ? const Color(
                                                                      0xFF052E16)
                                                                  : const Color(
                                                                      0xFFDCFCE7))),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              3),
                                                    ),
                                                    child: Text(
                                                      isOutOfStock
                                                          ? 'Out of stock'
                                                          : '${stock % 1 == 0 ? stock.toInt() : stock.toStringAsFixed(1)} ${PosLocalization.tr('in stock', settings: settings)}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 8.5,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: isOutOfStock
                                                            ? (isDark
                                                                ? const Color(
                                                                    0xFFF87171)
                                                                : const Color(
                                                                    0xFFDC2626))
                                                            : (isLowStock
                                                                ? (isDark
                                                                    ? const Color(
                                                                        0xFFFCD34D)
                                                                    : const Color(
                                                                        0xFFD97706))
                                                                : (isDark
                                                                    ? const Color(
                                                                        0xFF6EE7B7)
                                                                    : const Color(
                                                                        0xFF16A34A))),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                if (p.unit.isNotEmpty)
                                                  Flexible(
                                                    child: Text(
                                                      p.unit,
                                                      style: TextStyle(
                                                          fontSize: 8.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: textSecondary),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                              ],
                                            ),

                                            // Product Thumbnail, Title & Details
                                            Expanded(
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 2),
                                                child: Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.center,
                                                  children: [
                                                    ProductThumbnail(
                                                      imagePath:
                                                          p.resolvedImagePath,
                                                      imageColor: p.imageColor,
                                                      size: 36,
                                                      borderRadius: 6,
                                                    ),
                                                    const SizedBox(width: 7),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        children: [
                                                          Text(
                                                            p.name,
                                                            style: TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              fontSize: 11,
                                                              color:
                                                                  textPrimary,
                                                              height: 1.15,
                                                            ),
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                          const SizedBox(
                                                              height: 1),
                                                          Row(
                                                            children: [
                                                              if (p
                                                                  .isVariable) ...[
                                                                Container(
                                                                  margin:
                                                                      const EdgeInsets
                                                                          .only(
                                                                          right:
                                                                              4),
                                                                  padding: const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          4,
                                                                      vertical:
                                                                          0.5),
                                                                  decoration:
                                                                      BoxDecoration(
                                                                    color: const Color(
                                                                            0xFF4F46E5)
                                                                        .withValues(
                                                                            alpha:
                                                                                0.14),
                                                                    borderRadius:
                                                                        BorderRadius
                                                                            .circular(3),
                                                                  ),
                                                                  child:
                                                                      const Text(
                                                                    'VAR',
                                                                    style: TextStyle(
                                                                        fontSize:
                                                                            7.5,
                                                                        fontWeight:
                                                                            FontWeight
                                                                                .bold,
                                                                        color: Color(
                                                                            0xFF4F46E5)),
                                                                  ),
                                                                ),
                                                              ],
                                                              Expanded(
                                                                child: Text(
                                                                  p.sku,
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          9,
                                                                      color:
                                                                          textSecondary),
                                                                  maxLines: 1,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                ),
                                                              ),
                                                              if (p.expiryDate !=
                                                                      null &&
                                                                  p.expiryDate!
                                                                      .isNotEmpty) ...[
                                                                Builder(
                                                                  builder: (_) {
                                                                    final pExp =
                                                                        getDaysUntilExpiry(
                                                                            p.expiryDate);
                                                                    if (pExp ==
                                                                            null ||
                                                                        pExp >
                                                                            60) {
                                                                      return const SizedBox
                                                                          .shrink();
                                                                    }
                                                                    final isExp =
                                                                        pExp <
                                                                            0;
                                                                    return Container(
                                                                      margin: const EdgeInsets
                                                                          .only(
                                                                          left:
                                                                              3),
                                                                      padding: const EdgeInsets
                                                                          .symmetric(
                                                                          horizontal:
                                                                              3,
                                                                          vertical:
                                                                              1),
                                                                      decoration:
                                                                          BoxDecoration(
                                                                        color: isExp
                                                                            ? (isDark
                                                                                ? const Color(0xFF450A0A)
                                                                                : const Color(0xFFFEE2E2))
                                                                            : (isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7)),
                                                                        borderRadius:
                                                                            BorderRadius.circular(3),
                                                                        border:
                                                                            Border.all(
                                                                          color: isExp
                                                                              ? const Color(0xFFEF4444)
                                                                              : const Color(0xFFF59E0B),
                                                                          width:
                                                                              0.5,
                                                                        ),
                                                                      ),
                                                                      child:
                                                                          Row(
                                                                        mainAxisSize:
                                                                            MainAxisSize.min,
                                                                        children: [
                                                                          Icon(
                                                                            isExp
                                                                                ? Icons.cancel_outlined
                                                                                : Icons.warning_amber_rounded,
                                                                            size:
                                                                                8,
                                                                            color: isExp
                                                                                ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626))
                                                                                : (isDark ? const Color(0xFFFCD34D) : const Color(0xFFD97706)),
                                                                          ),
                                                                          const SizedBox(
                                                                              width: 1.5),
                                                                          Text(
                                                                            isExp
                                                                                ? 'Expired'
                                                                                : '${pExp}d',
                                                                            style:
                                                                                TextStyle(
                                                                              fontSize: 7.5,
                                                                              fontWeight: FontWeight.bold,
                                                                              color: isExp ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626)) : (isDark ? const Color(0xFFFCD34D) : const Color(0xFFD97706)),
                                                                            ),
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    );
                                                                  },
                                                                ),
                                                              ],
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),

                                            // Price & Add Button Row
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    CurrencyFormatter.exact(
                                                        (sellingPrice)
                                                            .toDouble(),
                                                        currency: currency),
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFFA5B4FC)
                                                          : const Color(
                                                              0xFF4F46E5),
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                Container(
                                                  width: 20,
                                                  height: 20,
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF4F46E5),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: const Icon(Icons.add,
                                                      color: Colors.white,
                                                      size: 13),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          )
                        : ListView.separated(
                            controller: catalogScrollController,
                            padding: EdgeInsets.all(isSmallScreen ? 6 : 10),
                            itemCount:
                                products.length + (loadingMoreCatalog ? 1 : 0),
                            separatorBuilder: (_, __) =>
                                SizedBox(height: isSmallScreen ? 4 : 6),
                            itemBuilder: (context, index) {
                              if (index >= products.length) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Center(
                                    child: SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    ),
                                  ),
                                );
                              }
                              final p = products[index];
                              final currency = settings.currencySymbol;
                              final stock =
                                  locationStocks[p.id] ?? p.stockQuantity;
                              final sellingPrice =
                                  locationSellingPrices[p.id] ?? p.sellingPrice;
                              final isOutOfStock = p.manageStock && stock <= 0;
                              final isLowStock = !isOutOfStock && stock <= 5;
                              final isDenseCatalog = isSmallScreen ||
                                  settings.compactPosProductList;

                              return Material(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(
                                    isDenseCatalog ? 6 : 8),
                                child: InkWell(
                                  onTap: () => onProductTap(p),
                                  borderRadius: BorderRadius.circular(
                                      isDenseCatalog ? 6 : 8),
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isDenseCatalog ? 8 : 14,
                                      vertical: isDenseCatalog ? 5 : 10,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                          isDenseCatalog ? 6 : 8),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: Row(
                                      children: [
                                        ProductThumbnail(
                                          imagePath: p.resolvedImagePath,
                                          imageColor: p.imageColor,
                                          size: isDenseCatalog ? 28 : 38,
                                          borderRadius: isDenseCatalog ? 6 : 8,
                                          fallbackIcon:
                                              Icons.inventory_2_outlined,
                                        ),
                                        SizedBox(
                                            width: isDenseCatalog ? 7 : 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  if (p.isVariable) ...[
                                                    Container(
                                                      margin:
                                                          const EdgeInsets.only(
                                                              right: 6),
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 5,
                                                          vertical: 1),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                                0xFF4F46E5)
                                                            .withValues(
                                                                alpha: 0.14),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                      ),
                                                      child: const Text(
                                                        'VAR',
                                                        style: TextStyle(
                                                            fontSize: 8.5,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: Color(
                                                                0xFF4F46E5)),
                                                      ),
                                                    ),
                                                  ],
                                                  Expanded(
                                                    child: Text(
                                                      p.name,
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        fontSize: isSmallScreen
                                                            ? 12
                                                            : 13,
                                                        color: textPrimary,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Wrap(
                                                spacing: isSmallScreen ? 6 : 8,
                                                runSpacing: 2,
                                                children: [
                                                  Text('SKU: ${p.sku}',
                                                      style: TextStyle(
                                                          fontSize:
                                                              isSmallScreen
                                                                  ? 10
                                                                  : 11,
                                                          color:
                                                              textSecondary)),
                                                  if (p.unit.isNotEmpty)
                                                    Text(
                                                        '• ${PosLocalization.tr('Unit', settings: settings)}: ${PosLocalization.tr(p.unit, settings: settings)}',
                                                        style: TextStyle(
                                                            fontSize:
                                                                isSmallScreen
                                                                    ? 10
                                                                    : 11,
                                                            color:
                                                                textSecondary)),
                                                  if (p.batchNumber != null &&
                                                      p.batchNumber!.isNotEmpty)
                                                    Text(
                                                        '• Batch: ${p.batchNumber}',
                                                        style: TextStyle(
                                                            fontSize:
                                                                isSmallScreen
                                                                    ? 10
                                                                    : 11,
                                                            color:
                                                                textSecondary)),
                                                  if (p.expiryDate != null &&
                                                      p.expiryDate!.isNotEmpty)
                                                    Builder(
                                                      builder: (_) {
                                                        final pExp =
                                                            getDaysUntilExpiry(
                                                                p.expiryDate);
                                                        if (pExp == null ||
                                                            pExp > 60) {
                                                          return const SizedBox
                                                              .shrink();
                                                        }
                                                        final isExp = pExp < 0;
                                                        return Text(
                                                          isExp
                                                              ? '• EXPIRED (${p.expiryDate})'
                                                              : '• Exp: ${pExp}d (${p.expiryDate})',
                                                          style: TextStyle(
                                                            fontSize:
                                                                isSmallScreen
                                                                    ? 10
                                                                    : 11,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: isExp
                                                                ? const Color(
                                                                    0xFFDC2626)
                                                                : const Color(
                                                                    0xFFD97706),
                                                          ),
                                                        );
                                                      },
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        // Stock Status Pill
                                        Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: isSmallScreen ? 6 : 8,
                                            vertical: isSmallScreen ? 2 : 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isOutOfStock
                                                ? (isDark
                                                    ? const Color(0xFF450A0A)
                                                    : const Color(0xFFFEE2E2))
                                                : (isLowStock
                                                    ? (isDark
                                                        ? const Color(
                                                            0xFF451A03)
                                                        : const Color(
                                                            0xFFFEF3C7))
                                                    : (isDark
                                                        ? const Color(
                                                            0xFF052E16)
                                                        : const Color(
                                                            0xFFDCFCE7))),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            isOutOfStock
                                                ? 'Out'
                                                : '${stock % 1 == 0 ? stock.toInt() : stock.toStringAsFixed(1)} ${PosLocalization.tr('stk', settings: settings)}',
                                            style: TextStyle(
                                              fontSize: isDenseCatalog ? 9 : 10,
                                              fontWeight: FontWeight.bold,
                                              color: isOutOfStock
                                                  ? (isDark
                                                      ? const Color(0xFFF87171)
                                                      : const Color(0xFFDC2626))
                                                  : (isLowStock
                                                      ? (isDark
                                                          ? const Color(
                                                              0xFFFCD34D)
                                                          : const Color(
                                                              0xFFD97706))
                                                      : (isDark
                                                          ? const Color(
                                                              0xFF6EE7B7)
                                                          : const Color(
                                                              0xFF16A34A))),
                                            ),
                                          ),
                                        ),
                                        SizedBox(
                                            width: isDenseCatalog ? 6 : 14),
                                        // Price
                                        Text(
                                          '$currency ${CurrencyFormatter.count((sellingPrice).round())}',
                                          style: TextStyle(
                                            fontSize:
                                                isDenseCatalog ? 11.5 : 13,
                                            fontWeight: FontWeight.w900,
                                            color: textPrimary,
                                          ),
                                        ),
                                        SizedBox(
                                            width: isDenseCatalog ? 6 : 12),
                                        // Add Button
                                        Container(
                                          width: isDenseCatalog ? 22 : 28,
                                          height: isDenseCatalog ? 22 : 28,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF4F46E5),
                                            borderRadius: BorderRadius.circular(
                                                isDenseCatalog ? 4 : 6),
                                          ),
                                          child: Icon(Icons.add,
                                              color: Colors.white,
                                              size: isDenseCatalog ? 14 : 16),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
