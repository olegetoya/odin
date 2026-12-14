import 'package:material_ui/material_ui.dart';

import '../tasks/task_dialogs.dart';
import '../../app/obsidian.dart';
import '../trackers/tracker.dart';
import '../trackers/streak_display.dart';
import '../trackers/habit_progress.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import '../goals/goal_card.dart';
import 'charts.dart';
import 'statistics.dart';
import 'widget_heatmap.dart';

int widgetChartBudget(double width) => width < 370
    ? 22
    : width < 680
    ? 34
    : 50;

class AnalyticsWidgetCard extends StatelessWidget {
  const AnalyticsWidgetCard(
    this.definition,
    this.stats,
    this.range,
    this.period, {
    this.actions,
    this.previewOutline,
    this.placementPeriod,
    this.placementRange,
    this.followsPage = false,
    this.openDay,
    this.openTrackerDay,
    super.key,
  });

  final AnalyticsWidgetDefinition definition;
  final Statistics stats;
  final DateSpan range;
  final StatsPeriod period;
  final StatsPeriod? placementPeriod;
  final DateSpan? placementRange;
  final bool followsPage;
  final Widget? actions;
  final Color? previewOutline;
  final ValueChanged<DateTime>? openDay, openTrackerDay;

  @override
  Widget build(BuildContext context) => definition.view.trend
      ? LayoutBuilder(
          builder: (context, box) {
            return _buildCard(
              context,
              pointBudget: widgetChartBudget(box.maxWidth),
            );
          },
        )
      : _buildCard(context);

