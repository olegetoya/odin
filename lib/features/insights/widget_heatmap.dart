import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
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
    this.yearOverview = false,
    this.openDay,
    super.key,
  });
  final Statistics stats;
  final WidgetSource source;
  final DateSpan range;
  final bool monthly, yearOverview;
  final ValueChanged<DateTime>? openDay;

  @override
  State<WidgetHeatmap> createState() => _WidgetHeatmapState();
}

class _WidgetHeatmapState extends State<WidgetHeatmap> {
  DateTime? selection;
  int? selectedYear;

  @override
  void didUpdateWidget(WidgetHeatmap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.range != oldWidget.range ||
        widget.source.id != oldWidget.source.id ||
        widget.yearOverview != oldWidget.yearOverview) {
      selection = null;
      selectedYear = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final WidgetHeatmap(:stats, :source, :range, :monthly, :openDay) = widget;
    final elapsed = stats.elapsed(range);
    if (calendarDays(elapsed) == 0) {
      return const Text('No elapsed dates in this period.');
    }
    final end = range.end;
    final month = selection ?? DateTime(end.year, end.month);
    final monthEnd = DateTime(month.year, month.month + 1, 0);
    final item = source.tracker;
    final tracker = item == null ? null : stats.tracker(item, elapsed);
    final low = tracker?.minimum ?? 0;
    final high = source.general == GeneralSource.tasks
        ? stats.facts.tasks
              .between(elapsed.start, elapsed.end)
              .entries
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
        status: condition.frozen ? 'Frozen · $status' : status,
        intensity: intensity,
        marker: condition.frozen
            ? 'F'
            : value == null
            ? noPlan
                  ? '–'
                  : '◦'
            : '',
      );
    }

    const legend =
        'Low to high · ◦ No data · – No plan · · Future · · F Frozen';
    if (!monthly) {
      return PagedActivityBoard(stats, range, openDay, datum, legend);
    }
    final yearOverview = widget.yearOverview || calendarDays(range) > 92;
    final year = selectedYear ?? end.year;
    if (yearOverview && selection == null) {
      return _yearOverview(context, year, datum);
    }
    final dates = MaterialLocalizations.of(context);
    return Column(
      spacing: 10,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (yearOverview)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() {
                selectedYear = month.year;
                selection = null;
              }),
              icon: const Icon(Icons.arrow_back),
              label: Text('${month.year} overview'),
            ),
          ),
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
                          if (!inSpan(date, range)) {
                            return SizedBox.square(dimension: side);
                          }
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
                              key: ValueKey(date),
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
                                          color: color.computeLuminance() > .20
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

  Widget _yearOverview(
    BuildContext context,
    int year,
    HeatDatum Function(DateTime) datum,
  ) {
    final range = widget.range;
    final formats = MaterialLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    Widget summary(int month) {
      final start = DateTime(year, month);
      final end = DateTime(year, month + 1, 0);
      if (start.isAfter(range.end) || end.isBefore(range.start)) {
        return const SizedBox(height: 44);
      }
      var count = 0;
      var total = 0.0;
      final last = earlier(end, earlier(range.end, widget.stats.today));
      for (
        var date = later(start, range.start);
        !date.isAfter(last);
        date = localDay(date, 1)
      ) {
        final intensity = datum(date).intensity;
        if (intensity != null) {
          count++;
          total += intensity;
        }
      }
      final backgroundColor = count == 0
          ? raised
          : Color.lerp(raised, accent, .18 + .62 * total / count)!;
      final monthLabel = formats.formatShortMonthDay(start).split(' ').first;
      return Tooltip(
        message:
            '${formats.formatMonthYear(start)} · ${count == 0 ? 'No data' : '$count dates with values'}',
        child: OutlinedButton(
          onPressed: () => setState(() => selection = start),
          style: OutlinedButton.styleFrom(
            backgroundColor: backgroundColor,
            foregroundColor: backgroundColor.computeLuminance() > .20
                ? background
                : Theme.of(context).colorScheme.onSurface,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          child: Text(monthLabel, textAlign: TextAlign.center),
        ),
      );
    }

    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous heatmap year',
              onPressed: year > range.start.year
                  ? () => setState(() => selectedYear = year - 1)
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(child: Text('$year', textAlign: TextAlign.center)),
            IconButton(
              tooltip: 'Next heatmap year',
              onPressed: year < range.end.year
                  ? () => setState(() => selectedYear = year + 1)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const Text(
          'Monthly average intensity · Open a month to view its days',
          style: TextStyle(color: secondary),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final columns =
                box.maxWidth >= 280 * MediaQuery.textScalerOf(context).scale(1)
                ? 4
                : 3;
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var month = 1; month <= 12; month++)
                  SizedBox(
                    width: (box.maxWidth - 6 * (columns - 1)) / columns,
                    child: summary(month),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class PagedActivityBoard extends StatefulWidget {
  const PagedActivityBoard(
    this.stats,
    this.range,
    this.openDay,
    this.detailFor,
    this.legend, {
    super.key,
  });
  final Statistics stats;
  final DateSpan range;
  final ValueChanged<DateTime>? openDay;
  final HeatDatum Function(DateTime) detailFor;
  final String legend;

  @override
  State<PagedActivityBoard> createState() => _PagedActivityBoardState();
}

class _PagedActivityBoardState extends State<PagedActivityBoard> {
  int offset = 0;

  @override
  void didUpdateWidget(PagedActivityBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.range != widget.range) offset = 0;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final PagedActivityBoard(:stats, :range, :openDay, :detailFor, :legend) =
          widget;
      final cell = Theme.of(context).visualDensity == VisualDensity.compact
          ? OdinLayout.compactCell
          : OdinLayout.comfortableCell;
      final usable = box.maxWidth - 2 * (Panel.inset + Panel.outline) - 24;
      final capacity = (usable / (cell + OdinLayout.boardGap)).floor().clamp(
        1,
        53,
      );
      final firstWeek = weekStart(range.start);
      final lastWeek = weekStart(range.end);
      final total = (calendarDays((start: firstWeek, end: lastWeek)) / 7)
          .ceil();
      final pages = (total / capacity).ceil();
      final page = offset.clamp(0, pages - 1);
      final weekEnd = localDay(lastWeek, -7 * page * capacity);
      final shown = math.min(capacity, total - page * capacity);
      final first = later(range.start, localDay(weekEnd, -7 * (shown - 1)));
      final last = earlier(range.end, localDay(weekEnd, 6));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pages > 1)
            Row(
              children: [
                IconButton(
                  tooltip: 'Earlier weeks',
                  onPressed: page + 1 < pages
                      ? () => setState(() => offset = page + 1)
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${spanLabel(context, (start: first, end: last))} · ${pages - page}/$pages',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Later weeks',
                  onPressed: page > 0
                      ? () => setState(() => offset = page - 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ActivityBoard(
            stats.facts.tasks,
            stats.today,
            openDay ?? (_) {},
            end: last,
            visibleWeeks: shown,
            selectedDates: range,
            detailFor: detailFor,
            legend: legend,
          ),
        ],
      );
    },
  );
}
