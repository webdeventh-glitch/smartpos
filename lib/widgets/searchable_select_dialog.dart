import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/localization_service.dart';

/// Generic Searchable Select Dialog for fast searching and selection of entities
/// (Brands, Categories, Subcategories, Units, etc.) with real-time filtering,
/// quick creation, and full keyboard navigation support.
class SearchableSelectDialog<T> extends StatefulWidget {
  final String title;
  final String searchHint;
  final List<T> items;
  final T? selectedItem;
  final String Function(T) labelBuilder;
  final String Function(T)? subtitleBuilder;
  final Widget Function(T)? leadingBuilder;
  final Widget Function(T)? trailingBuilder;
  final bool Function(T item, String query)? filter;
  final VoidCallback? onAddNew;
  final String? addNewLabel;
  final bool allowClear;
  final String? clearLabel;
  final ValueChanged<T?> onSelected;
  final T Function(String customInput)? onCustomAdd;

  const SearchableSelectDialog({
    super.key,
    required this.title,
    required this.searchHint,
    required this.items,
    this.selectedItem,
    required this.labelBuilder,
    this.subtitleBuilder,
    this.leadingBuilder,
    this.trailingBuilder,
    this.filter,
    this.onAddNew,
    this.addNewLabel,
    this.allowClear = true,
    this.clearLabel,
    required this.onSelected,
    this.onCustomAdd,
  });

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required String searchHint,
    required List<T> items,
    T? selectedItem,
    required String Function(T) labelBuilder,
    String Function(T)? subtitleBuilder,
    Widget Function(T)? leadingBuilder,
    Widget Function(T)? trailingBuilder,
    bool Function(T item, String query)? filter,
    VoidCallback? onAddNew,
    String? addNewLabel,
    bool allowClear = true,
    String? clearLabel,
    T Function(String customInput)? onCustomAdd,
  }) {
    return showDialog<T?>(
      context: context,
      builder: (ctx) => SearchableSelectDialog<T>(
        title: title,
        searchHint: searchHint,
        items: items,
        selectedItem: selectedItem,
        labelBuilder: labelBuilder,
        subtitleBuilder: subtitleBuilder,
        leadingBuilder: leadingBuilder,
        trailingBuilder: trailingBuilder,
        filter: filter,
        onAddNew: onAddNew,
        addNewLabel: addNewLabel,
        allowClear: allowClear,
        clearLabel: clearLabel,
        onSelected: (val) => Navigator.pop(ctx, val),
        onCustomAdd: onCustomAdd,
      ),
    );
  }

  @override
  State<SearchableSelectDialog<T>> createState() =>
      _SearchableSelectDialogState<T>();
}

class _SearchableSelectDialogState<T> extends State<SearchableSelectDialog<T>> {
  final TextEditingController _searchCtrl = TextEditingController();
  late List<T> _filteredItems;

