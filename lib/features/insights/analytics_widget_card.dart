import 'package:material_ui/material_ui.dart';

import '../tasks/task_dialogs.dart';
import '../../app/obsidian.dart';
import '../trackers/tracker.dart';
import 'analytics_panels.dart';
import 'analytics_widget.dart';
import 'charts.dart';
import 'statistics.dart';
import 'widget_heatmap.dart';

class AnalyticsWidgetCard extends StatelessWidget {
  const AnalyticsWidgetCard(
    this.definition,
    this.stats,
    this.range,
    this.period, {
    this.actions,
    this.openDay,
    this.computed = const [],
    super.key,
  });

  final AnalyticsWidgetDefinition definition;
  final Statistics stats;
  final DateSpan range;
  final StatsPeriod period;
  final Widget? actions;
  final List<ComputedSource> computed;
  final ValueChanged<DateTime>? openDay;

  @override
  Widget build(BuildContext context) {
    final source = resolveWidgetSource(stats, definition.sourceId, computed);
    final title = definition.displayTitle(source);
    final view = definition.view;
    if (source == null ||
        !source.views.contains(view) ||
        !source.measures(view).contains(definition.measure)) {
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
      computed: computed,
    );
    final value = snapshot.value;
    final unit = snapshot.unit;
    String format(double? number) => _format(context, source, unit, number);
    final body = switch (view) {
      WidgetView.metric => Column(
        spacing: 6,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            format(
              definition.metricComparison
                  ? source.value(stats, range, definition.measure)
                  : value,
            ),
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
          if (definition.metricComparison)
            _comparison(
              context,
              snapshot,
              format,
              definition.measure,
              compact: true,
            ),
        ],
      ),
      WidgetView.line || WidgetView.bar || WidgetView.cumulative => DataChart(
        [for (final point in snapshot.points) spanLabel(context, point.range)],
        [
          for (final row in snapshot.series)
            (name: row.label, values: row.values),
        ],
        kind: switch (view) {
          WidgetView.bar => ChartKind.bar,
          WidgetView.cumulative => ChartKind.cumulative,
          _ => ChartKind.line,
        },
        unit: unit,
        integralScale: [
          'tasks',
          'days',
          'marks',
          'goals',
          'records',
          'violations',
        ].contains(unit),
        format: source.tracker?.kind == TrackerKind.time ? format : null,
      ),
      WidgetView.board || WidgetView.heatmap => WidgetHeatmap(
        stats,
        source,
        range,
        monthly: view == WidgetView.heatmap,
        openDay: openDay,
      ),
      WidgetView.distribution => _distribution(
        stats.tracker(source.tracker!, range),
        source.tracker!.unit.label,
        definition.bins,
      ),
      WidgetView.history || WidgetView.journal => _WidgetHistory(
        stats.tracker(source.tracker!, range),
        openDay,
        previewRows: definition.historyRows,
        key: ValueKey((source.id, range, definition.historyRows)),
      ),
      WidgetView.comparison => _comparisonTable(
        context,
        snapshot,
        definition.percentChange,
      ),
      WidgetView.goal => _goal(
        context,
        snapshot,
        format,
        definition.upperLimit,
        definition.ring,
      ),
    };
    return Panel(
      title,
      body,
      detail: spanLabel(context, range),
      titleAction: actions,
      trailingTitleAction: true,
      headerGap: 8,
    );
  }
}

String _format(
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

Widget _distribution(TrackerStatistics data, String unit, int? bins) => Column(
  spacing: 8,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text('${data.numbers.length} recorded values'),
    histogram(
      data.numbers.map((entry) => entry.value).toList(),
      unit,
      bins: bins,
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
  if (previous == null || current == null) {
    return const Text(
      'No comparable previous period. Choose Day, Week, Month, Year or Last 30 days to compare.',
    );
  }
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
    if (row.unit == '%') return '$sign${shortNumber(delta)} pp';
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
      Text(
        'Current · ${spanLabel(context, current)}',
        style: const TextStyle(color: secondary),
      ),
      Text(
        'Previous · ${spanLabel(context, previous)}',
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

Widget _goal(
  BuildContext context,
  AnalyticsSnapshot snapshot,
  String Function(double?) format,
  bool upper,
  bool ring,
) {
  final value = snapshot.value;
  final goal = snapshot.goal;
  if (goal == null || goal <= 0) return const Text('Set a positive target.');
  if (value == null) return Text('No data · Target ${format(goal)}');
  final ratio = value / goal;
  final diff = upper ? goal - value : value - goal;
  return Column(
    spacing: 8,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('${format(value)} / ${format(goal)} · ${shortNumber(ratio * 100)}%'),
      if (ring)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox.square(
            dimension: 54,
            child: CircularProgressIndicator(
              value: ratio.clamp(0, 1),
              backgroundColor: border,
              color: upper && diff < 0
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          ),
        )
      else
        LinearProgressIndicator(
          value: ratio.clamp(0, 1),
          color: upper && diff < 0 ? Theme.of(context).colorScheme.error : null,
        ),
      Text(
        upper
            ? diff < 0
                  ? '${format(-diff)} over limit'
                  : '${format(diff)} remaining before limit'
            : diff < 0
            ? '${format(-diff)} remaining'
            : 'Target reached',
      ),
    ],
  );
}

class _WidgetHistory extends StatefulWidget {
  const _WidgetHistory(
    this.data,
    this.openDay, {
    required this.previewRows,
    super.key,
  });
  final TrackerStatistics data;
  final int previewRows;
  final ValueChanged<DateTime>? openDay;

  @override
  State<_WidgetHistory> createState() => _WidgetHistoryState();
}

class _WidgetHistoryState extends State<_WidgetHistory> {
  late int shown = widget.previewRows;

  @override
  Widget build(BuildContext context) {
    final entries = widget.data.entries;
    if (entries.isEmpty) return const Text('No records in this period.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in entries.reversed.take(shown))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              MaterialLocalizations.of(context).formatCompactDate(entry.day),
            ),
            subtitle: Text(
              widget.data.tracker.kind == TrackerKind.text
                  ? entry.value as String
                  : entry.value is bool
                  ? entry.value == true
                        ? 'Yes'
                        : 'No'
                  : _format(
                      context,
                      WidgetSource.tracker(widget.data.tracker),
                      widget.data.tracker.unit.label,
                      (entry.value as num).toDouble(),
                    ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: widget.openDay == null
                ? null
                : IconButton(
                    tooltip: 'Open day in Calendar',
                    icon: const Icon(Icons.calendar_today_outlined),
                    onPressed: () => widget.openDay!(entry.day),
                  ),
            onTap: entry.value is String
                ? () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      scrollable: true,
                      title: Text(
                        MaterialLocalizations.of(context)
                            .formatCompactDate(entry.day),
                      ),
                      content: SelectableText(entry.value as String),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  )
                : null,
          ),
        if (entries.length > shown)
          TextButton(
            onPressed: () => setState(() => shown += 20),
            child: const Text('Show more'),
          ),
      ],
    );
  }
}
