import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../today/dashboard.dart';
import '../reviews/review_facts.dart';
import 'analytics_widget.dart';
import 'analytics_panels.dart';
import 'charts.dart';
import 'statistics.dart';

class WidgetHeatmap extends StatefulWidget {
  const WidgetHeatmap(
    this.stats,
    this.source,
    this.range, {
    required this.monthly,
    this.openDay,
    super.key,
  });
  final Statistics stats;
  final WidgetSource source;
  final DateSpan range;
  final bool monthly;
  final ValueChanged<DateTime>? openDay;

  @override
  State<WidgetHeatmap> createState() => _WidgetHeatmapState();
}

class _WidgetHeatmapState extends State<WidgetHeatmap> {
  DateTime? selection;

  @override
  void didUpdateWidget(WidgetHeatmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.range != oldWidget.range) selection = null;
  }

  @override
  Widget build(BuildContext context) {
    final WidgetHeatmap(:stats, :source, :range, :monthly, :openDay) = widget;
    final elapsed = stats.elapsed(range);
    if (calendarDays(elapsed) == 0) {
      return const Text('No elapsed dates in this period.');
    }
    final end = elapsed.end;
    final month = selection ?? DateTime(end.year, end.month);
    final monthEnd = DateTime(month.year, month.month + 1, 0);
    final item = source.tracker;
    final tracker = item == null ? null : stats.tracker(item, elapsed);
    final low = tracker?.minimum ?? 0;
    final high = source.general == GeneralSource.tasks
        ? stats.facts.tasks.days.entries
              .where((e) => inSpan(e.key, elapsed))
              .fold(
                1.0,
                (n, e) =>
                    math.max(n, stats.day(e.key).completeTasks.toDouble()),
              )
        : tracker?.maximum ?? 1;
    HeatDatum datum(DateTime date) {
      if (date.isAfter(stats.today)) {
        return (status: 'Future', intensity: null, marker: '·');
      }
      if (!inSpan(date, elapsed)) {
        return (status: 'Outside period', intensity: null, marker: ' ');
      }
      final day = stats.day(date);
      final condition = stats.facts.trackers.conditions(date);
      double? value;
      var noPlan = false;
      if (item != null) {
        final record = item.covers(date)
            ? stats.facts.trackers.value(item, date)
            : null;
        value = switch (record) {
          num n => n.toDouble(),
          bool marked => marked ? 1 : 0,
          String _ => 1,
          _ => null,
        };
      } else {
        final planned = day.tasks.isNotEmpty;
        noPlan = !planned;
        value = switch (source.general) {
          GeneralSource.taskRate =>
            planned ? day.completeTasks / day.tasks.length : null,
          GeneralSource.tasks => planned ? day.completeTasks.toDouble() : null,
          GeneralSource.perfect =>
            planned
                ? day.status(stats.today, stats.facts.history.firstUse) ==
                          DayStatus.perfect
                      ? 1
                      : 0
                : null,
          _ => null,
        };
      }
      final intensity = value == null
          ? null
          : high == low
          ? (value == 0 ? 0.0 : 1.0)
          : ((value - low) / (high - low)).clamp(0.0, 1.0);
      final status = value == null
          ? noPlan
                ? 'No plan'
                : 'No data'
          : source.general == GeneralSource.taskRate
          ? '${shortNumber(value * 100)}%'
          : shortNumber(value);
      return (
        status: condition.frozen
            ? 'Frozen · $status'
            : condition.rest != null
            ? 'Rest · $status'
            : status,
        intensity: intensity,
        marker: condition.frozen
            ? 'F'
            : condition.rest != null
            ? 'R'
            : value == null
            ? noPlan
                  ? '–'
                  : '◦'
            : '',
      );
    }

    const legend =
        'Low to high · ◦ No data · – No plan · · Future · R Rest · F Frozen';
    if (!monthly) {
      final last = selection ?? end;
      final weeks =
          (calendarDays((start: weekStart(elapsed.start), end: last)) / 7)
              .ceil();
      final count = weeks.clamp(1, 26);
      final first = later(
        elapsed.start,
        localDay(weekStart(last), -7 * (count - 1)),
      );
      Widget pageButton(String label, IconData icon, DateTime? date) =>
          IconButton(
            tooltip: label,
            icon: Icon(icon),
            onPressed: date == null
                ? null
                : () => setState(() => selection = date),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (weeks > 26 || selection != null)
            Row(
              children: [
                pageButton(
                  'Earlier weeks',
                  Icons.chevron_left,
                  first.isAfter(elapsed.start) ? localDay(first, -1) : null,
                ),
                Expanded(
                  child: Text(
                    spanLabel(context, (start: first, end: last)),
                    textAlign: TextAlign.center,
                  ),
                ),
                pageButton(
                  'Later weeks',
                  Icons.chevron_right,
                  last.isBefore(end)
                      ? earlier(end, localDay(last, 7 * 26))
                      : null,
                ),
              ],
            ),
          ActivityBoard(
            stats.facts.tasks,
            stats.today,
            openDay ?? (_) {},
            end: last,
            detailFor: datum,
            legend: legend,
            visibleWeeks: count,
          ),
        ],
      );
    }
    final dates = MaterialLocalizations.of(context);
    return Column(
      spacing: 10,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous heatmap month',
              icon: const Icon(Icons.chevron_left),
              onPressed:
                  !month.isAfter(DateTime(range.start.year, range.start.month))
                  ? null
                  : () => setState(
                      () => selection = DateTime(month.year, month.month - 1),
                    ),
            ),
            Expanded(
              child: Text(
                dates.formatMonthYear(month),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: 'Next heatmap month',
              icon: const Icon(Icons.chevron_right),
              onPressed: !monthEnd.isBefore(end)
                  ? null
                  : () => setState(
                      () => selection = DateTime(month.year, month.month + 1),
                    ),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, box) {
            final side = math.min(48.0, math.max(1.0, (box.maxWidth - 24) / 7));
            final accent = Theme.of(context).colorScheme.primary;
            return Center(
              child: SizedBox(
                width: side * 7 + 24,
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final name in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                      SizedBox(
                        width: side,
                        child: Text(name, textAlign: TextAlign.center),
                      ),
                    for (var i = 1; i < month.weekday; i++)
                      SizedBox.square(dimension: side),
                    for (var day = 1; day <= monthEnd.day; day++)
                      Builder(
                        builder: (context) {
                          final date = DateTime(month.year, month.month, day);
                          final cell = datum(date);
                          final color = cell.intensity == null
                              ? raised
                              : Color.lerp(
                                  raised,
                                  accent,
                                  .18 + .82 * cell.intensity!,
                                )!;
                          return Tooltip(
                            message:
                                '${dates.formatMediumDate(date)} · ${cell.status}',
                            child: SizedBox.square(
                              dimension: side,
                              child: InkWell(
                                onTap: openDay == null
                                    ? null
                                    : () => openDay(date),
                                child: Ink(
                                  decoration: BoxDecoration(
                                    color: color,
                                    border: Border.all(color: border),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '$day${cell.marker.trim().isEmpty ? '' : '\n${cell.marker}'}',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: color.computeLuminance() > .38
                                              ? background
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const Text(legend, style: TextStyle(color: secondary)),
      ],
    );
  }
}
