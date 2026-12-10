import 'package:material_ui/material_ui.dart';

import '../tasks/task_dialogs.dart';
import '../../core/day.dart';
import '../../app/obsidian.dart';
import '../trackers/tracker.dart';
import '../trackers/streak_display.dart';
import '../trackers/habit_progress.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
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
    this.placementPeriod,
    this.placementRange,
    this.followsPage = false,
    this.openDay,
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
  final ValueChanged<DateTime>? openDay;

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
    final source = resolveWidgetSource(stats, definition.sourceId);
    final title = definition.displayTitle(source);
    final view = definition.view;
    if (source == null ||
        !source.views.contains(view) ||
        (!source.measures(view).contains(definition.measure) &&
            !(view == WidgetView.metric &&
                definition.measure == WidgetMeasure.count))) {
      return Panel(
        title,
        const Text('This source or visualization is unavailable.'),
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
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          if (definition.metricComparison && !definition.measure.streak)
            _comparison(
              context,
              snapshot,
              format,
              definition.measure,
              compact: true,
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
      WidgetView.board => WidgetHeatmap(stats, source, range, openDay: openDay),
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
      WidgetView.goal => _GoalProgress(
        definition,
        source,
        range,
        stats.today,
        snapshot.value,
        period,
      ),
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
      detail: definition.measure == WidgetMeasure.currentStreak
          ? range.end.isBefore(stats.today)
                ? 'Streak as of ${spanLabel(context, (start: range.end, end: range.end))}'
                : 'Current streak'
          : spanLabel(context, range),
      titleAction: independent
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: periodDetail,
                  child: Icon(
                    Icons.calendar_today_outlined,
                    size: 14,
                    color: secondary,
                    semanticLabel: periodDetail,
                  ),
                ),
                ?actions,
              ],
            )
          : actions,
      trailingTitleAction: true,
      headerGap: 8,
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
    Text('${data.numbers.length} recorded values'),
    histogram(
      data.numbers.map((entry) => entry.value).toList(),
      unit,
      bins: bins,
      rating: rating,
      selectionScope: selectionScope,
    ),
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
        style: const TextStyle(color: secondary),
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
          style: const TextStyle(color: secondary),
        ),
      Text(
        'Previous · ${previous == null ? 'N/A' : spanLabel(context, previous)}',
        style: const TextStyle(color: secondary),
      ),
      Table(
        columnWidths: const {0: FlexColumnWidth(1.6)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: const TableBorder(horizontalInside: BorderSide(color: border)),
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

class _GoalProgress extends StatelessWidget {
  const _GoalProgress(
    this.definition,
    this.source,
    this.range,
    this.today,
    this.value,
    this.period,
  );
  final AnalyticsWidgetDefinition definition;
  final WidgetSource source;
  final DateSpan range;
  final DateTime today;
  final double? value;
  final StatsPeriod period;

  String display(double? amount, {bool daily = false}) {
    if (amount == null) return 'N/A';
    final duration = source.isDuration(definition.measure);
    final unit = duration ? 'h' : source.unit(definition.measure);
    final text = shortNumber(duration ? amount / 60 : amount);
    return '$text${unit.isEmpty || unit == '%' || duration ? '' : ' '}$unit${daily ? '/day' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final actual = value;
    final target = definition.goal;
    if (target == null || target <= 0 || !target.isFinite) {
      return const Text('Set a positive target.');
    }
    final theme = Theme.of(context);
    final ratio = actual == null ? null : actual / target;
    final upper = definition.upperLimit;
    final future = today.isBefore(range.start);
    final expired = today.isAfter(range.end);
    final left = calendarDays((
      start: later(range.start, localDay(today, 1)),
      end: range.end,
    ));
    final over = upper && actual != null && actual > target;
    final color = over ? theme.colorScheme.error : theme.colorScheme.primary;
    final progress = ratio == null || !ratio.isFinite
        ? 'N/A'
        : '${shortNumber(ratio * 100)}%';
    final status = switch (actual) {
      null =>
        future
            ? 'Starts ${MaterialLocalizations.of(context).formatMediumDate(range.start)}'
            : 'No data',
      _ when over => '${display(actual - target)} over limit',
      _ when upper && expired => 'Within limit at deadline',
      _ when upper => '${display(target - actual)} remaining before limit',
      _ when actual >= target => 'Target reached',
      _ => '${display(target - actual)} remaining',
    };
    final pace =
        definition.showPace &&
            !upper &&
            source.supportsPace(definition.measure) &&
            period != StatsPeriod.all &&
            actual != null &&
            actual < target
        ? goalPace(range: range, today: today, actual: actual, target: target)
        : null;
    final dated = period != StatsPeriod.all;
    final text = Column(
      spacing: 5,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              display(actual),
              style: theme.textTheme.headlineSmall?.copyWith(color: color),
            ),
            Text(
              '/ ${display(target)}',
              style: const TextStyle(color: secondary),
            ),
          ],
        ),
        Text(status),
        if (dated && !future)
          Text(
            expired
                ? 'Period ended'
                : left == 0
                ? 'Ends today'
                : '$left days left',
            style: const TextStyle(color: secondary),
          ),
      ],
    );
    final fill = ratio?.clamp(0.0, 1.0) ?? 0.0;
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            if (definition.ring && box.maxWidth >= 148 * scale) {
              final diameter = box.maxWidth >= 240 * scale ? 72.0 : 56.0;
              return Row(
                spacing: 12,
                children: [
                  Expanded(child: text),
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
                                progress,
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
                    Expanded(child: text),
                    Text(progress, style: TextStyle(color: color)),
                  ],
                ),
                LinearProgressIndicator(
                  value: fill,
                  color: color,
                  backgroundColor: border,
                ),
              ],
            );
          },
        ),
        if (pace != null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Pace estimate'),
            children: [
              Text('Expected so far · ${display(pace.expected)}'),
              Text('Current average · ${display(pace.current, daily: true)}'),
              if (pace.required case final required?)
                Text('Required average · ${display(required, daily: true)}'),
              const Text(
                'Based on a constant daily rate.',
                style: TextStyle(color: secondary),
              ),
            ],
          ),
      ],
    );
  }
}
