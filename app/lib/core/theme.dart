import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

/// Rattil's look: clear frosted glass over a soft, blurred room, with
/// near-black ink, black pill switches and chips, and the Inter font.
class RattilColors {
  /// Text and every "on" control: switches, chips, buttons, the active tab.
  static const ink = Color(0xFF1D1D1F);

  /// Secondary text. Dark enough for 4.5:1 on glass over the room (B-103).
  static const ink2 = Color(0xFF5C5C61);

  /// Tracks, dividers and "off" switches.
  static const track = Color(0x3D787880);

  /// Glass fill (top-left to bottom-right) and its bright edge.
  static const glassTop = Color(0x8CFFFFFF);
  static const glassBottom = Color(0x40FFFFFF);
  static const glassEdge = Color(0xBFFFFFFF);

  /// Status colours, muted so they sit on glass.
  static const good = Color(0xFF2F7D57);
  /// Needs-you marks are charcoal (Style A: no amber).
  static const warn = ink2;
  static const bad = Color(0xFFC4413A);

  // Old brand names still used by a few screens; they now follow the ink.
  static const emerald = ink;
  static const emeraldDark = Color(0xFF000000);
  static const gold = Color(0xFF3A3A3C);
}

const rattilFont = 'Inter';

/// B-102: the page gutter. Headings and cards line up 16 px from the edge.
const pageGutter = 16.0;

/// The one type and control scale. Text styles come from the theme
/// (headlineMedium page title, titleLarge section, titleMedium card title,
/// bodyMedium body, bodySmall meta); these are the sizes behind them.
class RattilType {
  static const double pageTitle = 28;
  static const double section = 17;
  static const double cardTitle = 16;
  static const double body = 15;
  static const double meta = 13;

  /// Every button: 44 high with 18 px icons.
  static const double buttonHeight = 44;
  static const double buttonIcon = 18;

  /// A bottom bar label: never under 11 px, never wrapped.
  static TextStyle navLabel(bool selected, double size, {double? spacing}) => TextStyle(
        fontFamily: rattilFont,
        fontSize: size,
        height: 1.2,
        letterSpacing: spacing ?? (size < 12 ? -0.1 : 0),
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? RattilColors.ink : RattilColors.ink2,
      );
}

/// B-101: the four status styles. Good is only for finished things.
enum PillTone { neutral, warn, bad, good }

/// B-101: the one due rule (QC and office complaints, reports): neutral
/// when more than 24 hours away, warn under 24 hours, bad when overdue.
PillTone dueTone(DateTime due, DateTime now) {
  if (!due.isAfter(now)) return PillTone.bad;
  if (due.difference(now) < const Duration(hours: 24)) return PillTone.warn;
  return PillTone.neutral;
}

/// A small status pill in one of the four styles (B-101).
class StatusPill extends StatelessWidget {
  const StatusPill(this.label, {super.key, this.tone = PillTone.neutral, this.icon});
  final String label;
  final PillTone tone;
  final IconData? icon;

  /// Text colour of each style (at least 4.5:1 on its fill).
  static Color colorOf(PillTone tone) => switch (tone) {
        PillTone.neutral => RattilColors.ink,
        PillTone.warn => RattilColors.ink,
        PillTone.bad => RattilColors.bad,
        PillTone.good => RattilColors.good,
      };

  @override
  Widget build(BuildContext context) {
    final fg = colorOf(tone);
    final neutral = tone == PillTone.neutral;
    // B-276: "needs you" is ink with a dot, never amber.
    final attention = tone == PillTone.warn;
    final fill = neutral
        ? const Color(0xD9FFFFFF)
        : attention
            ? const Color(0x14000000)
            : fg.withValues(alpha: 0.12);
    final border = neutral
        ? Border.all(color: RattilColors.glassEdge)
        : attention
            ? Border.all(color: const Color(0x8C000000), width: 1.2)
            : Border.all(color: fg.withValues(alpha: 0.28));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
        border: border,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null)
          ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)]
        else if (attention)
          ...[const Icon(Icons.circle, size: 7, color: RattilColors.ink), const SizedBox(width: 4)],
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontFamily: rattilFont,
                  color: fg,
                  fontWeight: attention ? FontWeight.w700 : FontWeight.w600,
                  fontSize: 12,
                  height: 1.3)),
        ),
      ]),
    );
  }
}

