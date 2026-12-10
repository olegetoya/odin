import 'package:material_ui/material_ui.dart';

import '../insights/analytics_panels.dart' show spanLabel;
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../insights/analytics_widget.dart';
import '../insights/analytics_widget_card.dart' show formatWidgetValue;
import '../insights/charts.dart';
import '../insights/statistics.dart';
import '../trackers/tracker_icon_picker.dart';
import '../trackers/habit_progress.dart';
import '../trackers/streak_display.dart';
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
    final dates = spanLabel(context, result.range);
    final colorScheme = Theme.of(context).colorScheme;
    final color = switch (result.status) {
      GoalStatus.belowTarget || GoalStatus.expired => colorScheme.error,
      _ => colorScheme.primary,
    };
    String format(double? number) => source == null
        ? number == null
              ? 'N/A'
              : '${shortNumber(number)} ${result.unit}'.trim()
        : source.isDuration(goal.measure) && number != null
        ? _formatDuration(number)
        : formatWidgetValue(context, source, result.unit, number);
    final proportional = target > 0 && value != null && value >= 0;
    final ratio = proportional ? value / target : null;
    final progress = ratio == null
        ? (value == null ? 'N/A' : null)
        : '${shortNumber(ratio * 100)}%${goal.upper ? ' used' : ''}';
    final ongoing =
        !goal.archived &&
        (result.status == GoalStatus.active ||
            result.status == GoalStatus.onTrack ||
            result.status == GoalStatus.belowTarget ||
            result.status == GoalStatus.noData);
    final daysLeft = calendarDays((
      start: localDay(stats.today, 1),
      end: result.range.end,
    ));
    final pace =
        ongoing &&
            goal.early &&
            !goal.measure.streak &&
            goal.showPace &&
            goal.end != null &&
            value != null
        ? goalPace(
            range: result.range,
            today: stats.today,
            actual: value,
            target: target,
          )
        : null;
    final content = Column(
      spacing: 5,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (goal.measure.streak && value != null)
          StreakDisplay(
            progress: HabitProgress(
              current: value.toInt(),
              best: value.toInt(),
              total: value.toInt(),
            ),
            weekly: result.unit == 'weeks',
            pulse: value.toInt(),
            large: true,
          )
        else
          Text(
            format(value),
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: color),
          ),
        Text(
          'Target ${goal.upper ? 'at most' : 'at least'} ${format(target)}',
          style: const TextStyle(color: secondary),
        ),
        Text(result.status.label, style: TextStyle(color: color)),
      ],
    );
    return Panel(
      result.title,
      Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 6,
            children: [
              TrackerGlyph(
                source?.tracker?.icon ?? TrackerIcon.chartLine,
                size: 16,
              ),
              Flexible(
                child: Text(
                  result.sourceTitle,
                  style: const TextStyle(color: secondary),
                ),
              ),
            ],
          ),
          GoalProgressIndicator(
            content: content,
            ratio: ratio,
            label: progress,
            color: color,
            ring: goal.ring,
            expected: pace == null ? null : pace.expected / target,
          ),
          if (goal.legacyReason case final reason?) Text(reason),
          if (goal.archived)
            const Text('Archived', style: TextStyle(color: secondary))
          else if (result.status == GoalStatus.achieved &&
              goal.achievedAt != null)
            Text(
              'Achieved ${MaterialLocalizations.of(context).formatMediumDate(goal.achievedAt!)} · Archives after 48 hours',
              style: const TextStyle(color: secondary),
            )
          else if (result.status == GoalStatus.expired)
            const Text(
              'Deadline ended · Extend or Archive',
              style: TextStyle(color: secondary),
            )
          else if (goal.maintenance)
            Text(
              'Calendar ${goal.period.name} · No end date',
              style: const TextStyle(color: secondary),
            ),
          if (ongoing && goal.end != null)
            Text(
              daysLeft == 0 ? 'Ends today' : '$daysLeft days left',
              style: const TextStyle(color: secondary),
            ),
          if (ongoing && value != null && goal.upper)
            Text(
              value > target
                  ? '${format(value - target)} over budget'
                  : '${format(target - value)} budget remaining',
            )
          else if (ongoing &&
              value != null &&
              goal.early &&
              !goal.measure.streak &&
              value < target)
            Text('${format(target - value)} remaining'),
          if (pace?.required case final required?)
            Text(
              'Required pace ${format(required)}/day · Actual ${format(pace!.current)}/day',
            ),
        ],
      ),
      detail: dates,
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
    this.expected,
    super.key,
  });

  final Widget content;
  final double? ratio, expected;
  final String? label;
  final Color color;
  final bool ring;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final fill = ratio?.clamp(0.0, 1.0) ?? 0.0;
      if (ring && label != null && box.maxWidth >= 148 * scale) {
        final diameter = box.maxWidth >= 240 * scale ? 72.0 : 56.0;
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
            Stack(
              clipBehavior: Clip.none,
              children: [
                LinearProgressIndicator(
                  value: fill,
                  color: color,
                  backgroundColor: border,
                ),
                if (expected case final marker?)
                  Positioned(
                    left: (box.maxWidth - 1) * marker.clamp(0, 1),
                    top: -3,
                    child: const ColoredBox(
                      color: secondary,
                      child: SizedBox(width: 1, height: 10),
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );
}
