import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A modern Material 3 below-field dropdown built on [MenuAnchor] so the
/// popup list always opens cleanly beneath the input field without covering
/// its label or selected value.
class SmartMenuDropdown<T> extends StatefulWidget {
  final T? value;
  final List<T> items;
  final String Function(T item) labelBuilder;
  final Widget Function(BuildContext context, T item)? selectedBuilder;
  final Widget Function(BuildContext context, T item, bool isSelected)?
      itemBuilder;
  final ValueChanged<T>? onChanged;
  final InputDecoration? decoration;
  final Widget? hint;
  final String? hintText;
  final double maxMenuHeight;
  final double menuMinWidth;
  final bool enabled;
  final bool isExpanded;
  final bool compact;
  final EdgeInsetsGeometry? compactPadding;
  final TextStyle? textStyle;
  final Color? iconColor;
  final double iconSize;

  const SmartMenuDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.labelBuilder,
    required this.onChanged,
    this.selectedBuilder,
    this.itemBuilder,
    this.decoration,
    this.hint,
    this.hintText,
    this.maxMenuHeight = 300,
    this.menuMinWidth = 180,
    this.enabled = true,
    this.isExpanded = true,
    this.compact = false,
    this.compactPadding,
    this.textStyle,
    this.iconColor,
    this.iconSize = 20,
  });

  @override
  State<SmartMenuDropdown<T>> createState() => _SmartMenuDropdownState<T>();
}

class _SmartMenuDropdownState<T> extends State<SmartMenuDropdown<T>> {
  final MenuController _controller = MenuController();
  final GlobalKey _triggerKey = GlobalKey();
  bool _isOpen = false;
  double? _measuredTriggerWidth;

  void _syncMeasuredWidth() {
    final renderBox =
        _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      final w = renderBox.size.width;
      if ((_measuredTriggerWidth ?? 0) != w && mounted) {
        setState(() => _measuredTriggerWidth = w);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final menuBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderSide = BorderSide(
      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
    );
    final selectedHighlight =
        const Color(0xFF4F46E5).withValues(alpha: isDark ? 0.22 : 0.08);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final hintColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final effectiveItems = widget.items;
    final bool hasMatch = widget.value != null
        ? effectiveItems.contains(widget.value)
        : effectiveItems.any((e) => e == null);

    final String currentLabel = hasMatch
        ? widget.labelBuilder(widget.value as T)
        : (widget.hintText ??
            (effectiveItems.isNotEmpty
                ? widget.labelBuilder(effectiveItems.first)
                : ''));

    final baseDecor = widget.decoration ??
        const InputDecoration(
          isDense: true,
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        );

    final isInteractive =
        widget.enabled && widget.onChanged != null && effectiveItems.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasFiniteWidth = constraints.maxWidth.isFinite;
        final double menuWidth = hasFiniteWidth
            ? (widget.isExpanded
                ? constraints.maxWidth
                : math.max(constraints.maxWidth, widget.menuMinWidth))
            : math.max(_measuredTriggerWidth ?? 0, widget.menuMinWidth);

        final chevron = AnimatedRotation(
          turns: _isOpen ? 0.5 : 0.0,
          duration: const Duration(milliseconds: 150),
          child: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: widget.compact
                ? (widget.iconSize == 20 ? 18 : widget.iconSize)
                : widget.iconSize,
            color: _isOpen
                ? const Color(0xFF4F46E5)
                : (widget.iconColor ?? hintColor),
          ),
        );

        Widget displayChild;
        if (hasMatch) {
          displayChild = widget.selectedBuilder != null
              ? widget.selectedBuilder!(context, widget.value as T)
              : Text(
                  currentLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (widget.textStyle ??
                          TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: textPrimary,
                          ))
                      .copyWith(
                    color: widget.textStyle?.color ?? textPrimary,
                  ),
                );
        } else if (widget.hint != null) {
          displayChild = widget.hint!;
        } else if (widget.hintText != null) {
          displayChild = Text(
            widget.hintText!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: widget.textStyle?.fontSize ?? 13,
              fontWeight: FontWeight.w400,
              color: hintColor,
            ),
          );
        } else {
          displayChild = Text(
            currentLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.textStyle ??
                TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: textPrimary,
                ),
          );
        }

        return MenuAnchor(
          controller: _controller,
          alignmentOffset: const Offset(0, 4),
          onOpen: () {
            if (mounted && !_isOpen) setState(() => _isOpen = true);
          },
          onClose: () {
            if (mounted && _isOpen) setState(() => _isOpen = false);
          },
          style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(menuBg),
            surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
            elevation: const WidgetStatePropertyAll(8),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(vertical: 6),
            ),
            minimumSize: WidgetStatePropertyAll(Size(menuWidth, 0)),
            maximumSize: WidgetStatePropertyAll(
              Size(
                hasFiniteWidth && widget.isExpanded
                    ? menuWidth
                    : math.max(menuWidth, 340),
                widget.maxMenuHeight,
              ),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: borderSide,
              ),
            ),
          ),
          menuChildren: effectiveItems.map((item) {
            final isSelected = hasMatch && item == widget.value;
            return MenuItemButton(
              onPressed: () {
                widget.onChanged?.call(item);
              },
              style: ButtonStyle(
                backgroundColor: WidgetStatePropertyAll(
                  isSelected ? selectedHighlight : Colors.transparent,
                ),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                minimumSize: WidgetStatePropertyAll(Size(menuWidth, 40)),
              ),
              child: SizedBox(
                width: (menuWidth - 32).clamp(60.0, 2000.0),
                child: widget.itemBuilder != null
                    ? widget.itemBuilder!(context, item, isSelected)
                    : Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.labelBuilder(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFF4F46E5)
                                    : textPrimary,
                              ),
                            ),
                          ),
                          if (isSelected)
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                        ],
                      ),
              ),
            );
          }).toList(),
          builder: (context, controller, child) {
            void toggleMenu() {
              _syncMeasuredWidth();
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            }

            if (widget.compact) {
              return InkWell(
                key: _triggerKey,
                borderRadius: BorderRadius.circular(8),
                onTap: isInteractive ? toggleMenu : null,
                child: Padding(
                  padding: widget.compactPadding ?? EdgeInsets.zero,
                  child: Row(
                    mainAxisSize: hasFiniteWidth && widget.isExpanded
                        ? MainAxisSize.max
                        : MainAxisSize.min,
                    children: [
                      if (hasFiniteWidth && widget.isExpanded)
                        Expanded(child: displayChild)
                      else
                        Flexible(child: displayChild),
                      const SizedBox(width: 4),
                      chevron,
                    ],
                  ),
                ),
              );
            }

            return InkWell(
              key: _triggerKey,
              borderRadius: BorderRadius.circular(8),
              onTap: isInteractive ? toggleMenu : null,
              child: InputDecorator(
                isFocused: _isOpen,
                decoration: baseDecor.copyWith(
                  enabled: isInteractive,
                  suffixIcon: chevron,
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                ),
                child: displayChild,
              ),
            );
          },
        );
      },
    );
  }
}

