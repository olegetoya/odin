import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import 'habit_progress.dart';

class HabitPresentation extends InheritedWidget {
  const HabitPresentation({
    required this.classic,
    required this.haptics,
    required super.child,
    super.key,
  });

  final bool classic;
  final bool haptics;

  static HabitPresentation? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HabitPresentation>();

  @override
  bool updateShouldNotify(HabitPresentation oldWidget) =>
      classic != oldWidget.classic || haptics != oldWidget.haptics;
}

class StreakDisplay extends StatefulWidget {
  const StreakDisplay({
    required this.progress,
    required this.weekly,
    required this.pulse,
    this.large = false,
    super.key,
  });
  final HabitProgress progress;
  final bool weekly;
  final int pulse;
  final bool large;

  @override
  State<StreakDisplay> createState() => _StreakDisplayState();
}

class _StreakDisplayState extends State<StreakDisplay>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
    value: 1,
  );

  bool get _animate =>
      !MediaQuery.disableAnimationsOf(context) &&
      HabitPresentation.of(context)?.classic != true;

  @override
  void didUpdateWidget(StreakDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_animate && oldWidget.pulse != widget.pulse) _motion.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_animate) _motion.value = 1;
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final StreakDisplay(:progress, :weekly) = widget;
    final unit = weekly ? 'weeks' : 'days';
    final label = 'Streak ${progress.current} $unit';
    final theme = Theme.of(context);
    final classic = HabitPresentation.of(context)?.classic == true;
    final accent = theme.colorScheme.primary;
    final color = progress.current == 0 ? context.odin.secondary : accent;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            if (classic)
              Icon(
                Icons.local_fire_department_outlined,
                size: widget.large ? 30 : 19,
                color: color,
              )
            else
              RepaintBoundary(
                child: CustomPaint(
                  size: widget.large ? const Size(30, 34) : const Size(25, 30),
                  painter: StreakFlamePainter(
                    color: accent,
                    streak: progress.current,
                    weekly: weekly,
                    motion: _motion,
                    palette: context.odin,
                  ),
                ),
              ),
            Text(
              '${progress.current}',
              style:
                  (widget.large
                          ? theme.textTheme.headlineSmall
                          : classic
                          ? theme.textTheme.bodyMedium
                          : theme.textTheme.titleMedium)
                      ?.copyWith(fontWeight: FontWeight.w700, color: color),
            ),
            if (widget.large)
              Flexible(
                child: Text(
                  unit,
                  style: TextStyle(color: context.odin.secondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class StreakFlamePainter extends CustomPainter {
  StreakFlamePainter({
    required this.color,
    required this.streak,
    required this.weekly,
    required this.motion,
    this.palette = OdinPalette.dark,
  }) : super(repaint: motion);

  final Color color;
  final int streak;
  final bool weekly;
  final Animation<double> motion;
  final OdinPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 40, size.height / 48);
    final t = motion.value;
    final envelope = math.sin(math.pi * t) * (1 - .4 * t);
    final curl = envelope * math.sin(t * math.pi * 3);
    final sway = envelope * math.sin(t * math.pi * 4.5);
    // Daily anchors are roughly 3, 14 and 60 days; weekly anchors are
    // roughly 2, 6 and 20 weeks. Interpolate continuously between them.
    final strength =
        (math.log(1 + streak / (weekly ? 1.4 : 3.5)) /
                math.log(weekly ? 15 : 18))
            .clamp(0.0, 1.0)
            .toDouble();
    final live = streak > 0;
    final tip = live ? 13 - 9 * strength - 5 * envelope : 15.0;
    final lean = 22 + 2.5 * strength + 3.8 * curl;
    final flank = 28 + 3 * strength + 2 * sway;
    final silhouette = Path()
      ..moveTo(20, 42)
      ..cubicTo(10, 42, 6, 36, 8, 29)
      ..cubicTo(9, 25, 13 - 2 * sway, 22, 12 - 2 * sway, 17)
      ..cubicTo(17, 20, 17, 24, 16, 27)
      ..cubicTo(23 + curl, 22, lean - 4, tip + 7, lean, tip)
      ..cubicTo(lean + 1, tip + 8, flank + 4, 17, flank, 27 - 2 * curl)
      ..cubicTo(flank + 5, 25, flank + 6, 30, flank + 4, 35)
      ..cubicTo(31, 40, 26, 43, 20, 42)
      ..close();
    if (!live) {
      canvas.drawPath(
        silhouette,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15
          ..color = palette.secondary.withValues(alpha: .52),
      );
      canvas.drawOval(
        const Rect.fromLTWH(16, 38, 8, 2),
        Paint()..color = palette.secondary.withValues(alpha: .28),
      );
      if (envelope < .01) {
        canvas.restore();
        return;
      }
      canvas.saveLayer(
        const Rect.fromLTWH(0, 0, 40, 48),
        Paint()..color = Colors.white.withValues(alpha: envelope),
      );
    }
    final light = Color.lerp(color, Colors.white, .62)!;
    final edge = Color.lerp(
      color,
      palette.isLight ? palette.text : const Color(0xff14151e),
      .24,
    )!;
    final glowBounds = Rect.fromCenter(
      center: const Offset(20, 30),
      width: 40,
      height: 36,
    );
    canvas.drawOval(
      glowBounds,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: .18 + .19 * strength + .20 * envelope),
            color.withValues(alpha: 0),
          ],
        ).createShader(glowBounds),
    );
    canvas.drawPath(
      silhouette,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [edge, color, Color.lerp(color, Colors.white, .22)!],
          stops: const [0, .54, 1],
        ).createShader(const Rect.fromLTWH(7, 4, 28, 38)),
    );
    final fold = Path()
      ..moveTo(19, 40)
      ..cubicTo(13, 38, 13, 34, 17, 29)
      ..cubicTo(21 + sway, 25, 23 + curl, tip + 13, 23 + curl, tip + 10)
      ..cubicTo(28 + curl, 22, 25, 29, 27, 31)
      ..cubicTo(31, 37, 25, 41, 19, 40)
      ..close();
    canvas.drawPath(
      fold,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            light,
            light.withValues(alpha: .48),
            color.withValues(alpha: .1),
          ],
        ).createShader(Rect.fromLTRB(13, tip + 10, 31, 41)),
    );
    final core = Path()
      ..moveTo(19, 40)
      ..cubicTo(16.5, 38, 19, 34, 22 + .7 * sway, 30 - 2 * envelope)
      ..cubicTo(22, 34, 26, 35, 24, 38)
      ..quadraticBezierTo(22, 41, 19, 40);
    canvas.drawPath(
      core,
      Paint()..color = Color.lerp(light, Colors.white, .46 + .15 * envelope)!,
    );
    if (!live) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(StreakFlamePainter oldDelegate) =>
      palette != oldDelegate.palette ||
      color != oldDelegate.color ||
      streak != oldDelegate.streak ||
      weekly != oldDelegate.weekly ||
      motion != oldDelegate.motion;
}
