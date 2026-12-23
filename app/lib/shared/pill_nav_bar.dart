import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// One place in a [PillNavBar].
class PillNavItem {
  const PillNavItem({required this.label, required this.icon, this.selectedIcon});
  final String label;
  final IconData icon;
  final IconData? selectedIcon;
}

/// The floating frosted pill at the foot of every role's app and space: a
/// black capsule behind the chosen icon, the label under it on one line.
/// Five or six places fit a 360 px phone; labels shrink to 11 px (never
/// smaller) and the side margins narrow before a label would wrap.
class PillNavBar extends StatelessWidget {
  const PillNavBar({super.key, required this.items, required this.selected, required this.onSelect});
  final List<PillNavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  static const _radius = 33.0;

  /// The room between the bar's edge and its first and last item.
  static const inner = 4.0;

  /// The label size, letter spacing and side margin that keep every label
  /// on one line: 12, then 11, then 11 set a little tighter with the bar
  /// nearer the screen edge. Never under 11.
  static ({double size, double margin, double spacing}) fit(List<String> labels, double width) {
    double widest(double size, double spacing) {
      var w = 0.0;
      for (final l in labels) {
        final p = TextPainter(
            text: TextSpan(text: l, style: RattilType.navLabel(true, size, spacing: spacing)),
            textDirection: TextDirection.ltr,
            maxLines: 1)
          ..layout();
        if (p.width > w) w = p.width;
        p.dispose();
      }
      return w;
    }

    final n = labels.length;
    for (final (margin, size, spacing) in [
      (14.0, 12.0, 0.0),
      (14.0, 11.0, -0.1),
      (10.0, 11.0, -0.1),
      (6.0, 11.0, -0.1),
      (4.0, 11.0, -0.4),
    ]) {
      final slot = (width - 2 * margin - 2 * inner) / n;
      if (widest(size, spacing) <= slot - 4) return (size: size, margin: margin, spacing: spacing);
    }
    return (size: 11, margin: 4, spacing: -0.4);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final f = fit([for (final i in items) i.label], box.maxWidth);
        final theme = NavigationBarTheme.of(context);
        return SafeArea(
          minimum: EdgeInsets.fromLTRB(f.margin, 0, f.margin, 10),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(_radius)),
              boxShadow: [
                BoxShadow(color: Color(0x1F3C2D1E), blurRadius: 24, offset: Offset(0, 8)),
                BoxShadow(color: Color(0x0F000000), blurRadius: 3, offset: Offset(0, 1)),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_radius),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_radius),
                    border: Border.all(color: RattilColors.glassEdge),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xBFFFFFFF), Color(0x8CFFFFFF)],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: inner),
                    child: MediaQuery.removePadding(
                      context: context,
                      removeBottom: true,
                      child: NavigationBarTheme(
                        data: theme.copyWith(
                          labelTextStyle: WidgetStateProperty.resolveWith(
                              (s) => RattilType.navLabel(s.contains(WidgetState.selected), f.size, spacing: f.spacing)),
                        ),
                        child: NavigationBar(
                          selectedIndex: selected.clamp(0, items.length - 1),
                          animationDuration: const Duration(milliseconds: 320),
                          onDestinationSelected: onSelect,
                          destinations: [
                            for (final i in items)
                              NavigationDestination(
                                icon: Icon(i.icon),
                                selectedIcon: i.selectedIcon == null ? null : Icon(i.selectedIcon),
                                label: i.label,
                                tooltip: '',
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      });
}