  Widget _buildCard(BuildContext context, {int? pointBudget}) {
    if (definition.linkedGoal case final goal?) {
      return GoalCard(
        goal,
        stats,
        actions: actions,
        previewOutline: previewOutline,
      );
    }
    final source = resolveWidgetSource(stats, definition.sourceId);
    final title = definition.displayTitle(source);
    final view = definition.view;
    if (source == null ||
        (!source.views.contains(view) &&
            !(view == WidgetView.board && source.supportsActivityBoard)) ||
        (!source.measures(view).contains(definition.measure) &&
            !(view == WidgetView.metric &&
                definition.measure == WidgetMeasure.count))) {
      return Panel(
        title,
        const Text('This source or visualization is unavailable.'),
        borderColor: previewOutline ?? context.odin.border,
        titleAction: actions,
      );
    }
    if (definition.isTaskCompletionBoard) {
      return TaskCompletionBoard(stats, range, openDay, titleAction: actions);
    }
    if (view == WidgetView.board && definition.id == standardTaskBoardId) {
      return WidgetHeatmap(
        stats,
        source,
        range,
        openDay: source.tracker == null ? openDay : openTrackerDay ?? openDay,
        titleAction: actions,
      );
    }
    final snapshot = widgetSnapshot(
      definition,
      source,
      stats,
      range,
      period,
      pointBudget: pointBudget,
    );
    final value = snapshot.value;
    final unit = snapshot.unit;
    String format(double? number) =>
        formatWidgetValue(context, source, unit, number);
    final body = switch (view) {
      WidgetView.metric => Column(
        spacing: 6,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (definition.measure.streak && value != null)
            StreakDisplay(
              progress: HabitProgress(
                current: value.toInt(),
                best: value.toInt(),
                total: value.toInt(),
              ),
              weekly: source.tracker?.kind == TrackerKind.weekly,
              pulse: value.toInt(),
              large: true,
            )
          else
            Text(
              format(
                definition.metricComparison
                    ? source.value(stats, range, definition.measure)
                    : value,
              ),
              style: metricValueStyle(context),
            ),
          if (definition.metricComparison && !definition.measure.streak)
            _comparison(
              context,
              snapshot,
              format,
              definition.measure,
              compact: true,
            ),
          Text(
            spanLabel(context, range),
            style: TextStyle(color: context.odin.secondary),
          ),
        ],
      ),
      WidgetView.line || WidgetView.bar => DataChart(
        [for (final point in snapshot.points) spanLabel(context, point.range)],
        [
          for (final row in snapshot.series)
            (
              name: row.label,
              values:
                  source.tracker?.kind == TrackerKind.time &&
                      definition.measure.rawEquivalent
                  ? _unwrapTime(row.values)
                  : row.values,
            ),
        ],
        kind: switch (view) {
          WidgetView.bar => ChartKind.bar,
          _ => ChartKind.line,
        },
        unit: unit,
        stepSeries: {?snapshot.limitSeriesIndex},
        movingSeries: snapshot.movingSeriesIndex,
        fixedScale:
            source.tracker?.kind == TrackerKind.rating &&
                definition.measure.rawEquivalent
            ? (1.0, 10.0)
            : null,
        selectionScope: (
          definition.sourceId,
          definition.grouping,
          definition.measure,
          definition.runningTotal,
          range,
        ),
        integralScale: [
          'tasks',
          'days',
          'marks',
          'goals',
          'records',
          'violations',
        ].contains(unit),
        format:
            source.tracker?.kind == TrackerKind.time &&
                definition.measure.rawEquivalent
            ? format
            : null,
      ),
      WidgetView.board => WidgetHeatmap(
        stats,
        source,
        range,
        openDay: source.tracker == null ? openDay : openTrackerDay ?? openDay,
      ),
      WidgetView.distribution => _distribution(
        stats.tracker(source.tracker!, range),
        source.tracker!.unit.label,
        definition.bins,
        (definition.sourceId, range, definition.bins),
        rating: source.tracker!.kind == TrackerKind.rating,
      ),
      WidgetView.comparison => _comparisonTable(
        context,
        snapshot,
        definition.percentChange,
      ),
      WidgetView.goal => const Text('Goal unavailable'),
    };
    final independent =
        !followsPage && (definition.period != null || placementPeriod != null);
    final legacyFixed = view != WidgetView.goal && period == StatsPeriod.custom;
    final periodDetail = view == WidgetView.goal
        ? placementPeriod != null &&
                  definition.period != null &&
                  (placementPeriod != definition.period ||
                      placementPeriod == StatsPeriod.custom &&
                          placementRange != definition.range)
              ? 'Goal dates take precedence over the saved placement period'
              : 'Goal time period'
        : legacyFixed
        ? 'Fixed dates (legacy)'
        : 'Independent period';
    return Panel(
      title,
      body,
      titleStyle: view == WidgetView.metric ? metricTitleStyle(context) : null,
      headerGap: 6,
      detail:
          view == WidgetView.metric &&
              definition.measure != WidgetMeasure.currentStreak
          ? null
          : definition.measure == WidgetMeasure.currentStreak
          ? range.end.isBefore(stats.today)
                ? 'Streak as of ${spanLabel(context, (start: range.end, end: range.end))}'
                : 'Current streak'
          : spanLabel(context, range),
      borderColor: previewOutline ?? context.odin.border,
      titleAction: independent
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: periodDetail,
                  child: Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: context.odin.secondary,
                    semanticLabel: periodDetail,
                  ),
                ),
                ?actions,
              ],
            )
          : actions,
      trailingTitleAction: true,
    );
  }
}

List<double?> _unwrapTime(List<double?> values) {
  double? previous;
  return [
    for (final value in values)
      if (value == null)
        null
      else if (previous case final last?)
        previous = last + (value - last + 720) % 1440 - 720
      else
        previous = value,
  ];
}

String formatWidgetValue(
  BuildContext context,
  WidgetSource source,
  String unit,
  double? value,
) {
  if (value == null) return 'N/A';
  if (source.tracker?.kind == TrackerKind.time && unit != 'records') {
    return timeOfDay(value.round() % 1440).format(context);
  }
  return '${shortNumber(value)}${unit == '%' || unit.isEmpty ? unit : ' $unit'}';
}