/// B-102: a page of cards on the 16 px gutter. Cards inside have no side
/// margin, so they line up with the headings.
class GutterList extends StatelessWidget {
  const GutterList({super.key, required this.children, this.top = 12, this.bottom = 24, this.controller});
  final List<Widget> children;
  final double top;
  final double bottom;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(cardTheme: theme.cardTheme.copyWith(margin: const EdgeInsets.symmetric(vertical: 6))),
      child: ListView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(pageGutter, top, pageGutter, bottom),
        children: children,
      ),
    );
  }
}

class RattilTheme {
  static ThemeData light() => _build();

  /// The glass look is a light look; dark mode keeps it so every phone
  /// shows the same app.
  static ThemeData dark() => _build();

  static ThemeData _build() {
    const ink = RattilColors.ink;
    const scheme = ColorScheme.light(
      primary: ink,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFE9E7E3),
      onPrimaryContainer: ink,
      secondary: Color(0xFF3A3A3C),
      onSecondary: Colors.white,
      secondaryContainer: Color(0x99FFFFFF),
      onSecondaryContainer: ink,
      tertiary: Color(0xFF2F7D57),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFDCEFE4),
      onTertiaryContainer: Color(0xFF123A27),
      error: RattilColors.bad,
      onError: Colors.white,
      errorContainer: Color(0xFFF7DCDA),
      onErrorContainer: Color(0xFF5A1612),
      surface: Color(0xFFF7F5F2),
      onSurface: ink,
      onSurfaceVariant: RattilColors.ink2,
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xB3FFFFFF),
      surfaceContainer: Color(0x99FFFFFF),
      surfaceContainerHigh: Color(0xCCFFFFFF),
      surfaceContainerHighest: Color(0xE6FFFFFF),
      outline: Color(0x40000000),
      outlineVariant: Color(0x1F000000),
      inverseSurface: ink,
      onInverseSurface: Colors.white,
      surfaceTint: Colors.transparent,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: rattilFont);
    final t = base.textTheme.apply(bodyColor: ink, displayColor: ink);
    // One type scale for every page (see [RattilType]): page title 28 bold,
    // section heading 17 semibold, card title 16 semibold, body 15 regular,
    // meta 13 regular in ink2. Nothing else is bold.
    const ink2 = RattilColors.ink2;
    final text = t.copyWith(
      headlineLarge: t.headlineLarge?.copyWith(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -0.8, height: 1.15),
      headlineMedium: t.headlineMedium?.copyWith(
          fontSize: RattilType.pageTitle, fontWeight: FontWeight.w700, letterSpacing: -0.6, height: 1.2),
      // Stat-tile numbers and other large figures.
      headlineSmall: t.headlineSmall?.copyWith(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.4, height: 1.2),
      titleLarge: t.titleLarge?.copyWith(fontSize: RattilType.section, fontWeight: FontWeight.w600, letterSpacing: -0.2, height: 1.3),
      titleMedium: t.titleMedium?.copyWith(fontSize: RattilType.cardTitle, fontWeight: FontWeight.w600, letterSpacing: -0.1, height: 1.3),
      titleSmall: t.titleSmall?.copyWith(fontSize: RattilType.body, fontWeight: FontWeight.w600, letterSpacing: 0, height: 1.3),
      // B-102: no letter spacing on body and label text, and a calm line
      // height for reading.
      bodyLarge: t.bodyLarge?.copyWith(fontSize: RattilType.body, fontWeight: FontWeight.w400, letterSpacing: 0, height: 1.4),
      bodyMedium: t.bodyMedium?.copyWith(fontSize: RattilType.body, fontWeight: FontWeight.w400, letterSpacing: 0, height: 1.4),
      bodySmall: t.bodySmall?.copyWith(fontSize: RattilType.meta, color: ink2, letterSpacing: 0, height: 1.35),
      labelLarge: t.labelLarge?.copyWith(fontSize: RattilType.body, fontWeight: FontWeight.w600, letterSpacing: 0),
      labelMedium: t.labelMedium?.copyWith(fontSize: RattilType.meta, fontWeight: FontWeight.w500, letterSpacing: 0),
      // B-103: the smallest text in the app is 11 px (dense table heads).
      labelSmall: t.labelSmall?.copyWith(color: ink2, fontSize: 11, fontWeight: FontWeight.w400, letterSpacing: 0),
    );

    const stadium = StadiumBorder();
    // One button size everywhere: 44 high, 18 px icons, the same gap.
    const pad = EdgeInsets.symmetric(horizontal: 18);
    const minSize = Size(44, RattilType.buttonHeight);
    const label = TextStyle(fontFamily: rattilFont, fontWeight: FontWeight.w600, fontSize: 15, height: 1.2);
    OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: c, width: w),
    );
    Color onWhen(Set<WidgetState> s, Color on, Color off) => s.contains(WidgetState.selected) ? on : off;

    return base.copyWith(
      textTheme: text,
      // The room backdrop (RattilBackdrop) shows through every page.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: const Color(0xFFF7F5F2),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.5),
        iconTheme: const IconThemeData(color: ink),
        actionsIconTheme: const IconThemeData(color: ink),
      ),
      cardTheme: CardThemeData(
        color: const Color(0x8CFFFFFF),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: RattilColors.glassEdge),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      // List rows: a regular 15 px title and a 13 px ink2 line under it.
      listTileTheme: const ListTileThemeData(
        iconColor: ink,
        textColor: ink,
        titleTextStyle: TextStyle(fontFamily: rattilFont, fontSize: RattilType.body, color: ink, height: 1.35),
        subtitleTextStyle: TextStyle(fontFamily: rattilFont, fontSize: RattilType.meta, color: RattilColors.ink2, height: 1.35),
        leadingAndTrailingTextStyle: TextStyle(fontFamily: rattilFont, fontSize: RattilType.meta, color: RattilColors.ink2),
      ),
      dividerTheme: const DividerThemeData(color: Color(0x14000000), thickness: 1, space: 1),
      iconTheme: const IconThemeData(color: ink),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) => onWhen(s, ink, RattilColors.track)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => onWhen(s, ink, Colors.transparent)),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: const BorderSide(color: Color(0x66000000), width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      radioTheme: const RadioThemeData(fillColor: WidgetStatePropertyAll(ink)),
      // Chips are small pills: glass when off, black when on.
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0x8CFFFFFF),
        selectedColor: ink,
        disabledColor: const Color(0x26FFFFFF),
        checkmarkColor: Colors.white,
        secondaryLabelStyle: const TextStyle(fontFamily: rattilFont, fontWeight: FontWeight.w500, color: Colors.white),
        // The chip resolves a state colour, not a state text style: white on
        // a selected (black) chip, ink otherwise.
        labelStyle: TextStyle(
          fontFamily: rattilFont,
          fontSize: RattilType.meta,
          fontWeight: FontWeight.w500,
          color: WidgetStateColor.resolveWith((s) => onWhen(s, Colors.white, ink)),
        ),
        iconTheme: const IconThemeData(size: 16, color: ink),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        side: WidgetStateBorderSide.resolveWith((s) => BorderSide(color: onWhen(s, ink, RattilColors.glassEdge))),
        shape: stadium,
        showCheckmark: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0x33000000),
          shape: stadium,
          padding: pad,
          minimumSize: minSize,
          iconSize: RattilType.buttonIcon,
          textStyle: label,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: stadium,
          padding: pad,
          minimumSize: minSize,
          iconSize: RattilType.buttonIcon,
          textStyle: label,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        // Secondary actions: a light glass pill with a white edge.
        style: OutlinedButton.styleFrom(
          backgroundColor: const Color(0x99FFFFFF),
          foregroundColor: ink,
          side: const BorderSide(color: RattilColors.glassEdge),
          shape: stadium,
          padding: pad,
          minimumSize: minSize,
          iconSize: RattilType.buttonIcon,
          textStyle: label,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          shape: stadium,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: minSize,
          iconSize: RattilType.buttonIcon,
          textStyle: label,
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: StadiumBorder(),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        // B-102: a selected segment is the black fill only, no tick.
        selectedIcon: const SizedBox.shrink(),
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) => onWhen(s, ink, const Color(0x4DFFFFFF))),
          foregroundColor: WidgetStateProperty.resolveWith((s) => onWhen(s, Colors.white, ink)),
          iconColor: WidgetStateProperty.resolveWith((s) => onWhen(s, Colors.white, ink)),
          side: const WidgetStatePropertyAll(BorderSide(color: RattilColors.glassEdge)),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: rattilFont, fontSize: 13, fontWeight: FontWeight.w600)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
          iconSize: const WidgetStatePropertyAll(16),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          visualDensity: const VisualDensity(horizontal: -2, vertical: -1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0x80FFFFFF),
        border: field(RattilColors.glassEdge),
        enabledBorder: field(RattilColors.glassEdge),
        focusedBorder: field(ink, 1.4),
        errorBorder: field(RattilColors.bad),
        focusedErrorBorder: field(RattilColors.bad, 1.4),
        labelStyle: const TextStyle(color: RattilColors.ink2),
        floatingLabelStyle: const TextStyle(color: ink),
      ),
      // The floating pill bar (see PillNavBar): a black capsule behind the
      // chosen icon, the label 5 px under it.
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 62,
        indicatorColor: ink,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelPadding: const EdgeInsets.only(top: 5),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: onWhen(s, Colors.white, ink), size: 21)),
        // B-103: 12 px labels; unselected in ink2 (4.5:1 on the bar).
        labelTextStyle: WidgetStateProperty.resolveWith((s) => RattilType.navLabel(s.contains(WidgetState.selected), 12)),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: ink,
        unselectedLabelColor: RattilColors.ink2,
        indicatorColor: ink,
        dividerColor: Colors.transparent,
        labelStyle: TextStyle(fontFamily: rattilFont, fontWeight: FontWeight.w600),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: ink,
        linearTrackColor: RattilColors.track,
        circularTrackColor: RattilColors.track,
      ),
      badgeTheme: const BadgeThemeData(backgroundColor: ink, textColor: Colors.white),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFFF7F5F2), // solid: no list shows through the text
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: text.titleLarge,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFFF7F5F2),
        surfaceTintColor: Colors.transparent,
        dragHandleColor: Color(0x33000000),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: const Color(0xFFF7F5F2),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: const TextStyle(fontFamily: rattilFont, color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      sliderTheme: const SliderThemeData(activeTrackColor: ink, thumbColor: ink, inactiveTrackColor: RattilColors.track),
      datePickerTheme: const DatePickerThemeData(backgroundColor: Color(0xFFF7F5F2), surfaceTintColor: Colors.transparent),
      timePickerTheme: const TimePickerThemeData(backgroundColor: Color(0xFFF7F5F2)),
    );
  }
}

