import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../tasks/task_dialogs.dart';
import '../today/dashboard.dart';
import '../trackers/tracker.dart';
import 'charts.dart';
import 'statistics.dart';

String spanLabel(BuildContext context, DateSpan span) {
  final dates = MaterialLocalizations.of(context);
  final start = dates.formatCompactDate(span.start);
  return span.start == span.end
      ? start
      : '$start – ${dates.formatCompactDate(span.end)}';
}

List<DateSpan> buckets(DateSpan span) {
  final stride = math.max(1, (calendarDays(span) / 100).ceil());
  return [
    for (
      var start = span.start;
      !start.isAfter(span.end);
      start = localDay(start, stride)
    )
      (start: start, end: earlier(span.end, localDay(start, stride - 1))),
  ];
}

Widget taskTrend(
  BuildContext context,
  Statistics stats,
  DateSpan span,
  ChartKind kind, {
  bool compact = false,
}) {
  final windows = buckets(stats.elapsed(span));
  final values = windows.map(stats.taskCounts).toList();
  if (kind == ChartKind.histogram) {
    final range = stats.elapsed(span);
    return histogram([
      for (final entry
          in stats.facts.tasks.between(range.start, range.end).entries)
        if (inSpan(entry.key, stats.elapsed(span)))
          entry.value.length.toDouble(),
    ], 'Tasks planned per day');
  }
  var done = 0.0;
  final cumulative = kind == ChartKind.cumulative;
  return DataChart(
    windows.map((part) => spanLabel(context, part)).toList(),
    [
      (
        name: 'Completed',
        values: [
          for (final item in values)
            if (item.planned == 0)
              null
            else if (cumulative)
              (done += item.completed)
            else
              item.completed.toDouble(),
        ],
      ),
    ],
    kind: kind,
    unit: 'Tasks',
    compact: compact,
    integralScale: true,
  );
}

Widget histogram(
  List<double> values,
  String unit, {
  int? bins,
  Object? selectionScope,
}) {
  if (values.isEmpty) return const Text('No recorded values for this period.');
  final start = values.reduce(math.min);
  final end = values.reduce(math.max);
  final scale = (end - start).isFinite ? 1.0 : math.max(start.abs(), end.abs());
  final low = start / scale;
  final high = end / scale;
  final desired = bins ?? math.min(8, math.max(2, values.length));
  final extent = high - low;
  final length = extent == 0 || extent / desired == 0 ? 1 : desired;
  final counts = List.filled(length, 0.0);
  for (final item in values) {
    final bin = length == 1
        ? 0
        : (((item / scale - low) / extent) * length).floor().clamp(
            0,
            length - 1,
          );
    counts[bin]++;
  }
  String boundary(int index) {
    final ratio = index / length;
    final value = start * (1 - ratio) + end * ratio;
    return value.abs() >= 1e9 || extent / length < .01
        ? value.toStringAsPrecision(12)
        : shortNumber(value);
  }

  return DataChart(
    [
      for (var index = 0; index < length; index++)
        length == 1
            ? shortNumber(start)
            : '[${boundary(index)}, ${boundary(index + 1)}${index + 1 == length ? ']' : ')'}',
    ],
    [(name: 'Observations', values: counts)],
    unit: unit,
    kind: ChartKind.histogram,
    selectionScope: selectionScope,
  );
}

List<ChartKind> trackerCharts(Tracker tracker) => switch (tracker.kind) {
  TrackerKind.text => const [],
  TrackerKind.daily ||
  TrackerKind.weekly ||
  TrackerKind.boolean => const [ChartKind.bar, ChartKind.line],
  TrackerKind.time ||
  TrackerKind.limit => const [ChartKind.line, ChartKind.bar],
  TrackerKind.counter || TrackerKind.duration => ChartKind.values,
  _ => const [ChartKind.line, ChartKind.bar, ChartKind.histogram],
};

