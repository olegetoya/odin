import 'package:material_ui/material_ui.dart';

import '../insights/analytics_panels.dart' show spanLabel;
import '../../app/obsidian.dart';
import '../insights/analytics_widget.dart';
import '../insights/analytics_widget_card.dart' show formatWidgetValue;
import '../insights/charts.dart';
import '../insights/statistics.dart';
import '../trackers/tracker.dart';
import 'goal.dart';

class GoalCard extends StatelessWidget {
  const GoalCard(this.goal, this.stats, {this.actions, super.key});
  final Goal goal;
  final Statistics stats;
  final Widget? actions;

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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final achieved = result.status == GoalStatus.achieved;
    final color = switch (result.status) {
      GoalStatus.achieved => successColor,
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
    return Panel(
      result.title,
      Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GoalProgressIndicator(
            content: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: format(value),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: color,
                    ),
                  ),
                  TextSpan(
                    text: ' / ${goal.upper ? '≤ ' : ''}${format(target)}',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: secondary,
                    ),
                  ),
                ],
              ),
              semanticsLabel:
                  '${format(value)}, target ${goal.upper ? 'at most ' : ''}${format(target)}',
            ),
            ratio: ratio,
            label: progress,
            color: color,
            ring: goal.ring,
          ),
          Row(
            spacing: 5,
            children: [
              if (achieved)
                const Icon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: successColor,
                ),
              Flexible(
                child: Text(
                  achieved && goal.achievedAt != null
                      ? '${result.status.label} \u00b7 ${local.formatMediumDate(goal.achievedAt!)}'
                      : result.status.label,
                  style: TextStyle(color: color),
                ),
              ),
            ],
          ),
        ],
      ),
      detail: dates,
      borderColor: achieved ? successColor.withValues(alpha: .48) : border,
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

class GoalProgressIndicator extends StatelessWidget {
  const GoalProgressIndicator({
    required this.content,
    required this.ratio,
    required this.label,
    required this.color,
    required this.ring,
    super.key,
  });

  final Widget content;
  final double? ratio;
  final String? label;
  final Color color;
  final bool ring;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final fill = ratio?.clamp(0.0, 1.0) ?? 0.0;
      if (ring && label != null && box.maxWidth >= 148 * scale) {
        final diameter = box.maxWidth >= 240 * scale ? 84.0 : 64.0;
        return Row(
          spacing: 12,
          children: [
            Expanded(child: content),
            SizedBox.square(
              dimension: diameter,
              child: Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: fill,
                    backgroundColor: border,
                    color: color,
                    strokeWidth: 4,
                    semanticsLabel: 'Goal progress',
                  ),
                  Padding(
                    padding: const EdgeInsets.all(9),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label!,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }
      return Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(child: content),
              if (label != null) Text(label!, style: TextStyle(color: color)),
            ],
          ),
          if (label != null)
            LinearProgressIndicator(
              value: fill,
              color: color,
              backgroundColor: border,
            ),
        ],
      );
    },
  );
}