  @override
  void initState() {
    super.initState();
    _filteredItems = List.from(widget.items);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _applyFilter(String q) {
    final query = q.trim().toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filteredItems = List.from(widget.items);
      } else {
        _filteredItems = widget.items.where((item) {
          if (widget.filter != null) {
            return widget.filter!(item, query);
          }
          final label = widget.labelBuilder(item).toLowerCase();
          final sub = widget.subtitleBuilder?.call(item).toLowerCase() ?? '';
          return label.contains(query) || sub.contains(query);
        }).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final query = _searchCtrl.text.trim();
    final hasExactMatch = _filteredItems.any(
      (item) =>
          widget.labelBuilder(item).trim().toLowerCase() == query.toLowerCase(),
    );

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 14, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF4F46E5).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.search_rounded,
                            size: 19, color: Color(0xFF4F46E5)),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (widget.onAddNew != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF4F46E5),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                          ),
                          icon: const Icon(Icons.add_circle_outline, size: 16),
                          label: Text(
                            widget.addNewLabel ?? PosLocalization.tr('Add New'),
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onAddNew!();
                          },
                        ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        color: const Color(0xFF94A3B8),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Search Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  hintText: widget.searchHint,
                  hintStyle:
                      const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                  prefixIcon: const Icon(Icons.search,
                      size: 18, color: Color(0xFF64748B)),
                  suffixIcon: query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            _applyFilter('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF8FAFC),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: Color(0xFF4F46E5),
                      width: 1.5,
                    ),
                  ),
                ),
                onChanged: _applyFilter,
                onSubmitted: (val) {
                  if (_filteredItems.isNotEmpty) {
                    widget.onSelected(_filteredItems.first);
                  } else if (widget.onCustomAdd != null &&
                      val.trim().isNotEmpty) {
                    widget.onSelected(widget.onCustomAdd!(val.trim()));
                  }
                },
              ),
            ),

            // Clear Selection Option
            if (widget.allowClear && widget.selectedItem != null)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => widget.onSelected(null),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.clear_all_rounded,
                            size: 16, color: Color(0xFFEF4444)),
                        const SizedBox(width: 8),
                        Text(
                          widget.clearLabel ??
                              PosLocalization.tr('None / Clear Selection'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Item Counter
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    PosLocalization.trParams('Available ({count})',
                        {'count': '${_filteredItems.length}'}),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  if (query.isNotEmpty)
                    Text(
                      PosLocalization.trParams(
                          'Matching "{query}"', {'query': query}),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF4F46E5),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),

            // Items List
            Expanded(
              child: _filteredItems.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off_rounded,
                                size: 40,
                                color: isDark
                                    ? const Color(0xFF475569)
                                    : const Color(0xFFCBD5E1)),
                            const SizedBox(height: 10),
                            Text(
                              PosLocalization.trParams(
                                  'No matches found for "{query}"',
                                  {'query': query}),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                            if (widget.onCustomAdd != null &&
                                query.isNotEmpty &&
                                !hasExactMatch) ...[
                              const SizedBox(height: 12),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F46E5),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 10),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                icon: const Icon(Icons.add, size: 16),
                                label: Text(PosLocalization.trParams(
                                    'Use "{query}"', {'query': query})),
                                onPressed: () {
                                  final item = widget.onCustomAdd!(query);
                                  widget.onSelected(item);
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      itemCount: _filteredItems.length +
                          (widget.onCustomAdd != null &&
                                  query.isNotEmpty &&
                                  !hasExactMatch
                              ? 1
                              : 0),
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 8, endIndent: 8),
                      itemBuilder: (ctx, idx) {
                        if (idx == _filteredItems.length) {
                          // Quick add option at the bottom of the list
                          return ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                            leading: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF4F46E5)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Icon(Icons.add,
                                  size: 16, color: Color(0xFF4F46E5)),
                            ),
                            title: Text(
                              PosLocalization.trParams(
                                  'Add & Select "{query}"', {'query': query}),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                            onTap: () {
                              final item = widget.onCustomAdd!(query);
                              widget.onSelected(item);
                            },
                          );
                        }

                        final item = _filteredItems[idx];
                        final label = widget.labelBuilder(item);
                        final subtitle = widget.subtitleBuilder?.call(item);
                        final isSelected = widget.selectedItem != null &&
                            widget.labelBuilder(widget.selectedItem as T) ==
                                label;

                        return ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          tileColor: isSelected
                              ? const Color(0xFF4F46E5).withValues(alpha: 0.1)
                              : null,
                          leading: widget.leadingBuilder != null
                              ? widget.leadingBuilder!(item)
                              : Container(
                                  width: 32,
                                  height: 32,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFF4F46E5)
                                        : (isDark
                                            ? const Color(0xFF334155)
                                            : const Color(0xFFF1F5F9)),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    label.isNotEmpty
                                        ? label.substring(0, 1).toUpperCase()
                                        : '-',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? Colors.white
                                          : (isDark
                                              ? Colors.white70
                                              : const Color(0xFF475569)),
                                    ),
                                  ),
                                ),
                          title: Text(
                            label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              color: isSelected
                                  ? const Color(0xFF4F46E5)
                                  : (isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A)),
                            ),
                          ),
                          subtitle: (subtitle != null && subtitle.isNotEmpty)
                              ? Text(
                                  subtitle,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : null,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.trailingBuilder != null)
                                widget.trailingBuilder!(item),
                              if (isSelected) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.check_circle_rounded,
                                    size: 18, color: Color(0xFF4F46E5)),
                              ],
                            ],
                          ),
                          onTap: () => widget.onSelected(item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A sleek, modern form field that triggers a SearchableSelectDialog when tapped.
class SearchSelectField extends StatelessWidget {
  final String? label;
  final bool isRequired;
  final String? valueText;
  final String placeholder;
  final IconData prefixIcon;
  final VoidCallback onTap;
  final VoidCallback? onAdd;
  final String? tooltip;

  const SearchSelectField({
    super.key,
    this.label,
    this.isRequired = false,
    this.valueText,
    required this.placeholder,
    required this.prefixIcon,
    required this.onTap,
    this.onAdd,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasValue = valueText != null && valueText!.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Row(
            children: [
              Text(
                label!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white70 : const Color(0xFF334155),
                ),
              ),
              if (isRequired)
                const Text(' *',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFEF4444))),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: tooltip ??
                    (label != null
                        ? PosLocalization.trParams(
                            'Click to search & select {label}',
                            {'label': label!})
                        : PosLocalization.tr('Click to search & select')),
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: hasValue
                            ? (isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFF94A3B8))
                            : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                        width: hasValue ? 1.2 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(prefixIcon,
                            size: 18,
                            color: hasValue
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFF94A3B8)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            hasValue ? valueText! : placeholder,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: hasValue
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: hasValue
                                  ? (isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A))
                                  : const Color(0xFF94A3B8),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.search_rounded,
                            size: 16,
                            color: isDark
                                ? const Color(0xFF818CF8)
                                : const Color(0xFF4F46E5)),
                        const SizedBox(width: 2),
                        const Icon(Icons.arrow_drop_down_rounded,
                            size: 20, color: Color(0xFF94A3B8)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (onAdd != null) ...[
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                width: 44,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF004EEB),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: onAdd,
                  child: const Icon(Icons.add, size: 20),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Inline searchable dropdown field that opens a floating filterable list
/// directly beneath the input box (no modal popup required).
class SearchableDropdownField<T> extends StatefulWidget {
  final String? label;
  final bool isRequired;
  final T? selectedItem;
  final List<T> items;
  final String Function(T) labelBuilder;
  final String? Function(T)? subtitleBuilder;
  final bool Function(T item, String query)? filter;
  final String placeholder;
  final String searchHint;
  final IconData prefixIcon;
  final ValueChanged<T?> onChanged;
  final VoidCallback? onAdd;
  final bool allowClear;
  final String clearLabel;
  final double height;
  final bool showSearch;

  const SearchableDropdownField({
    super.key,
    this.label,
    this.isRequired = false,
    required this.selectedItem,
    required this.items,
    required this.labelBuilder,
    this.subtitleBuilder,
    this.filter,
    required this.placeholder,
    this.searchHint = 'Search...',
    required this.prefixIcon,
    required this.onChanged,
    this.onAdd,
    this.allowClear = false,
    this.clearLabel = 'None / Clear',
    this.height = 44,
    this.showSearch = true,
  });

  @override
  State<SearchableDropdownField<T>> createState() =>
      _SearchableDropdownFieldState<T>();
}

class _SearchableDropdownFieldState<T>
    extends State<SearchableDropdownField<T>> {
  final LayerLink _layerLink = LayerLink();
  final GlobalKey _fieldKey = GlobalKey();
  final Object _tapGroup = Object();
  OverlayEntry? _overlayEntry;

  @override
  void reassemble() {
    _closeDropdown();
    super.reassemble();
  }

  @override
  void dispose() {
    _closeDropdown();
    super.dispose();
  }

  void _closeDropdown() {
    final entry = _overlayEntry;
    _overlayEntry = null;
    if (entry != null && entry.mounted) {
      entry.remove();
    }
  }

  bool _matchesQuery(T item, String queryLower) {
    if (queryLower.isEmpty) return true;
    if (widget.filter != null) return widget.filter!(item, queryLower);
    final lbl = widget.labelBuilder(item).toLowerCase();
    final sub = widget.subtitleBuilder?.call(item)?.toLowerCase() ?? '';
    return lbl.contains(queryLower) || sub.contains(queryLower);
  }

  void _toggleDropdown() {
    if (_overlayEntry != null) {
      _closeDropdown();
      return;
    }

    final boxContext = _fieldKey.currentContext;
    final box = boxContext?.findRenderObject() as RenderBox?;
    final width = math.max(box?.size.width ?? 280.0, 220.0);
    final fieldHeight = box?.size.height ?? widget.height;
    final fieldTopLeft = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final spaceBelow = screenHeight - (fieldTopLeft.dy + fieldHeight);
    final spaceAbove = fieldTopLeft.dy;
    final openUpward = spaceBelow < 180 && spaceAbove > spaceBelow;
    final maxMenuHeight =
        ((openUpward ? spaceAbove : spaceBelow) - 16).clamp(140.0, 280.0);
    String query = '';

    _overlayEntry = OverlayEntry(
      builder: (overlayCtx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF1E293B) : Colors.white;
        final borderCol =
            isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
        final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
        final textSecondary =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

        return Positioned(
          width: width,
          child: CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            targetAnchor: openUpward ? Alignment.topLeft : Alignment.bottomLeft,
            followerAnchor:
                openUpward ? Alignment.bottomLeft : Alignment.topLeft,
            offset: Offset(0, openUpward ? -4 : 4),
            child: TapRegion(
              groupId: _tapGroup,
              onTapOutside: (_) => _closeDropdown(),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _closeDropdown,
                },
                child: StatefulBuilder(
                  builder: (ctx, setDropState) {
                    final q = query.trim().toLowerCase();
                    final filtered = widget.items
                        .where((item) => _matchesQuery(item, q))
                        .toList();

                    return Material(
                      elevation: 10,
                      borderRadius: BorderRadius.circular(10),
                      color: bg,
                      child: Container(
                        constraints: BoxConstraints(maxHeight: maxMenuHeight),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.showSearch) ...[
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: TextField(
                                  autofocus: true,
                                  style: TextStyle(
                                      fontSize: 13, color: textPrimary),
                                  decoration: InputDecoration(
                                    hintText:
                                        PosLocalization.tr(widget.searchHint),
                                    hintStyle: TextStyle(
                                        fontSize: 12, color: textSecondary),
                                    prefixIcon: Icon(Icons.search,
                                        size: 17, color: textSecondary),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    filled: true,
                                    fillColor: isDark
                                        ? const Color(0xFF0F172A)
                                        : const Color(0xFFF8FAFC),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: borderCol),
                                    ),
                                  ),
                                  onChanged: (v) =>
                                      setDropState(() => query = v),
                                  onSubmitted: (_) {
                                    if (filtered.isNotEmpty) {
                                      widget.onChanged(filtered.first);
                                      _closeDropdown();
                                    }
                                  },
                                ),
                              ),
                              Divider(
                                  height: 1,
                                  color: borderCol.withValues(alpha: 0.5)),
                            ],
                            if (widget.allowClear &&
                                widget.selectedItem != null)
                              InkWell(
                                onTap: () {
                                  widget.onChanged(null);
                                  _closeDropdown();
                                },
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                          color:
                                              borderCol.withValues(alpha: 0.4)),
                                    ),
                                  ),
                                  child: Text(
                                    PosLocalization.tr(widget.clearLabel),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFEF4444),
                                    ),
                                  ),
                                ),
                              ),
                            Flexible(
                              child: filtered.isEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Text(
                                        PosLocalization.tr('No results found'),
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            color: textSecondary),
                                      ),
                                    )
                                  : ListView.separated(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      shrinkWrap: true,
                                      itemCount: filtered.length,
                                      separatorBuilder: (_, __) => Divider(
                                          height: 1,
                                          color: borderCol.withValues(
                                              alpha: 0.35)),
                                      itemBuilder: (_, idx) {
                                        final item = filtered[idx];
                                        final exactSelectedInList =
                                            widget.selectedItem != null &&
                                                filtered.contains(
                                                    widget.selectedItem);
                                        final isSel = widget.selectedItem !=
                                                null &&
                                            (exactSelectedInList
                                                ? widget.selectedItem == item
                                                : (widget.selectedItem ==
                                                        item ||
                                                    widget.labelBuilder(
                                                            widget.selectedItem
                                                                as T) ==
                                                        widget.labelBuilder(
                                                            item)));
                                        final sub =
                                            widget.subtitleBuilder?.call(item);
                                        return InkWell(
                                          onTap: () {
                                            widget.onChanged(item);
                                            _closeDropdown();
                                          },
                                          child: Container(
                                            color: isSel
                                                ? const Color(0xFF4F46E5)
                                                    .withValues(alpha: 0.08)
                                                : null,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12, vertical: 9),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        widget
                                                            .labelBuilder(item),
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight: isSel
                                                              ? FontWeight.w700
                                                              : FontWeight.w500,
                                                          color: textPrimary,
                                                        ),
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      if (sub != null &&
                                                          sub.isNotEmpty)
                                                        Text(
                                                          sub,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color:
                                                                textSecondary,
                                                          ),
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                if (isSel)
                                                  const Icon(
                                                    Icons.check_rounded,
                                                    size: 16,
                                                    color: Color(0xFF4F46E5),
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
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final valueText = widget.selectedItem != null
        ? widget.labelBuilder(widget.selectedItem as T)
        : null;
    final hasValue = valueText != null && valueText.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null) ...[
          Row(
            children: [
              Text(
                widget.label!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white70 : const Color(0xFF334155),
                ),
              ),
              if (widget.isRequired)
                const Text(' *',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFEF4444))),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            Expanded(
              child: TapRegion(
                groupId: _tapGroup,
                child: CompositedTransformTarget(
                  link: _layerLink,
                  child: InkWell(
                    key: _fieldKey,
                    onTap: _toggleDropdown,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      height: widget.height,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: hasValue
                              ? (isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFF94A3B8))
                              : (isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1)),
                          width: hasValue ? 1.2 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(widget.prefixIcon,
                              size: 18,
                              color: hasValue
                                  ? const Color(0xFF4F46E5)
                                  : const Color(0xFF94A3B8)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              hasValue ? valueText : widget.placeholder,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: hasValue
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: hasValue
                                    ? (isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A))
                                    : const Color(0xFF94A3B8),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.search_rounded,
                              size: 16,
                              color: isDark
                                  ? const Color(0xFF818CF8)
                                  : const Color(0xFF4F46E5)),
                          const SizedBox(width: 2),
                          const Icon(Icons.arrow_drop_down_rounded,
                              size: 20, color: Color(0xFF94A3B8)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onAdd != null) ...[
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                width: 44,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF004EEB),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: widget.onAdd,
                  child: const Icon(Icons.add, size: 20),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