Widget trackerChart(
  BuildContext context,
  Statistics stats,
  Tracker tracker,
  DateSpan span,
  ChartKind kind, {
  Tracker? compare,
  int? movingDays,
}) {
  final data = stats.tracker(tracker, span);
  final dates = MaterialLocalizations.of(context);
  if (tracker.kind == TrackerKind.weekly) {
    final weeks = data.weeks;
    return DataChart(
      [
        for (final week in weeks)
          "${dates.formatCompactDate(week.monday)}${week.frozen ? ' · Frozen' : ''}",
      ],
      [
        (
          name: 'Completed',
          values: weeks.map((item) => item.count.toDouble()).toList(),
        ),
        (
          name: 'Goal',
          values: weeks.map((item) => item.target.toDouble()).toList(),
        ),
      ],
      unit: 'Completions per week',
      kind: kind,
    );
  }
  if (tracker.kind.checkable) {
    final segments = buckets(data.span);
    final totals = List.filled(segments.length, 0.0);
    final eligible = List.filled(segments.length, 0);
    if (segments.isNotEmpty) {
      final stride = calendarDays(segments.first);
      for (
        var date = data.span.start;
        !date.isAfter(data.span.end);
        date = localDay(date, 1)
      ) {
        if (tracker.kind == TrackerKind.daily &&
            stats.facts.trackers.protectsMiss(tracker, date)) {
          continue;
        }
        final index =
            (calendarDays((start: data.span.start, end: date)) - 1) ~/ stride;
        eligible[index]++;
        if (stats.facts.trackers.value(tracker, date) == true) totals[index]++;
      }
    }
    return DataChart(
      segments.map((part) => spanLabel(context, part)).toList(),
      [
        (
          name: 'Yes',
          values: [
            for (final (i, n) in totals.indexed) eligible[i] == 0 ? null : n,
          ],
        ),
      ],
      unit: 'Completions',
      kind: kind,
    );
  }
  final unit = tracker.kind == TrackerKind.time
      ? 'Local time'
      : tracker.kind == TrackerKind.rating
      ? 'Rating (1–10)'
      : tracker.unit.label;
  if (kind == ChartKind.histogram) {
    return histogram(data.numbers.map((e) => e.value).toList(), unit);
  }
  final windows = buckets(stats.elapsed(span));
  if (windows.isEmpty) return const Text('No recorded values for this period.');
  final stride = calendarDays(windows.first);
  final reference = windows.first.start;
  List<double?> aggregate(
    List<({DateTime day, double? value})> points, {
    bool cumulative = false,
  }) {
    final sums = List.filled(windows.length, 0.0);
    final counts = List.filled(windows.length, 0);
    final sine = List.filled(windows.length, 0.0);
    final cosine = List.filled(windows.length, 0.0);
    for (final entry in points) {
      final value = entry.value;
      if (value == null || !inSpan(entry.day, stats.elapsed(span))) continue;
      final index =
          (calendarDays((start: reference, end: entry.day)) - 1) ~/ stride;
      sums[index] += value;
      counts[index]++;
      if (tracker.kind == TrackerKind.time) {
        final angle = value * 2 * math.pi / 1440;
        sine[index] += math.sin(angle);
        cosine[index] += math.cos(angle);
      }
    }
    var running = 0.0;
    return [
      for (var i = 0; i < windows.length; i++)
        if (counts[i] == 0)
          null
        else if (cumulative)
          (running += sums[i])
        else if (tracker.kind == TrackerKind.time)
          math.sqrt(sine[i] * sine[i] + cosine[i] * cosine[i]) / counts[i] <
                  .000001
              ? null
              : (math.atan2(sine[i], cosine[i]) * 1440 / (2 * math.pi) + 1440) %
                    1440
        else
          sums[i] / counts[i],
    ];
  }

  final spec = <ChartSeries>[
    (
      name: tracker.title,
      values: aggregate(data.numbers, cumulative: kind == ChartKind.cumulative),
    ),
    if (compare != null)
      (
        name: compare.title,
        values: aggregate(
          stats.tracker(compare, span).numbers,
          cumulative: kind == ChartKind.cumulative,
        ),
      ),
    if (movingDays != null)
      (
        name: '$movingDays-day average',
        values: aggregate(stats.rolling(tracker, span, movingDays)),
      ),
    if (tracker.kind == TrackerKind.limit)
      (
        name: 'Limit',
        values: [
          for (final part in windows)
            if (!part.start.isAfter(data.span.end) &&
                !part.end.isBefore(data.span.start))
              stats.facts.trackers
                  .goal(tracker, earlier(part.end, data.span.end))
                  ?.limit
                  ?.toDouble()
            else
              null,
        ],
      ),
  ];
  return DataChart(
    [for (final part in windows) spanLabel(context, part)],
    spec,
    unit: unit,
    kind: kind,
    format: tracker.kind == TrackerKind.time
        ? (number) => timeOfDay(number.round() % 1440).format(context)
        : null,
  );
}

class TrackerDetails extends StatelessWidget {
  const TrackerDetails(this.stats, this.tracker, this.span, {super.key});
  final Statistics stats;
  final Tracker tracker;
  final DateSpan span;

