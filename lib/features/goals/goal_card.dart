import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../insights/analytics_panels.dart' show spanLabel;
import '../../app/obsidian.dart';
import '../../app/adaptive_card_layout.dart';
import '../insights/analytics_widget.dart';
import '../insights/analytics_widget_card.dart' show formatWidgetValue;
import '../insights/charts.dart';
import '../insights/statistics.dart';
import '../trackers/tracker.dart';
import 'goal.dart';

class GoalCard extends StatelessWidget {
  const GoalCard(
    this.goal,
    this.stats, {
    this.actions,
    this.previewOutline,
    super.key,
  });
  final Goal goal;
  final Statistics stats;
  final Widget? actions;
  final Color? previewOutline;

  @override
  Widget build(BuildContext context) {
    final result = goal.evaluate(stats);
    final source = resolveWidgetSource(stats, goal.sourceId);
    final target = goal.target;
    final value = result.value;
    final local = MaterialLocalizations.of(context);
    final dates = switch ((
      goal.end,
      goal.maintenance,
      goal.legacyPeriod,
      goal.archived,
    )) {
      (null, false, null, false) =>
        'Since ${local.formatMediumDate(goal.start)}',
      _ => spanLabel(context, result.range),
    };
    final controls = LayoutCardControls.of(context);
    final actionWidth = controls?.actionWidth ?? (actions == null ? 0.0 : 48.0);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final achieved = result.status == GoalStatus.achieved;
    final color = switch (result.status) {
      GoalStatus.achieved => context.odin.success,
      GoalStatus.belowTarget || GoalStatus.expired => scheme.error,
      _ => scheme.primary,
    };
    String format(double? number) {
      if (number == null) return 'N/A';
      if (source?.isDuration(goal.measure) ??
          (result.unit == TrackerUnit.minutes.label)) {
        return _formatDuration(number);
      }
      return source == null
          ? '${shortNumber(number)} ${result.unit}'.trim()
          : formatWidgetValue(context, source, result.unit, number);
    }

    final proportional = target > 0 && value != null && value >= 0;
    final ratio = proportional ? value / target : null;
    final progress = ratio == null
        ? (value == null ? 'N/A' : null)
        : '${shortNumber(ratio * 100)}%${goal.upper ? ' used' : ''}';
    final status = achieved && goal.achievedAt != null
        ? '${result.status.label} \u00b7 ${local.formatMediumDate(goal.achievedAt!)}'
        : result.status.label;
    final inherited = theme.textTheme.bodyMedium;
    Size measure(TextSpan span, [double maxWidth = double.infinity]) {
      final painter = TextPainter(
        text: TextSpan(style: inherited, children: [span]),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: maxWidth);
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final date = measure(
      TextSpan(text: dates, style: const TextStyle(fontSize: 12)),
    );
    final title = measure(
      TextSpan(
        text: result.title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
    final statusWidth =
        measure(TextSpan(text: status)).width + (achieved ? 21 : 0);
    final valueText = TextSpan(
      children: [
        TextSpan(
          text: format(value),
          style: theme.textTheme.headlineSmall?.copyWith(color: color),
        ),
        TextSpan(
          text: ' / ${goal.upper ? '≤ ' : ''}${format(target)}',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: context.odin.secondary,
          ),
        ),
      ],
    );
    return Panel(
      result.title,
      Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final label = progress ?? 'N/A';
              final labelLimit = box.maxWidth * .45;
              final labelSize = measure(TextSpan(text: label), labelLimit);
              final labelWidth = labelSize.width + 8;
              final valueWidth = (box.maxWidth - labelWidth).clamp(
                0.0,
                box.maxWidth,
              );
              final valueSize = measure(valueText, valueWidth);
              final valueHalfHeight = valueSize.height / 2;
              final inlineDate =
                  actionWidth == 0 &&
                  title.width + 10 + date.width <= box.maxWidth;
              final aboveDate = valueHalfHeight + 14;
              final keepClear = <(double width, double verticalDistance)>[
                (valueSize.width, 0),
                (
                  inlineDate ? title.width + 10 + date.width : date.width,
                  aboveDate,
                ),
                if (!inlineDate) (title.width, aboveDate + date.height + 4),
                (statusWidth, valueHalfHeight + 16 + progressThickness),
              ];

              // Start from the outer card border. Panel supplies the first
              // 19 px of inset. Test the circle's chord at each text row.
              const preferredInset = 33.0 - Panel.inset - Panel.outline;
              const minimumInset = 0.0;
              const gap = 8.0;
              double diameter = 0;
              double inset = 0;
              for (double size = 112; size >= 48; size--) {
                final radius = size / 2;
                final headerDistance = aboveDate + date.height + 4 + 8;
                final menuInset = actionWidth > 0 && radius > headerDistance
                    ? math.max(
                        0.0,
                        actionWidth +
                            gap -
                            radius +
                            math.sqrt(
                              radius * radius - headerDistance * headerDistance,
                            ),
                      )
                    : minimumInset;
                final availableInset = keepClear.fold(preferredInset, (
                  end,
                  item,
                ) {
                  final (width, distance) = item;
                  if (distance + 2 >= radius) return end;
                  final chord = math.sqrt(
                    radius * radius - distance * distance,
                  );
                  return math.min(
                    end,
                    box.maxWidth - width - gap - radius - chord,
                  );
                });
                if (availableInset < menuInset) continue;
                diameter = size;
                inset = availableInset;
                break;
              }
              final showRing = goal.ring && diameter > 0;
              final compact = diameter == 0;
              final compactSize = math.min(64.0, box.maxWidth * .28);
              final fill = ratio?.clamp(0.0, 1.0);
              Widget ring() => IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Semantics(
                      label: fill == null
                          ? 'Goal progress unavailable'
                          : 'Goal progress, $label',
                      child: ExcludeSemantics(
                        child: CircularProgressIndicator(
                          value: fill ?? 0,
                          backgroundColor: context.odin.border,
                          color: color,
                          strokeWidth: 4,
                          strokeAlign:
                              CircularProgressIndicator.strokeAlignInside,
                        ),
                      ),
                    ),
                    ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.all(9),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
              final row = ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: compact ? compactSize : 0,
                ),
                child: Row(
                  crossAxisAlignment: compact
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text.rich(
                        valueText,
                        semanticsLabel:
                            '${format(value)}, target ${goal.upper ? 'at most ' : ''}${format(target)}',
                      ),
                    ),
                    if (showRing)
                      SizedBox(width: labelSize.width, height: labelSize.height)
                    else if (goal.ring)
                      SizedBox.square(dimension: compactSize, child: ring())
                    else if (progress != null)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: labelLimit),
                        child: Text(progress, style: TextStyle(color: color)),
                      ),
                  ],
                ),
              );
              return Column(
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showRing)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        row,
                        PositionedDirectional(
                          end: inset,
                          top:
                              (math.max(valueSize.height, labelSize.height) -
                                  diameter) /
                              2,
                          width: diameter,
                          height: diameter,
                          child: ring(),
                        ),
                      ],
                    )
                  else
                    row,
                  if (goal.ring || progress == null)
                    const SizedBox(height: progressThickness)
                  else
                    LinearProgressIndicator(
                      value: fill ?? 0,
                      color: color,
                      backgroundColor: context.odin.border,
                      minHeight: progressThickness,
                    ),
                ],
              );
            },
          ),
          Row(
            spacing: 5,
            children: [
              if (achieved)
                Icon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: context.odin.success,
                ),
              Flexible(
                child: Text(status, style: TextStyle(color: color)),
              ),
            ],
          ),
        ],
      ),
      detail: dates,
      borderColor:
          previewOutline ??
          (achieved
              ? context.odin.success.withValues(alpha: .48)
              : context.odin.border),
      trailingTitleAction: true,
      titleAction: actions,
    );
  }
}

String _formatDuration(double minutes) {
  if (minutes < 60) return '${shortNumber(minutes)} min';
  final hours = minutes ~/ 60;
  final rest = minutes - hours * 60;
  if (rest == 0) return '${hours}h';
  return '${hours}h ${shortNumber(rest)}m';
}
