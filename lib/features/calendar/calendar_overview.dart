import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/date_time.dart';
import '../../app/obsidian.dart';
import '../insights/statistics.dart';
import '../today/dashboard.dart';

class CalendarPeriodOverview extends StatelessWidget {
  const CalendarPeriodOverview(
    this.stats,
    this.span, {
    required this.onClear,
    required this.compact,
    super.key,
  });

  final Statistics stats;
  final DateSpan span;
  final VoidCallback onClear;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final future = span.start.isAfter(stats.today);
    final days = calendarDays(span);
    final actual = future ? null : stats.totals(span);
    final perfect = actual?.perfect ?? 0;
    final status = future
        ? 'Upcoming period'
        : span.end.isBefore(stats.today)
        ? '$perfect perfect ${perfect == 1 ? 'day' : 'days'}'
        : '${calendarDays(stats.elapsed(span))} of $days days elapsed';
    final localization = MaterialLocalizations.of(context);

    return CalendarOverview(
      key: const ValueKey('Calendar period summary'),
      title: 'Period overview',
      dates: formatCalendarRange(localization, span),
      caption: '$days ${days == 1 ? 'day' : 'days'} selected',
      status: status,
      compact: compact,
      tasks: actual?.tasks ?? (completed: 0, planned: 0),
      habits: (done: actual?.dailyDone ?? 0, total: actual?.dailyDue ?? 0),
      futurePlannedTasks: future
          ? stats.facts.tasks
                .between(span.start, span.end)
                .values
                .fold<int>(0, (total, tasks) => total + tasks.length)
          : null,
      trailingTitleAction: true,
      titleAction: IconButton(
        onPressed: onClear,
        tooltip: 'Clear date range',
        icon: const Icon(Icons.close),
      ),
    );
  }
}

String formatCalendarRange(MaterialLocalizations localization, DateSpan span) {
  final (start, end) = (span.start, span.end);
  final last = localization.formatCompactDate(end);
  if (start == end) return last;
  final first = localization.formatCompactDate(start);
  if (start.year != end.year || localization is! OdinDateLocalizations) {
    return '$first\u2013$last';
  }
  final sameMonth = start.month == end.month;
  final (left, right) = switch (localization.format) {
    OdinDateFormat.dots => (sameMonth ? 'dd' : 'dd.MM', 'dd.MM.yyyy'),
    OdinDateFormat.dayFirst => (sameMonth ? 'dd' : 'dd/MM', 'dd/MM/yyyy'),
    OdinDateFormat.monthFirst => (
      'MM/dd',
      sameMonth ? 'dd/yyyy' : 'MM/dd/yyyy',
    ),
    OdinDateFormat.iso => ('yyyy-MM-dd', sameMonth ? 'dd' : 'MM-dd'),
    OdinDateFormat.monthName => (sameMonth ? 'dd' : 'dd MMM', 'dd MMM yyyy'),
  };
  return '${DateFormat(left, 'en_US').format(start)}\u2013'
      '${DateFormat(right, 'en_US').format(end)}';
}

class CalendarOverview extends StatelessWidget {
  const CalendarOverview({
    required this.title,
    required this.dates,
    required this.caption,
    required this.status,
    required this.compact,
    required this.tasks,
    required this.habits,
    required this.titleAction,
    this.trailingTitleAction = false,
    this.futurePlannedTasks,
    super.key,
  });

  final String title, dates, caption, status;
  final bool compact, trailingTitleAction;
  final TaskCounts tasks;
  final ({int done, int total}) habits;
  final int? futurePlannedTasks;
  final Widget titleAction;

  @override
  Widget build(BuildContext context) {
    final taskRate = fraction(tasks.completed, tasks.planned);
    final habitRate = fraction(habits.done, habits.total);
    final planned = futurePlannedTasks;
    final taskMetric = _OverviewMetric(
      label: 'Task completion',
      value: percent(taskRate),
      progress: taskRate,
      detail: planned == null
          ? '${tasks.completed} / ${tasks.planned} tasks completed'
          : '$planned tasks planned',
      compact: compact,
    );
    final habitMetric = _OverviewMetric(
      label: 'Daily habits',
      value: habitRate == null ? 'N/A' : '${habits.done} / ${habits.total}',
      progress: habitRate,
      compact: compact,
    );
    final theme = Theme.of(context).textTheme;
    return Panel(
      title,
      Column(
        spacing: compact ? 6 : 3,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(dates, style: compact ? theme.titleLarge : theme.titleMedium),
          Text(caption, style: TextStyle(color: context.odin.secondary)),
          Text(status),
          if (compact) ...[
            Divider(color: context.odin.border, height: 8),
            Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: taskMetric),
                Expanded(child: habitMetric),
              ],
            ),
          ] else ...[
            taskMetric,
            habitMetric,
          ],
        ],
      ),
      headerGap: 4,
      titleAction: titleAction,
      trailingTitleAction: trailingTitleAction,
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.label,
    required this.value,
    required this.progress,
    required this.compact,
    this.detail,
  });

  final String label, value;
  final double? progress;
  final bool compact;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      spacing: compact ? 5 : 2,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: TextStyle(color: context.odin.secondary)),
        Text(
          value,
          style:
              (compact
                      ? theme.textTheme.titleLarge
                      : theme.textTheme.titleSmall)
                  ?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: progress == null
                        ? context.odin.secondary
                        : theme.colorScheme.primary,
                  ),
        ),
        if (progress == null)
          SizedBox(
            height: 4,
            child: ColoredBox(color: context.odin.progressTrack),
          )
        else
          LinearProgressIndicator(
            value: progress,
            minHeight: progressThickness,
            semanticsLabel: label,
          ),
        if (detail != null)
          Text(
            detail!,
            style: TextStyle(color: context.odin.secondary, fontSize: 12),
          ),
      ],
    );
  }
}
