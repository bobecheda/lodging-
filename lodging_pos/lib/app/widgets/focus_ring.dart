import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// The keyboard focus ring (docs/ui-redesign-brief.md, "Shell states"): a
/// 2 px marine ring drawn 2 px outside [child] while it, or a control
/// inside it, has keyboard focus. Only for the keyboard (Tab key): a mouse
/// click never shows it. Painted outside the child's box, so no parent may
/// clip it.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.child,
    required this.radius,
    this.onMarine = false,
    this.area,
  });

  final Widget child;

  /// The part of the control the ring goes round, from its size (the
  /// phone tab's pill, not the whole tab); null for all of it.
  final Rect Function(Size size)? area;

  /// The control is solid marine (the active tab's pill): a 2 px white
  /// ring hugs it inside the marine one, so the focus still shows
  /// (brief, "Bars in light blue").
  final bool onMarine;

  /// The control's own corner radius; the ring follows it, 2 px out.
  final double radius;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  var _focused = false;
  var _keyboard =
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onMode);
    super.dispose();
  }

  void _onMode(FocusHighlightMode mode) {
    final keyboard = mode == FocusHighlightMode.traditional;
    if (keyboard != _keyboard) setState(() => _keyboard = keyboard);
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: CustomPaint(
        foregroundPainter: FocusRingPainter(
          show: _focused && _keyboard,
          radius: widget.radius,
          color: c.marine,
          inner: widget.onMarine ? c.white : null,
          area: widget.area,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Paints the ring; public so tests can tell whether it shows.
class FocusRingPainter extends CustomPainter {
  const FocusRingPainter({
    required this.show,
    required this.radius,
    required this.color,
    this.inner,
    this.area,
  });

  final bool show;
  final double radius;
  final Color color;

  /// The ring inside [color], against the control's own edge; null for
  /// none.
  final Color? inner;

  /// See [FocusRing.area].
  final Rect Function(Size size)? area;

  @override
  void paint(Canvas canvas, Size size) {
    if (!show) return;
    const out = Sizes.focusGap + Sizes.focusRing / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (area?.call(size) ?? Offset.zero & size).inflate(out),
        Radius.circular(radius + out),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = Sizes.focusRing
        ..color = color,
    );
    if (inner case final inner?) {
      // In the gap, so the marine ring sits on white, not on marine.
      const half = Sizes.focusGap / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (area?.call(size) ?? Offset.zero & size).inflate(half),
          Radius.circular(radius + half),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = Sizes.focusGap
          ..color = inner,
      );
    }
  }

  @override
  bool shouldRepaint(FocusRingPainter old) =>
      old.show != show ||
      old.radius != radius ||
      old.color != color ||
      old.inner != inner ||
      old.area != area;
}
