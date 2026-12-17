import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance_preferences.dart';

class OdinBlink extends StatefulWidget {
  const OdinBlink({
    required this.logo,
    required this.ready,
    required this.appearance,
    this.reduceMotion = false,
    super.key,
  });

  final PictureInfo logo;
  final bool ready;
  final OdinAppearance appearance;
  final bool reduceMotion;

  @override
  State<OdinBlink> createState() => _OdinBlinkState();
}

class _OdinBlinkState extends State<OdinBlink>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _advance();
  }

  @override
  void didUpdateWidget(OdinBlink oldWidget) {
    super.didUpdateWidget(oldWidget);
    _advance();
  }

  void _advance() {
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) || widget.reduceMotion;
    if (!widget.ready || _clock.value == 1) return;
    if (reduceMotion) {
      _clock.value = 1;
    } else if (!_clock.isAnimating) {
      _clock.forward();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: AbsorbPointer(
      child: BlockSemantics(
        child: ColoredBox(
          color: widget.appearance.palette.background,
          child: Center(
            child: RepaintBoundary(
              child: CustomPaint(
                size: const Size.square(108),
                painter: _LaunchEye(
                  _clock,
                  widget.logo,
                  widget.appearance.accent,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    builder: (context, splash) =>
        _clock.value == 1 ? const SizedBox.shrink() : splash!,
  );
}

class _LaunchEye extends CustomPainter {
  _LaunchEye(this.clock, this.logo, this.accent) : super(repaint: clock);

  final Animation<double> clock;
  final PictureInfo logo;
  final Color accent;

  double get _openness {
    const closedAt = 75 / 300;
    const opensAt = 175 / 300;
    final progress = clock.value;
    if (progress < closedAt) {
      return 1 - math.pow(progress / closedAt, 1.5).toDouble();
    }
    if (progress <= opensAt) return 0;
    final t = (progress - opensAt) / (1 - opensAt);
    return 1 - math.pow(1 - t, 2.2).toDouble();
  }

  Path _outline(double radius, double upper, double lower) => Path()
    ..moveTo(-radius, 0)
    ..arcTo(
      Rect.fromLTRB(-radius, -upper, radius, upper),
      math.pi,
      math.pi,
      false,
    )
    ..arcTo(Rect.fromLTRB(-radius, -lower, radius, lower), 0, math.pi, false)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final q = _openness;
    if (q <= 0) return;

    canvas.save();
    if (q == 1) {
      // Use the asset itself for the exact resting frame.
      canvas.scale(
        size.width / logo.size.width,
        size.height / logo.size.height,
      );
      canvas.drawPicture(logo.picture);
    } else {
      canvas.scale(size.width / 112, size.height / 112);
      canvas.translate(56, 56);
      canvas.rotate(-43 * math.pi / 180);
      canvas.scale(.82);

      final a = math.pow(q, 1.25).toDouble();
      final b = math.pow(q, .88).toDouble();
      final p = math.pow(q, 1.65).toDouble();
      final fill = Paint()..color = accent;
      final stroke = Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * math.min(1, q / .18);

      canvas.drawPath(
        _outline(
          25,
          25 * math.pow(a, 1.65).toDouble(),
          25 * math.pow(b, 1.65).toDouble(),
        ),
        stroke,
      );
      canvas.drawPath(_outline(43, 15 * a, 15 * b), stroke);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: 14 * math.pow(q, .7).toDouble(),
          height: 14 * p,
        ),
        fill,
      );
      canvas.drawCircle(Offset(39.574, -1.382 * a), 4.3 * q, fill);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LaunchEye oldDelegate) =>
      clock != oldDelegate.clock ||
      logo != oldDelegate.logo ||
      accent != oldDelegate.accent;
}