/// Form-integrated wrapper around [SmartMenuDropdown] supporting validation,
/// `onSaved`, `autovalidateMode`, and automatic error border rendering inside
/// Flutter [Form] widgets.
class SmartMenuDropdownFormField<T> extends FormField<T> {
  final ValueChanged<T?>? onChanged;

  SmartMenuDropdownFormField({
    super.key,
    T? value,
    T? initialValue,
    required List<T> items,
    required String Function(T item) labelBuilder,
    Widget Function(BuildContext context, T item)? selectedBuilder,
    Widget Function(BuildContext context, T item, bool isSelected)? itemBuilder,
    this.onChanged,
    InputDecoration? decoration,
    Widget? hint,
    String? hintText,
    double maxMenuHeight = 300,
    double menuMinWidth = 180,
    super.enabled = true,
    bool isExpanded = true,
    TextStyle? textStyle,
    Color? iconColor,
    super.validator,
    super.onSaved,
    super.autovalidateMode,
  }) : super(
          initialValue: value ?? initialValue,
          builder: (FormFieldState<T> field) {
            final baseDecor = decoration ??
                const InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                );
            final effectiveDecoration = baseDecor.copyWith(
              errorText: field.errorText ?? baseDecor.errorText,
            );
            return SmartMenuDropdown<T>(
              value: field.value,
              items: items,
              labelBuilder: labelBuilder,
              selectedBuilder: selectedBuilder,
              itemBuilder: itemBuilder,
              decoration: effectiveDecoration,
              hint: hint,
              hintText: hintText,
              maxMenuHeight: maxMenuHeight,
              menuMinWidth: menuMinWidth,
              enabled: enabled && onChanged != null,
              isExpanded: isExpanded,
              textStyle: textStyle,
              iconColor: iconColor,
              onChanged: enabled && onChanged != null
                  ? (val) {
                      field.didChange(val);
                      onChanged(val);
                    }
                  : null,
            );
          },
        );

  @override
  FormFieldState<T> createState() => _SmartMenuDropdownFormFieldState<T>();
}

class _SmartMenuDropdownFormFieldState<T> extends FormFieldState<T> {
  @override
  SmartMenuDropdownFormField<T> get widget =>
      super.widget as SmartMenuDropdownFormField<T>;

  @override
  void didUpdateWidget(SmartMenuDropdownFormField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      setValue(widget.initialValue);
    }
  }
}

