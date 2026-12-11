import 'package:material_ui/material_ui.dart';

import '../insights/analytics_panels.dart' show spanLabel;
import '../../app/obsidian.dart';
import '../insights/analytics_widget.dart';
import '../insights/analytics_widget_card.dart' show formatWidgetValue;
import '../insights/charts.dart';
import '../insights/statistics.dart';
import '../trackers/tracker_icon_picker.dart';
import '../trackers/tracker.dart';
import 'goal.dart';

Future<void> showGoalDetails(
  BuildContext context,
  Goal goal,
  Statistics stats,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    scrollable: true,
    content: SizedBox(width: 520, child: GoalCard(goal, stats, details: true)),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  ),
);

class GoalCard extends StatelessWidget {
  const GoalCard(
    this.goal,
    this.stats, {
    this.actions,
    this.details = false,
    super.key,
  });
  final Goal goal;
  final Statistics stats;
  final Widget? actions;
  final bool details;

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
            result.status == GoalStatus.belowTarget);
    final pace =
        details &&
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
    return Panel(
      result.title,
      Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: GoalProgressIndicator(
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
                        text: ' / ${goal.upper ? '? ' : ''}${format(target)}',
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
                expected: pace == null ? null : pace.expected / target,
              ),
            ),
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
                  result.status.label,
                  style: TextStyle(color: color),
                ),
              ),
            ],
          ),
          if (details) ...[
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
            if (goal.legacyReason case final reason?) Text(reason),
            if (goal.archivedAt case final date?)
              Text(
                'Archived ${local.formatMediumDate(date)}',
                style: const TextStyle(color: secondary),
              )
            else if (achieved && goal.achievedAt != null)
              Text(
                'Achieved ${local.formatMediumDate(goal.achievedAt!)} ? Archives after 48 hours',
                style: const TextStyle(color: secondary),
              ),
            if (pace?.required case final required?)
              Text(
                'Required pace ${format(required)}/day ? Actual ${format(pace!.current)}/day',
              ),
          ],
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
