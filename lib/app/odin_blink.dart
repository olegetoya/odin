import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_svg/flutter_svg.dart';

class OdinBlink extends StatefulWidget {
  const OdinBlink({required this.logo, required this.ready, super.key});
  final PictureInfo logo;
  final bool ready;

  @override
  State<OdinBlink> createState() => _OdinBlinkState();
}

class _OdinBlinkState extends State<OdinBlink>
    with SingleTickerProviderStateMixin {
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_frame);
  Duration _previous = Duration.zero;
  static const _logoSize = 108.0;

  @override
  void didUpdateWidget(OdinBlink oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready && !oldWidget.ready) _ticker.start();
  }

  void _frame(Duration elapsed) {
    final delta = elapsed - _previous;
    _previous = elapsed;
    // Keep the lids visible on a cold frame that misses several display ticks.
    _clock.value =
        (_clock.value + delta.inMicroseconds.clamp(0, 34000) / 490000)
            .clamp(0, 1)
            .toDouble();
    if (_clock.value == 1) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: Center(
      child: CustomPaint(
        size: const Size.square(_logoSize),
        painter: _LaunchLogo(widget.logo),
      ),
    ),
    builder: (context, logo) {
      final time = _clock.value;
      if (time >= 1) return const SizedBox.shrink();
      final aperture = switch (time) {
        < .12 => 1.0,
        < .41 => 1 - Curves.easeInOutCubic.transform((time - .12) / .29),
        < .49 => 0.0,
        < .77 => Curves.easeOutCubic.transform((time - .49) / .28),
        _ => 1.0,
      };
      final opacity = time < .77
          ? 1.0
          : 1 - Curves.easeInOut.transform((time - .77) / .23);
      return AbsorbPointer(
        child: BlockSemantics(
          child: Opacity(
            opacity: opacity,
            child: ColoredBox(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                textDirection: TextDirection.ltr,
                children: [
                  logo!,
                  CustomPaint(painter: BlinkLids(aperture, _logoSize)),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _LaunchLogo extends CustomPainter {
  const _LaunchLogo(this.logo);
  final PictureInfo logo;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / logo.size.width, size.height / logo.size.height);
    canvas.drawPicture(logo.picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LaunchLogo oldDelegate) => logo != oldDelegate.logo;
}

class BlinkLids extends CustomPainter {
  const BlinkLids(this.aperture, this.logoSize);
  final double aperture;
  final double logoSize;

  @override
  void paint(Canvas canvas, Size size) {
    final black = Paint()..color = const Color(0xff000000);
    if (aperture <= 0) {
      canvas.drawRect(Offset.zero & size, black);
      return;
    }
    if (aperture >= 1) return;
    final center = size.center(Offset.zero);
    final halfWidth = logoSize * .65;
    final left = center.dx - halfWidth;
    final right = center.dx + halfWidth;
    final upper = center.dy - logoSize * .40 * aperture;
    final lower = center.dy + logoSize * .36 * aperture;
    final upperBow = logoSize * .43 * aperture;
    final lowerBow = logoSize * .46 * aperture;
    canvas.drawPath(
      Path()
        ..moveTo(left, 0)
        ..lineTo(left, upper)
        ..cubicTo(
          center.dx - halfWidth * .6,
          upper - upperBow,
          center.dx + halfWidth * .55,
          upper - upperBow,
          right,
          upper,
        )
        ..lineTo(right, 0)
        ..close(),
      black,
    );
    canvas.drawPath(
      Path()
        ..moveTo(left, size.height)
        ..lineTo(left, lower)
        ..cubicTo(
          center.dx - halfWidth * .65,
          lower + lowerBow,
          center.dx + halfWidth * .55,
          lower + lowerBow,
          right,
          lower,
        )
        ..lineTo(right, size.height)
        ..close(),
      black,
    );
  }

  @override
  bool shouldRepaint(BlinkLids oldDelegate) =>
      aperture != oldDelegate.aperture || logoSize != oldDelegate.logoSize;
}