/// Base entry type for [SmartPopupMenu].
sealed class SmartPopupMenuEntry<T> {
  const SmartPopupMenuEntry();
}

/// Actionable item rendered inside [SmartPopupMenu].
class SmartPopupMenuItem<T> extends SmartPopupMenuEntry<T> {
  final T value;
  final Widget? child;
  final IconData? icon;
  final String? label;
  final Color? color;
  final bool isSelected;
  final FontWeight? fontWeight;

  const SmartPopupMenuItem({
    required this.value,
    this.child,
    this.icon,
    this.label,
    this.color,
    this.isSelected = false,
    this.fontWeight,
  });
}

/// Visual separator inside [SmartPopupMenu].
class SmartPopupMenuDivider<T> extends SmartPopupMenuEntry<T> {
  const SmartPopupMenuDivider();
}

/// Non-clickable header content inside [SmartPopupMenu].
class SmartPopupMenuHeader<T> extends SmartPopupMenuEntry<T> {
  final Widget child;
  const SmartPopupMenuHeader({required this.child});
}

/// Material 3 [MenuAnchor]-based replacement for legacy [PopupMenuButton] so
/// action, branch, unit, and profile menus open cleanly below their trigger
/// without covering the button itself.
class SmartPopupMenu<T> extends StatefulWidget {
  final List<SmartPopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;
  final Widget? child;
  final Widget Function(BuildContext context, bool isOpen)? builder;
  final String? tooltip;
  final double minWidth;
  final double maxWidth;
  final double maxHeight;
  final Offset alignmentOffset;

  const SmartPopupMenu({
    super.key,
    required this.items,
    required this.onSelected,
    this.child,
    this.builder,
    this.tooltip,
    this.minWidth = 200,
    this.maxWidth = 320,
    this.maxHeight = 360,
    this.alignmentOffset = const Offset(0, 6),
  }) : assert(child != null || builder != null);

  @override
  State<SmartPopupMenu<T>> createState() => _SmartPopupMenuState<T>();
}

class _SmartPopupMenuState<T> extends State<SmartPopupMenu<T>> {
  final MenuController _controller = MenuController();
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final menuBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final selectedHighlight =
        const Color(0xFF4F46E5).withValues(alpha: isDark ? 0.22 : 0.08);
    final textPrimary = isDark ? Colors.white70 : const Color(0xFF334155);

    return MenuAnchor(
      controller: _controller,
      alignmentOffset: widget.alignmentOffset,
      onOpen: () {
        if (mounted && !_isOpen) setState(() => _isOpen = true);
      },
      onClose: () {
        if (mounted && _isOpen) setState(() => _isOpen = false);
      },
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(menuBg),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(8),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 6),
        ),
        minimumSize: WidgetStatePropertyAll(Size(widget.minWidth, 0)),
        maximumSize: WidgetStatePropertyAll(
          Size(widget.maxWidth, widget.maxHeight),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: borderColor),
          ),
        ),
      ),
      menuChildren: widget.items.map((entry) {
        switch (entry) {
          case SmartPopupMenuDivider<T>():
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Divider(height: 1, thickness: 1, color: borderColor),
            );
          case SmartPopupMenuHeader<T>():
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: entry.child,
            );
          case SmartPopupMenuItem<T>():
            final itemColor = entry.color ??
                (entry.isSelected
                    ? (isDark
                        ? const Color(0xFFA5B4FC)
                        : const Color(0xFF4F46E5))
                    : textPrimary);
            return MenuItemButton(
              onPressed: () => widget.onSelected(entry.value),
              style: ButtonStyle(
                backgroundColor: WidgetStatePropertyAll(
                  entry.isSelected ? selectedHighlight : Colors.transparent,
                ),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                minimumSize: WidgetStatePropertyAll(Size(widget.minWidth, 38)),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: (widget.minWidth - 28).clamp(80.0, 1000.0),
                  maxWidth: (widget.maxWidth - 28).clamp(120.0, 1000.0),
                ),
                child: entry.child ??
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.icon != null) ...[
                          Icon(entry.icon, size: 17, color: itemColor),
                          const SizedBox(width: 10),
                        ],
                        Flexible(
                          child: Text(
                            entry.label ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: entry.fontWeight ??
                                  (entry.isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500),
                              color: itemColor,
                            ),
                          ),
                        ),
                      ],
                    ),
              ),
            );
        }
      }).toList(),
      builder: (context, controller, _) {
        final trigger = InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
            }
          },
          child: widget.builder != null
              ? widget.builder!(context, _isOpen)
              : widget.child!,
        );
        if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
          return Tooltip(message: widget.tooltip!, child: trigger);
        }
        return trigger;
      },
    );
  }
}
