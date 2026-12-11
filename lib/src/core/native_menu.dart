import 'package:flutter/material.dart';

import 'fallback_style.dart';
import 'native_icon.dart';

/// An item in a native `UIMenu`, opened by tapping a button that has a
/// `menu` (e.g. `NativeComposerButton.menu`, `NativeBarButton.menu`).
///
/// On iOS 26 the menu is UIKit's own: it grows out of the button in Liquid
/// Glass and dismisses natively. Elsewhere a Flutter replica opens at the
/// button with iOS metrics: 250 pt wide, 14 pt radius, 44 pt rows, the title
/// leading and the icon trailing.
@immutable
class NativeMenuItem {
  const NativeMenuItem({
    required this.title,
    this.subtitle,
    this.icon,
    this.onSelected,
    this.destructive = false,
    this.checked = false,
    this.enabled = true,
    this.iconSize,
    this.iconColor,
  }) : isDivider = false,
       isSection = false,
       children = null;

  /// A submenu: a row [title] that opens [children], as UIKit's nested
  /// `UIMenu` does.
  const NativeMenuItem.submenu({
    required this.title,
    required List<NativeMenuItem> this.children,
    this.subtitle,
    this.icon,
    this.destructive = false,
    this.enabled = true,
    this.iconSize,
    this.iconColor,
  }) : isDivider = false,
       isSection = false,
       onSelected = null,
       checked = false;

  /// A section of [children] inline in the menu, set apart from the items
  /// around it and headed by [title] where given, as UIKit's inline `UIMenu`.
  const NativeMenuItem.section({
    required List<NativeMenuItem> this.children,
    String? title,
  }) : title = title ?? '',
       isDivider = false,
       isSection = true,
       subtitle = null,
       icon = null,
       onSelected = null,
       destructive = false,
       checked = false,
       enabled = true,
       iconSize = null,
       iconColor = null;

  /// Separates the items before it from those after, as UIKit's inline menu
  /// sections do.
  const NativeMenuItem.divider()
    : title = '',
      subtitle = null,
      icon = null,
      onSelected = null,
      destructive = false,
      checked = false,
      enabled = true,
      iconSize = null,
      iconColor = null,
      isDivider = true,
      isSection = false,
      children = null;

  final String title;

  /// A second, smaller line under [title].
  final String? subtitle;
  final NativeIcon? icon;
  final VoidCallback? onSelected;

  /// Shown in red, for actions like Delete.
  final bool destructive;

  /// Shows a checkmark, as UIKit does for an action whose state is on — the
  /// current choice in a picker-style menu.
  final bool checked;

  /// False shows the item dimmed; it can't be picked.
  final bool enabled;

  /// Side of [icon] in points, for images and glyphs; null uses the menu's
  /// 20. SF Symbols keep the menu's own symbol size.
  final double? iconSize;

  /// The colour [icon] is drawn in; null for the menu's own (the label's,
  /// or red for a destructive item).
  final Color? iconColor;

  final bool isDivider;

  /// Whether this is a [NativeMenuItem.section].
  final bool isSection;

  /// A submenu's or a section's items; null for an action or a divider.
  final List<NativeMenuItem>? children;

  Map<String, Object?> encode() => isDivider
      ? {'divider': true}
      : {
          'title': title,
          'icon': icon?.encode(),
          'destructive': destructive,
          if (subtitle != null) 'subtitle': subtitle,
          if (checked) 'checked': true,
          if (!enabled) 'enabled': false,
          if (iconSize != null) 'iconSize': iconSize,
          if (iconColor != null) 'iconColor': iconColor!.toARGB32(),
          if (isSection) 'section': true,
          if (children case final children?)
            'children': [for (final item in children) item.encode()],
        };

  /// Every item of [menu], depth-first: each item, then a submenu's or a
  /// section's children. A picked item is reported by its place here, which
  /// for a menu without submenus or sections is its index in [menu].
  static List<NativeMenuItem> flatten(List<NativeMenuItem> menu) => [
    for (final item in menu) ...[
      item,
      if (item.children case final children?) ...flatten(children),
    ],
  ];

  /// The item of [menu] picked as [index] (see [flatten]), or null.
  static NativeMenuItem? at(List<NativeMenuItem>? menu, int index) {
    if (menu == null || index < 0) return null;
    final all = flatten(menu);
    return index < all.length ? all[index] : null;
  }
}

/// Encodes [menu] and registers each item's callback in [handlers] under
/// `"<id>.menu<i>"`, the id the native side reports when it's picked: `i`
/// is the item's place in [NativeMenuItem.flatten], its index for a menu
/// without submenus or sections.
List<Map<String, Object?>>? encodeMenu(String id, List<NativeMenuItem>? menu, Map<String, VoidCallback?> handlers) {
  if (menu == null || menu.isEmpty) return null;
  for (final (i, item) in NativeMenuItem.flatten(menu).indexed) {
    handlers['$id.menu$i'] = item.onSelected;
  }
  return [for (final item in menu) item.encode()];
}

