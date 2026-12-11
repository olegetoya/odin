import 'dart:math' as math;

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
    final status = achieved && goal.achievedAt != null
        ? '${result.status.label} \u00b7 ${local.formatMediumDate(goal.achievedAt!)}'
        : result.status.label;
    final dateStyle = theme.textTheme.bodyMedium?.copyWith(fontSize: 12);
    final dateLayout = TextPainter(
      text: TextSpan(text: dates, style: dateStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final upperClearance = 14 + dateLayout.height;
    final dateWidth =
        dateLayout.width +
        (actions != null
            ? 0
            : 10 +
                  TextPainter.computeWidth(
                    text: TextSpan(
                      text: result.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  ));
    dateLayout.dispose();
    final statusWidth =
        TextPainter.computeWidth(
          text: TextSpan(text: status, style: theme.textTheme.bodyMedium),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        ) +
        (achieved ? 21 : 0);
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
            sideContentWidth: math.max(dateWidth, statusWidth),
            upperClearance: upperClearance,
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
                child: Text(status, style: TextStyle(color: color)),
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
    required this.sideContentWidth,
    required this.upperClearance,
    super.key,
  });

  final Widget content;
  final double? ratio;
  final String? label;
  final Color color;
  final bool ring;
  final double sideContentWidth, upperClearance;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final fill = ratio?.clamp(0.0, 1.0) ?? 0.0;
      const maxDiameter = 88.0;
      const inset = 10.0;
      final diameterLimit = math.min(
        maxDiameter,
        math.min(
          box.maxWidth * .31,
          box.maxWidth - sideContentWidth - inset - 12,
        ),
      );
      final showRing =
          ring &&
          label != null &&
          box.maxWidth >= 148 * scale &&
          diameterLimit >= 48;
      final valueRow = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Expanded(child: content),
          if (showRing)
            SizedBox(width: diameterLimit + inset)
          else if (label != null)
            Text(label!, style: TextStyle(color: color)),
        ],
      );
      final row = showRing
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                valueRow,
                Positioned.fill(
                  child: IgnorePointer(
                    child: LayoutBuilder(
                      builder: (context, rowBox) {
                        // The header gap and date line clear the menu.
                        // The bar slot, status row and card inset clear the bottom.
                        final diameter = math.min(
                          diameterLimit,
                          rowBox.maxHeight +
                              2 * math.min(upperClearance - 2, 28),
                        );
                        return Padding(
                          padding: const EdgeInsetsDirectional.only(end: inset),
                          child: OverflowBox(
                            alignment: AlignmentDirectional.centerEnd,
                            minWidth: diameter,
                            maxWidth: diameter,
                            minHeight: diameter,
                            maxHeight: diameter,
                            child: Stack(
                              fit: StackFit.expand,
                              alignment: Alignment.center,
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
                        );
                      },
                    ),
                  ),
                ),
              ],
            )
          : valueRow;
      return Column(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row,
          if (showRing)
            const SizedBox(height: progressThickness)
          else if (label != null)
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
