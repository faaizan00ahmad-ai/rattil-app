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
/// smaller) and the side margins narrow before a label would wrap. The bar
/// follows the phone's text size up to 1.15x (B-280) and measures its labels
/// at that size; if they do not fit even at 11 px it steps their text size
/// down towards 1x, and only below that does just the chosen label show.
class PillNavBar extends StatelessWidget {
  const PillNavBar({super.key, required this.items, required this.selected, required this.onSelect});
  final List<PillNavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  static const _radius = 33.0;

  /// The room between the bar's edge and its first and last item.
  static const inner = 4.0;

  /// The largest text scale the bar's labels follow (B-280).
  static const maxTextScale = 1.15;

  /// The smaller text sizes the labels try when they do not fit at the
  /// phone's own; under all of them only the chosen label shows.
  static const stepDown = [1.1, 1.05, 1.0];

  /// The label size, letter spacing and side margin that keep every label
  /// on one line: 12, then 11, then 11 set a little tighter with the bar
  /// nearer the screen edge. Never under 11. Measured with [textScaler], the
  /// text size the bar draws at; [fits] is false when even the last try is
  /// too wide (then only the chosen label shows).
  static ({double size, double margin, double spacing, bool fits}) fit(List<String> labels, double width,
      {TextScaler textScaler = TextScaler.noScaling}) {
    double widest(double size, double spacing) {
      var w = 0.0;
      for (final l in labels) {
        final p = TextPainter(
            text: TextSpan(text: l, style: RattilType.navLabel(true, size, spacing: spacing)),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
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
      if (widest(size, spacing) <= slot - 4) return (size: size, margin: margin, spacing: spacing, fits: true);
    }
    return (size: 11, margin: 4, spacing: -0.4, fits: false);
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxTextScale,
      child: LayoutBuilder(builder: (context, box) {
        final labels = [for (final i in items) i.label];
        // Measured at the size drawn: the phone's text size, clamped above.
        final phone = MediaQuery.textScalerOf(context);
        var scaler = phone;
        var f = fit(labels, box.maxWidth, textScaler: phone);
        // Too wide even at 11 px: step the labels' text size down towards
        // 1x before hiding any label, so words stay whole and readable.
        for (final k in stepDown) {
          if (f.fits || k >= phone.scale(1)) continue;
          final next = fit(labels, box.maxWidth, textScaler: TextScaler.linear(k));
          if (next.fits) (scaler, f) = (TextScaler.linear(k), next);
        }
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
                    child: MediaQuery(
                      data: MediaQuery.of(context).removePadding(removeBottom: true).copyWith(textScaler: scaler),
                      child: NavigationBarTheme(
                        data: theme.copyWith(
                          labelTextStyle: WidgetStateProperty.resolveWith(
                              (s) => RattilType.navLabel(s.contains(WidgetState.selected), f.size, spacing: f.spacing)),
                        ),
                        child: NavigationBar(
                          selectedIndex: selected.clamp(0, items.length - 1),
                          animationDuration: const Duration(milliseconds: 320),
                          onDestinationSelected: onSelect,
                          labelBehavior: f.fits ? null : NavigationDestinationLabelBehavior.onlyShowSelected,
                          destinations: [
                            for (final i in items)
                              _OneLineDestination(
                                icon: Icon(i.icon),
                                selectedIcon: i.selectedIcon == null ? null : Icon(i.selectedIcon),
                                label: i.label,
                                overflow: f.fits ? TextOverflow.clip : TextOverflow.visible,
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
      }));
}

/// A [NavigationDestination] whose label never wraps and is never cut with
/// "…" (B-280). When only the chosen label shows ([overflow] visible), a
/// label too wide for its place may run into its hidden neighbours' room.
class _OneLineDestination extends NavigationDestination {
  const _OneLineDestination({required super.icon, super.selectedIcon, required super.label, required this.overflow})
      : super(tooltip: '');
  final TextOverflow overflow;

  @override
  Widget build(BuildContext context) =>
      DefaultTextStyle.merge(maxLines: 1, softWrap: false, overflow: overflow, child: super.build(context));
}
