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

  /// The label size and side margin that keep every label on one line.
  static ({double size, double margin}) fit(List<String> labels, double width) {
    double widest(double size) {
      var w = 0.0;
      for (final l in labels) {
        final p = TextPainter(text: TextSpan(text: l, style: RattilType.navLabel(true, size)), textDirection: TextDirection.ltr, maxLines: 1)
          ..layout();
        if (p.width > w) w = p.width;
        p.dispose();
      }
      return w;
    }

    final n = labels.length;
    for (final margin in [14.0, 10.0, 6.0]) {
      final slot = (width - 2 * margin - 8) / n;
      for (final size in [12.0, 11.0]) {
        if (widest(size) <= slot - 4) return (size: size, margin: margin);
      }
    }
    return (size: 11, margin: 6);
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
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: MediaQuery.removePadding(
                      context: context,
                      removeBottom: true,
                      child: NavigationBarTheme(
                        data: theme.copyWith(
                          labelTextStyle: WidgetStateProperty.resolveWith(
                              (s) => RattilType.navLabel(s.contains(WidgetState.selected), f.size)),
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