/// The soft, blurred room that sits behind every page: a bright wall,
/// a window with a tree outside, a warm lamp and a floor. Painted once.
class RattilBackdrop extends StatelessWidget {
  const RattilBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const RepaintBoundary(child: CustomPaint(painter: _RoomPainter())),
      child,
    ],
  );
}

class _RoomPainter extends CustomPainter {
  const _RoomPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF7F5F1), Color(0xFFEDE9E2), Color(0xFFDDD6CB), Color(0xFFCFC6B8)],
          stops: [0, .4, .72, 1],
        ).createShader(rect),
    );
    Paint soft(Color c, double blur) => Paint()
      ..color = c
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    // Window on the right, sky and a tree outside.
    final win = Rect.fromLTWH(w * .62, h * .08, w * .34, h * .36);
    canvas.drawRRect(RRect.fromRectAndRadius(win.inflate(6), const Radius.circular(8)), soft(const Color(0x553B3B3B), 18));
    canvas.drawRect(win, soft(const Color(0xFFD5E6F1), 16));
    canvas.drawCircle(Offset(w * .8, h * .34), w * .17, soft(const Color(0xCC6E9E62), 34));
    // Warm lamp glow, top left.
    canvas.drawCircle(Offset(w * .18, h * .2), w * .16, soft(const Color(0x55E7C08A), 50));
    // Counter and sofa shapes.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-w * .05, h * .56, w * .5, h * .14), const Radius.circular(10)),
      soft(const Color(0x66F6F2EC), 24),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * .55, h * .64, w * .5, h * .09), const Radius.circular(30)),
      soft(const Color(0x55E9E2D7), 24),
    );
    // A light wash so text on glass always reads.
    canvas.drawRect(rect, Paint()..color = const Color(0x1FFFFFFF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A frosted glass panel: blurs what is behind it, with a bright edge.
/// Used for floating bars and hero cards; plain Cards already look glassy.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 24, this.blur = 18, this.margin});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: const [BoxShadow(color: Color(0x24503C28), blurRadius: 30, offset: Offset(0, 10))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              border: Border.all(color: RattilColors.glassEdge),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [RattilColors.glassTop, RattilColors.glassBottom],
              ),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// A small frosted pill for moving between spaces ("‹ Home", "Quran &
/// Dhikr", "‹ Back to work"): translucent white, a white edge, ink text.
class GlassPill extends StatelessWidget {
  const GlassPill({super.key, required this.label, required this.onTap, this.icon, this.back = false, this.tooltip, this.strong = false});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  /// Shows a "‹" before the label.
  final bool back;
  final String? tooltip;

  /// Black and a little taller: the way Home, easy to find on every page.
  final bool strong;

  static const height = 40.0;

  @override
  Widget build(BuildContext context) {
    final h = strong ? 44.0 : height;
    final fg = strong ? Colors.white : RattilColors.ink;
    final pill = Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(h / 2)),
          boxShadow: const [BoxShadow(color: Color(0x14503C28), blurRadius: 12, offset: Offset(0, 3))],
        ),
        child: Material(
        color: strong ? RattilColors.ink : const Color(0xB3FFFFFF),
        shape: StadiumBorder(side: BorderSide(color: strong ? RattilColors.ink : RattilColors.glassEdge)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: h,
            child: Padding(
              padding: EdgeInsets.fromLTRB(strong ? 12 : (back ? 10 : 14), 0, strong ? 18 : 16, 0),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (back) Icon(strong ? Icons.home_rounded : Icons.chevron_left, size: strong ? 22 : 20, color: fg),
                if (back && strong) const SizedBox(width: 6),
                if (icon != null) ...[Icon(icon, size: RattilType.buttonIcon, color: fg), const SizedBox(width: 6)],
                Flexible(
                  child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: rattilFont, fontSize: strong ? 15 : 14, fontWeight: strong ? FontWeight.w700 : FontWeight.w600, color: fg, height: 1.2)),
                ),
              ]),
            ),
          ),
        ),
      ),
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip, child: pill);
  }
}

/// The large title at the top of a page (28 bold, ink), with at most one
/// short helper line under it.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.helper, this.padding = const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 8)});
  final String title;
  final String? helper;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: text.headlineMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
        if (helper != null) Text(helper!, style: text.bodySmall),
      ]),
    );
  }
}
