import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// A thin dial ring: a pale track and an ink arc from the top, clockwise,
/// for [progress] (0 to 1), with [child] in a frosted centre.
class DialRing extends StatelessWidget {
  const DialRing({super.key, required this.progress, required this.size, this.stroke = 3, this.color = RattilColors.ink, this.child});
  final double progress;
  final double size;
  final double stroke;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _RingPainter(progress.clamp(0, 1).toDouble(), stroke, color),
      child: Padding(
        padding: EdgeInsets.all(stroke + size * .07),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0x73FFFFFF),
            border: Border.all(color: RattilColors.glassEdge),
          ),
          child: Center(child: child),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.progress, this.stroke, this.color);
  final double progress;
  final double stroke;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = RattilColors.track;
    canvas.drawOval(rect, track);
    if (progress <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * progress, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.color != color || old.stroke != stroke;
}

/// A switch for a black (inverted) row: white track, ink thumb.
class InverseSwitch extends StatelessWidget {
  const InverseSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Switch(
    value: value,
    onChanged: onChanged,
    thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? RattilColors.ink : Colors.white),
    trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : const Color(0x55FFFFFF)),
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  );
}

/// A pill choice: black with white text when chosen, clear glass otherwise.
/// (Sets the label colour itself, so the chosen label is never ink on ink.)
class PillChoice extends StatelessWidget {
  const PillChoice({super.key, required this.label, required this.selected, required this.onSelected});
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onSelected(),
    labelStyle: TextStyle(fontFamily: rattilFont, fontWeight: FontWeight.w600, color: selected ? Colors.white : RattilColors.ink),
  );
}
