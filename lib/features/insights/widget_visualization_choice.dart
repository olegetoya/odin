import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import 'analytics_widget.dart';

extension WidgetViewHint on WidgetView {
  String get hint => switch (this) {
    WidgetView.metric => 'Show one calculated value.',
    WidgetView.line => 'See how a value changes over time.',
    WidgetView.bar => 'Compare values across days, weeks or months.',
    WidgetView.board => 'See daily activity across a long period.',
    WidgetView.distribution => 'See how frequently different values occur.',
    WidgetView.comparison =>
      'Compare statistics with the previous comparable period.',
    WidgetView.goal => 'Track progress towards a target.',
  };
}

class WidgetVisualizationChoice extends StatelessWidget {
  const WidgetVisualizationChoice(
    this.view,
    this.selected,
    this.onTap, {
    super.key,
  });

  final WidgetView view;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final accent = disabled
        ? Color.lerp(context.odin.background, context.odin.secondary, .40)!
        : Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: onTap == null
          ? "${view.label} is unavailable for this source"
          : view.hint,
      child: Semantics(
        selected: selected,
        enabled: !disabled,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            foregroundColor: selected
                ? accent
                : Theme.of(context).colorScheme.onSurface,
            disabledForegroundColor: accent,
            disabledBackgroundColor: Color.lerp(
              context.odin.background,
              context.odin.raised,
              .55,
            ),
            backgroundColor: selected
                ? Color.alphaBlend(
                    accent.withValues(alpha: .12),
                    context.odin.raised,
                  )
                : context.odin.raised,
            side: BorderSide(
              color: disabled
                  ? Color.lerp(
                      context.odin.background,
                      context.odin.border,
                      .55,
                    )!
                  : selected
                  ? accent
                  : context.odin.border,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  height: 34,
                  width: double.infinity,
                  child: view == WidgetView.metric
                      ? Center(
                          child: Text(
                            '128',
                            style: TextStyle(
                              color: accent,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : CustomPaint(
                          painter: _Schematic(
                            view,
                            accent,
                            disabled,
                            context.odin,
                          ),
                        ),
                ),
              ),
              Container(
                constraints: BoxConstraints(
                  minHeight: MediaQuery.textScalerOf(context).scale(12) * 2.4,
                ),
                alignment: Alignment.center,
                child: Text(
                  view.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, height: 1.2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Schematic extends CustomPainter {
  const _Schematic(this.view, this.accent, this.disabled, this.palette);
  final WidgetView view;
  final Color accent;
  final bool disabled;
  final OdinPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    final paint = Paint()..color = accent;
    switch (view) {
      case WidgetView.line:
        final values = view == WidgetView.line
            ? [.75, .42, .62, .2, .48, .12, .29]
            : [.88, .75, .63, .5, .31, .23, .1];
        final path = Path()..moveTo(2, height * values.first);
        for (final (index, value) in values.indexed.skip(1)) {
          path.lineTo(
            2 + (width - 4) * index / (values.length - 1),
            height * value,
          );
        }
        canvas.drawLine(
          Offset(0, height - 1),
          Offset(width, height - 1),
          Paint()
            ..color = disabled ? accent.withValues(alpha: .25) : palette.border,
        );
        canvas.drawPath(
          path,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      case WidgetView.bar:
      case WidgetView.distribution:
        final values = view == WidgetView.bar
            ? [.3, .64, .48, .8, .57, .92, .6]
            : [.14, .35, .63, .9, .68, .38, .13];
        final step = width / values.length;
        for (final (index, value) in values.indexed) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                index * step + step * .14,
                height * (1 - value),
                step * .72,
                height * value,
              ),
              const Radius.circular(1.5),
            ),
            paint,
          );
        }
      case WidgetView.board:
        final columns = view == WidgetView.board ? 12 : 7;
        final cell = (width / columns).clamp(0.0, height / 5);
        for (var index = 0; index < columns * 5; index++) {
          final shade = [
            .18,
            .46,
            .22,
            .76,
            .35,
          ][(index * 7 + index ~/ columns) % 5];
          canvas.drawRect(
            Rect.fromLTWH(
              (width - columns * cell) / 2 + (index % columns) * cell,
              index ~/ columns * cell,
              cell * .76,
              cell * .76,
            ),
            paint..color = accent.withValues(alpha: shade),
          );
        }
      case WidgetView.comparison:
        const columns = 3;
        for (var row = 0; row < 4; row++) {
          for (var column = 0; column < columns; column++) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(
                  column * width / columns,
                  row * 8 + 3,
                  width / columns * (column == 0 ? .77 : .48),
                  2.5,
                ),
                const Radius.circular(1),
              ),
              paint
                ..color = column == 1 || disabled ? accent : palette.secondary,
            );
          }
        }
      case WidgetView.goal:
        final ring = Rect.fromCircle(
          center: Offset(width / 2, height / 2),
          radius: height * .38,
        );
        canvas.drawOval(
          ring,
          Paint()
            ..color = palette.border
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
        canvas.drawArc(
          ring,
          -1.57,
          4.1,
          false,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      case WidgetView.metric:
        break;
    }
  }

  @override
  bool shouldRepaint(_Schematic oldDelegate) =>
      view != oldDelegate.view ||
      accent != oldDelegate.accent ||
      disabled != oldDelegate.disabled ||
      palette != oldDelegate.palette;
}