Widget _distribution(
  TrackerStatistics data,
  String unit,
  int? bins,
  Object selectionScope, {
  required bool rating,
}) => Column(
  spacing: 8,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    histogram(
      data.numbers.map((entry) => entry.value).toList(),
      unit,
      bins: bins,
      rating: rating,
      selectionScope: selectionScope,
    ),
    Text('${data.numbers.length} recorded values'),
  ],
);

Widget _comparison(
  BuildContext context,
  AnalyticsSnapshot snapshot,
  String Function(double?) format,
  WidgetMeasure measure, {
  bool compact = false,
}) {
  final before = snapshot.previous;
  final after = snapshot.value;
  final previous = snapshot.previousRange;
  final current = snapshot.comparedRange;
  if (previous == null || current == null) {
    return const Text(
      'No comparable previous period. Choose Day, Week, Month, Year or Last 30 days to compare.',
    );
  }
  final delta = before == null || after == null ? null : after - before;
  final change = delta == null
      ? 'N/A'
      : '${delta > 0 ? '+' : ''}${measure.percentage ? '${shortNumber(delta)} pp' : format(delta)}';
  if (compact) {
    return Tooltip(
      message:
          '${spanLabel(context, current)} vs ${spanLabel(context, previous)}',
      child: Text(
        '$change vs previous period',
        style: TextStyle(color: context.odin.secondary),
      ),
    );
  }
  return Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Current · ${spanLabel(context, current)} · ${format(after)}'),
      Text('Previous · ${spanLabel(context, previous)} · ${format(before)}'),
      if (delta != null)
        Text(
          'Change · ${delta > 0 ? '+' : ''}${measure.percentage ? '${shortNumber(delta)} percentage points' : format(delta)}',
        ),
    ],
  );
}

Widget _comparisonTable(
  BuildContext context,
  AnalyticsSnapshot snapshot,
  bool relative,
) {
  final previous = snapshot.previousRange;
  final current = snapshot.comparedRange;
  String number(double? value, String unit) {
    if (value == null) return 'N/A';
    return '${shortNumber(value)}${unit == '%' || unit.isEmpty ? unit : ' $unit'}';
  }

  String change(SnapshotComparison row) {
    final before = row.previous;
    final after = row.current;
    if (before == null || after == null) return 'N/A';
    final delta = after - before;
    final sign = delta > 0 ? '+' : '';
    if (row.unit == '%') {
      final points = '$sign${shortNumber(delta)} pp';
      if (relative && before != 0) {
        return '$points ($sign${shortNumber(100 * delta / before.abs())}%)';
      }
      return points;
    }
    if (relative) {
      return before == 0
          ? 'N/A'
          : '$sign${shortNumber(100 * delta / before.abs())}%';
    }
    return '$sign${number(delta, row.unit)}';
  }

  return Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (current != null)
        Text(
          'Current · ${spanLabel(context, current)}',
          style: TextStyle(color: context.odin.secondary),
        ),
      Text(
        'Previous · ${previous == null ? 'N/A' : spanLabel(context, previous)}',
        style: TextStyle(color: context.odin.secondary),
      ),
      Table(
        columnWidths: const {0: FlexColumnWidth(1.6)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(color: context.odin.border),
        ),
        children: [
          for (final labels in [
            ['Statistic', 'Current', 'Previous', 'Change'],
            for (final row in snapshot.comparisonRows)
              [
                row.label,
                number(row.current, row.unit),
                number(row.previous, row.unit),
                change(row),
              ],
          ])
            TableRow(
              children: [
                for (final (index, label) in labels.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 3,
                    ),
                    child: Text(
                      label,
                      textAlign: index == 0 ? TextAlign.start : TextAlign.end,
                    ),
                  ),
              ],
            ),
        ],
      ),
    ],
  );
}