  @override
  Widget build(BuildContext context) {
    final data = stats.tracker(tracker, span);
    final kind = tracker.kind;
    final dates = MaterialLocalizations.of(context);
    final progress = data.progress;
    final goals = data.weeks.where((week) => week.eligible).toList();
    String number(double? value) => value == null ? 'N/A' : shortNumber(value);
    String localTime(double value) =>
        timeOfDay(value.round() % 1440).format(context);
    final meanTime = kind == TrackerKind.time
        ? circularTime(data.numbers.map((e) => e.value))
        : null;
    final violations = kind == TrackerKind.limit
        ? data.numbers.where((entry) {
            final limit = stats.facts.trackers.goal(tracker, entry.day)?.limit;
            return limit != null && entry.value > limit;
          }).length
        : 0;
    final evaluated = kind == TrackerKind.limit
        ? data.numbers
              .where(
                (entry) =>
                    stats.facts.trackers.goal(tracker, entry.day)?.limit !=
                    null,
              )
              .length
        : 0;
    return Panel(
      tracker.title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 7,
        children: [
          if (tracker.archived != null)
            Text('Archived ${dates.formatCompactDate(tracker.archived!)}'),
          if (kind == TrackerKind.boolean && data.eligible == 0)
            const Text('No data in this period')
          else if (kind == TrackerKind.boolean) ...[
            Text(
              '${data.positive} Yes \u00b7 ${data.eligible - data.positive} No',
            ),
            Text(
              'Positive marks ${percent(fraction(data.positive, data.eligible))}',
            ),
          ] else if (kind == TrackerKind.daily) ...[
            Text(
              'Adherence ${percent(fraction(data.positive, data.eligible))}',
            ),
            Text('${data.positive} / ${data.eligible} eligible days'),
          ] else if (kind == TrackerKind.weekly) ...[
            Text(
              '${goals.where((week) => week.count >= week.target).length} / ${goals.length} eligible goals met',
            ),
          ] else if (kind == TrackerKind.time)
            Text(
              'Mean local time ${meanTime == null ? 'N/A' : localTime(meanTime)}',
            )
          else if (kind != TrackerKind.text) ...[
            if (kind == TrackerKind.duration || kind == TrackerKind.counter)
              Text(
                'Total ${number(data.numbers.isEmpty ? null : data.sum)} ${tracker.unit.label}',
              ),
            Text(
              'Mean ${number(data.average)} · Min ${number(data.minimum)} · Max ${number(data.maximum)}',
            ),
            if (data.numbers.length >= 3)
              Text(
                'First to last ${number(data.numbers.last.value - data.numbers.first.value)} ${tracker.unit.label}',
              ),
            if (kind == TrackerKind.limit)
              Text(
                'Within limit ${percent(fraction(evaluated - violations, evaluated))} · $violations exceeded',
              ),
          ],
          if (progress != null)
            Text(
              'Current ${progress.current} · Best ${progress.best} ${kind == TrackerKind.weekly ? 'weeks' : 'days'}',
            ),
          Text(
            '${data.entries.length} recorded values · ${data.eligible} eligible days',
          ),
          if (data.eligible > 0 || data.entries.isNotEmpty)
            _EntryHistory(data, stats, localTime),
        ],
      ),
      detail: tracker.kind.label,
    );
  }
}

class _EntryHistory extends StatefulWidget {
  const _EntryHistory(this.data, this.stats, this.localTime);
  final TrackerStatistics data;
  final Statistics stats;
  final String Function(double) localTime;
  @override
  State<_EntryHistory> createState() => _EntryHistoryState();
}

class _EntryHistoryState extends State<_EntryHistory> {
  int shown = 10;
  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    final tracker = widget.data.tracker;
    final kind = tracker.kind;
    final data = widget.data;
    final Iterable<String> entries;
    final int count;
    if (kind == TrackerKind.weekly) {
      entries = data.weeks.reversed.map(
        (week) =>
            '${dates.formatCompactDate(week.monday)} · ${week.count} / ${week.target}${week.frozen ? ' · Frozen' : ''}',
      );
      count = data.weeks.length;
    } else if (kind.checkable) {
      final span = data.span;
      count = calendarDays(span);
      entries = Iterable.generate(count, (i) {
        final date = localDay(span.end, -i);
        final conditions = widget.stats.facts.trackers.conditions(date);
        final value = widget.stats.facts.trackers.value(tracker, date) == true;
        final label =
            kind == TrackerKind.daily &&
                widget.stats.facts.trackers.protectsMiss(tracker, date)
            ? conditions.frozen
                  ? 'Frozen'
                  : 'Protected'
            : value
            ? 'Yes'
            : 'No';
        return '${dates.formatCompactDate(date)} · $label';
      });
    } else {
      count = data.entries.length;
      entries = data.entries.reversed.map((item) {
        final value = kind == TrackerKind.time
            ? widget.localTime((item.value as num).toDouble())
            : item.value;
        final limit = kind == TrackerKind.limit
            ? widget.stats.facts.trackers.goal(tracker, item.day)?.limit
            : null;
        return '${dates.formatCompactDate(item.day)} · $value${limit == null ? '' : ' · Limit $limit'}';
      });
    }
    if (count == 0) return const SizedBox.shrink();
    return Column(
      spacing: 5,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        for (final entry in entries.take(shown)) Text(entry),
        if (shown < count)
          TextButton(
            onPressed: () => setState(() => shown += 30),
            child: const Text('Show older entries'),
          ),
      ],
    );
  }
}