/// Opens the Flutter replica of a native menu next to the widget at [context].
///
/// Like UIKit: 250 pt wide, aligned to the button's leading edge (its
/// trailing edge for a button in the trailing half), below it (above it in
/// the lower half of the screen), an opaque surface, and dividers drawn as
/// the thin section bands between groups.
Future<void> showFallbackMenu(BuildContext context, List<NativeMenuItem> items, {String? title}) async {
  // The replica has no submenus: a submenu's and a section's items show
  // inline, set apart as a section; a pick is reported as the native menu
  // reports it ([NativeMenuItem.flatten]).
  final menu = items;
  final all = NativeMenuItem.flatten(menu);
  items = _inline(menu);
  int indexOf(NativeMenuItem item) => all.indexWhere((other) => identical(other, item));
  const width = 250.0;
  const rowHeight = 44.0;
  const subtitledRowHeight = 58.0;
  const sectionGap = 8.0;
  const titleHeight = 36.0;
  final box = context.findRenderObject()! as RenderBox;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final rect = Rect.fromPoints(
    box.localToGlobal(Offset.zero, ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  final style = VeneerFallbackStyle.of(context);
  final screen = overlay.size;
  final above = rect.center.dy > screen.height / 2;
  double heightOf(NativeMenuItem item) =>
      item.isDivider ? sectionGap : (item.subtitle == null ? rowHeight : subtitledRowHeight);
  final height = items.fold<double>(title == null ? 0 : titleHeight, (sum, item) => sum + heightOf(item));
  // UIKit indents every row when any of them carries a checkmark.
  final hasChecks = items.any((item) => item.checked);
  final top = above ? rect.top - height - 8 : rect.bottom + 8;
  final trailing = rect.center.dx > screen.width / 2;
  final left = (trailing ? rect.right - width : rect.left).clamp(8.0, screen.width - width - 8);
  // Glass-like surfaces may be translucent; a menu over content needs its
  // own opaque backing (iOS blurs, which showMenu can't).
  final surface = Color.alphaBlend(style.surface, Theme.of(context).scaffoldBackgroundColor);
  final band = Color.alphaBlend(style.border, Color.alphaBlend(Colors.black.withValues(alpha: 0.12), surface));
  final picked = await showMenu<int>(
    context: context,
    position: RelativeRect.fromLTRB(left, top, screen.width - left - width, screen.height - top - height),
    color: surface,
    elevation: 12,
    menuPadding: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints.tightFor(width: width),
    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
    items: [
      if (title != null) _MenuTitle(title: title, color: style.secondaryLabel, height: titleHeight),
      for (final item in items)
        if (item.isDivider)
          _MenuSectionGap(color: band, height: sectionGap)
        else
          PopupMenuItem<int>(
            value: indexOf(item),
            enabled: item.enabled,
            height: heightOf(item),
            padding: EdgeInsets.only(left: hasChecks ? 8 : 16, right: 16),
            child: _FallbackMenuRow(item: item, style: style, hasChecks: hasChecks),
          ),
    ],
  );
  if (picked != null) NativeMenuItem.at(menu, picked)?.onSelected?.call();
}

/// [menu] with each submenu's and section's items inline, between dividers.
List<NativeMenuItem> _inline(List<NativeMenuItem> menu) {
  final rows = <NativeMenuItem>[];
  void divide() {
    if (rows.isNotEmpty && !rows.last.isDivider) rows.add(const NativeMenuItem.divider());
  }

  void add(List<NativeMenuItem> items) {
    for (final item in items) {
      if (item.children case final children?) {
        divide();
        add(children);
        divide();
      } else {
        rows.add(item);
      }
    }
  }

  add(menu);
  while (rows.isNotEmpty && rows.last.isDivider) {
    rows.removeLast();
  }
  return rows;
}

class _FallbackMenuRow extends StatelessWidget {
  const _FallbackMenuRow({required this.item, required this.style, required this.hasChecks});

  final NativeMenuItem item;
  final VeneerFallbackStyle style;
  final bool hasChecks;

  @override
  Widget build(BuildContext context) {
    final color = !item.enabled ? style.disabled : (item.destructive ? style.badge : style.label);
    return Row(
      children: [
        if (hasChecks) SizedBox(width: 26, child: item.checked ? Icon(Icons.check, size: 17, color: color) : null),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, color: color),
              ),
              if (item.subtitle case final subtitle?)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: item.enabled ? style.secondaryLabel : style.disabled),
                ),
            ],
          ),
        ),
        if (item.icon case final icon?) NativeIconView(icon, size: item.iconSize ?? 20, color: item.iconColor ?? color),
      ],
    );
  }
}

/// A menu's title, as UIKit draws it above the items.
class _MenuTitle extends PopupMenuEntry<int> {
  const _MenuTitle({required this.title, required this.color, required this.height});

  final String title;
  final Color color;

  @override
  final double height;

  @override
  bool represents(int? value) => false;

  @override
  State<_MenuTitle> createState() => _MenuTitleState();
}

class _MenuTitleState extends State<_MenuTitle> {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: widget.color),
        ),
      ),
    ),
  );
}

/// The band between menu sections.
class _MenuSectionGap extends PopupMenuEntry<int> {
  const _MenuSectionGap({required this.color, required this.height});

  final Color color;

  @override
  final double height;

  @override
  bool represents(int? value) => false;

  @override
  State<_MenuSectionGap> createState() => _MenuSectionGapState();
}

class _MenuSectionGapState extends State<_MenuSectionGap> {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: ColoredBox(color: widget.color),
  );
}
