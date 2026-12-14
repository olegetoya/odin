import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../tasks/task_dialogs.dart' show timeOfDay;
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../today/dashboard.dart';
import '../trackers/tracker.dart';
import '../reviews/review_facts.dart';
import 'analytics_widget.dart';
import 'analytics_panels.dart';
import 'charts.dart';
import 'statistics.dart';

class WidgetHeatmap extends StatelessWidget {
  const WidgetHeatmap(
    this.stats,
    this.source,
    this.range, {
    this.openDay,
    this.titleAction,
    super.key,
  });
  final Statistics stats;
  final WidgetSource source;
  final DateSpan range;
  final ValueChanged<DateTime>? openDay;
  final Widget? titleAction;

  @override
  Widget build(BuildContext context) {
    final elapsed = stats.elapsed(range);
    if (calendarDays(elapsed) == 0) {
      return titleAction == null
          ? const Text('No elapsed dates in this period.')
          : Panel(
              'Activity board',
              const Text('No elapsed dates in this period.'),
              titleAction: titleAction,
            );
    }
    final item = source.tracker;
    final tracker = item == null ? null : stats.tracker(item, elapsed);
    final rating = item?.kind == TrackerKind.rating;
    final low = rating ? 1.0 : tracker?.minimum ?? 0;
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
        : rating
        ? 10.0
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
          _ => null,
        };
      } else {
        final planned = day.tasks.isNotEmpty;
        noPlan =
            !planned &&
            (source.general == GeneralSource.taskRate ||
                source.general == GeneralSource.tasks ||
                source.general == GeneralSource.perfect);
        value = switch (source.general) {
          GeneralSource.taskRate =>
            planned ? day.completeTasks / day.tasks.length : null,
          GeneralSource.tasks => planned ? day.completeTasks.toDouble() : null,
          GeneralSource.habitRate => fraction(
            day.requiredHabits
                .where(
                  (habit) => stats.facts.trackers.value(habit, date) == true,
                )
                .length,
            day.requiredHabits.length,
          ),
          GeneralSource.reports =>
            day.completed
                ? 1
                : day.reviewRequired
                ? 0
                : null,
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
          : item?.kind == TrackerKind.time
          ? timeOfDay(value.toInt()).format(context)
          : source.general == GeneralSource.taskRate ||
                source.general == GeneralSource.habitRate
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
    return PagedActivityBoard(
      stats,
      range,
      openDay,
      datum,
      legend,
      titleAction: titleAction,
    );
  }
}

const taskCompletionBoardTitle = 'Task completion board';
const standardTaskBoardId = 'standard:board';

extension StandardTaskBoard on AnalyticsWidgetDefinition {
  bool get isTaskCompletionBoard =>
      id == standardTaskBoardId &&
      view == WidgetView.board &&
      sourceId == GeneralSource.taskRate.id;
}

class TaskCompletionBoard extends StatelessWidget {
  const TaskCompletionBoard(
    this.stats,
    this.range,
    this.openDay, {
    this.titleAction,
    super.key,
  });

  final Statistics stats;
  final DateSpan range;
  final ValueChanged<DateTime>? openDay;
  final Widget? titleAction;

  HeatDatum _datum(DateTime date) {
    if (date.isAfter(stats.today)) {
      return (status: 'Future', intensity: null, marker: '·');
    }
    final value = stats.facts.tasks.completionOn(date);
    final frozen = stats.facts.trackers.conditions(date).frozen;
    final noData = date.isBefore(stats.first);
    final status = value != null
        ? percent(value)
        : noData
        ? 'No data'
        : 'No plan';
    return (
      status: frozen ? 'Frozen · $status' : status,
      intensity: value,
      marker: frozen
          ? 'F'
          : value != null
          ? ''
          : noData
          ? '◦'
          : '–',
    );
  }

  @override
  Widget build(BuildContext context) => PagedActivityBoard(
    stats,
    range,
    openDay,
    _datum,
    '0–100% · – No plan · ◦ No data · · Future · F Frozen',
    titleAction: titleAction,
    fillWeeks: true,
  );
}

class PagedActivityBoard extends StatefulWidget {
  const PagedActivityBoard(
    this.stats,
    this.range,
    this.openDay,
    this.detailFor,
    this.legend, {
    this.titleAction,
    this.fillWeeks = false,
    super.key,
  });
  final Statistics stats;
  final DateSpan range;
  final ValueChanged<DateTime>? openDay;
  final HeatDatum Function(DateTime) detailFor;
  final String legend;
  final Widget? titleAction;
  final bool fillWeeks;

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
      final fill = widget.fillWeeks;
      final usable =
          box.maxWidth -
          2 * (Panel.inset + Panel.outline) -
          ActivityBoard.weekdayWidth;
      final capacity = (usable / (cell + OdinLayout.boardGap)).floor().clamp(
        1,
        53,
      );
      final firstWeek = weekStart(
        fill ? earlier(stats.first, range.start) : range.start,
      );
      final lastWeek = weekStart(
        fill && !range.start.isAfter(stats.today)
            ? earlier(range.end, stats.today)
            : range.end,
      );
      final total = (calendarDays((start: firstWeek, end: lastWeek)) / 7)
          .ceil();
      final pages = math.max(1, (total / capacity).ceil());
      final page = offset.clamp(0, pages - 1);
      final weekEnd = localDay(lastWeek, -7 * page * capacity);
      final shown = fill
          ? capacity
          : math.min(capacity, total - page * capacity);
      final start = localDay(weekEnd, -7 * (shown - 1));
      final end = localDay(weekEnd, 6);
      final first = fill ? start : later(range.start, start);
      final last = fill ? end : earlier(range.end, end);
      Widget arrow({required bool earlier}) => IconButton(
        tooltip: earlier ? 'Earlier weeks' : 'Later weeks',
        onPressed: (earlier ? page + 1 < pages : page > 0)
            ? () => setState(() => offset = page + (earlier ? 1 : -1))
            : null,
        icon: Icon(
          earlier ? Icons.chevron_left : Icons.chevron_right,
          size: 18,
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!fill && pages > 1)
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
            selectedDates: fill ? null : range,
            title: fill ? taskCompletionBoardTitle : 'Activity board',
            displayedRange: fill
                ? spanLabel(context, (start: first, end: last))
                : null,
            pager: fill && pages > 1
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [arrow(earlier: true), arrow(earlier: false)],
                  )
                : null,
            detailFor: detailFor,
            legend: legend,
            titleAction: widget.titleAction,
          ),
        ],
      );
    },
  );
}
