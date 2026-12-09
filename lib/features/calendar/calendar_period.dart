import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../insights/statistics.dart';
import '../tasks/schedule_conflicts.dart';
import '../tasks/task.dart';
import '../today/dashboard.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_card.dart';
import 'calendar_day_status.dart';
import '../trackers/tracker_value_input.dart';

class CalendarPeriodOverview extends StatelessWidget {
  const CalendarPeriodOverview(this.stats, this.span, {super.key});

  final Statistics stats;
  final DateSpan span;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final startDate = DateFormat.MMMd(locale).format(span.start);
    final endDate = DateFormat.yMMMd(locale).format(span.end);
    final days = calendarDays(span);
    final futureStart = later(span.start, localDay(stats.today, 1));
    final future = !futureStart.isAfter(span.end);
    final actual = span.start.isAfter(stats.today) ? null : stats.totals(span);
    final tasks = stats.facts.tasks;
    final planned = future ? tasks.between(futureStart, span.end) : null;
    final conflictDates = <DateTime>{};
    var count = 0, timed = 0, minutes = 0;
    for (final entry
        in planned?.entries ?? const <MapEntry<DateTime, List<Task>>>[]) {
      count += entry.value.length;
      final nearby = [
        ...tasks.on(localDay(entry.key, -1)),
        ...entry.value,
        ...tasks.on(localDay(entry.key, 1)),
      ];
      for (final task in entry.value) {
        final duration = task.draft.duration;
        if (duration != null) {
          timed++;
          minutes += duration;
        }
        if (!conflictDates.contains(entry.key) &&
            conflictsFor(
              entry.key,
              task.draft,
              nearby,
              excludeId: task.id,
            ).isNotEmpty) {
          conflictDates.add(entry.key);
        }
      }
    }
    return Panel(
      'Period overview',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 9,
        children: [
          Text(
            days == 1 ? endDate : '$startDate\u2013$endDate',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '$days ${days == 1 ? 'day' : 'days'}',
            style: const TextStyle(color: secondary),
          ),
          if (actual != null) ...[
            if (future) const Text('Results so far'),
            _Metric(
              'Task completion',
              percent(actual.completion),
              '${actual.tasks.completed} / ${actual.tasks.planned} tasks completed',
            ),
            _Metric('Habit adherence', percent(actual.adherence)),
            _Metric('Perfect days', '${actual.perfect}'),
            if (inSpan(stats.today, span) &&
                calendarDayStatus(
                      stats.day(stats.today),
                      stats.today,
                      stats.facts.history.firstUse,
                    ).label ==
                    'In progress')
              const Text(
                'Today in progress',
                style: TextStyle(color: secondary),
              ),
          ],
          if (planned != null) ...[
            const Divider(color: border, height: 8),
            if (actual != null) const Text('Upcoming plan'),
            if (OdinLayout.windows) ...[
              _Metric('Planned tasks', '$count'),
              _scheduled(timed, count, minutes),
            ] else
              Row(
                spacing: 10,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _Metric('Planned tasks', '$count')),
                  Expanded(child: _scheduled(timed, count, minutes)),
                ],
              ),
            _Metric('Schedule conflicts', '${conflictDates.length} dates'),
          ],
        ],
      ),
      key: const ValueKey('Calendar period summary'),
    );
  }

  Widget _scheduled(int timed, int count, int minutes) => _Metric(
    'Scheduled time',
    timed == 0 ? 'N/A' : '${minutes ~/ 60}h ${minutes % 60}m',
    count == 0
        ? null
        : '$timed / $count tasks with duration.'
              '${timed == 0 ? '' : ' Overlaps count separately.'}',
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, [this.detail]);

  final String label, value;
  final String? detail;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: secondary)),
      Text(
        value,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: value == 'N/A'
              ? secondary
              : Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (detail != null)
        Text(detail!, style: const TextStyle(color: secondary, fontSize: 12)),
    ],
  );
}

class CalendarPeriodTrackers extends StatefulWidget {
  const CalendarPeriodTrackers(
    this.stats,
    this.span,
    this.openDay, {
    super.key,
  });

  final Statistics stats;
  final DateSpan span;
  final ValueChanged<DateTime> openDay;

  @override
  State<CalendarPeriodTrackers> createState() => _CalendarPeriodTrackersState();
}

class _CalendarPeriodTrackersState extends State<CalendarPeriodTrackers> {
  bool expanded = false;

  Statistics get stats => widget.stats;
  DateSpan get span => widget.span;
  TrackerSnapshot get snapshot => stats.facts.trackers;

  @override
  Widget build(BuildContext context) {
    final trackers = snapshot.trackers
        .where(
          (tracker) =>
              !tracker.start.isAfter(span.end) &&
              !(tracker.archived?.isBefore(span.start) ?? false),
        )
        .toList();
    final count = OdinLayout.todayLimit;
    return Panel(
      'Trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trackers.isEmpty) const Text('No applicable trackers.'),
          for (final tracker in trackers.take(
            expanded ? trackers.length : count,
          ))
            _tracker(context, stats.tracker(tracker, span)),
        ],
      ),
      footer: trackers.length > count
          ? TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(expanded ? 'Show less' : 'Show all trackers'),
            )
          : null,
    );
  }

  Widget _tracker(BuildContext context, TrackerStatistics data) {
    final tracker = data.tracker;
    final future = (
      start: later(later(span.start, tracker.start), localDay(stats.today, 1)),
      end: earlier(span.end, tracker.archived ?? span.end),
    );
    final goals = data.weeks.where((week) => week.eligible).toList();
    final partial = data.weeks
        .where(
          (week) =>
              week.monday.isBefore(data.span.start) ||
              localDay(week.monday, 6).isAfter(data.span.end) ||
              !localDay(week.monday, 6).isBefore(stats.today),
        )
        .lastOrNull;
    final closed = goals
        .where(
          (week) =>
              !week.monday.isBefore(data.span.start) &&
              !localDay(week.monday, 6).isAfter(data.span.end),
        )
        .toList();
    final meanTime = tracker.kind == TrackerKind.time
        ? circularTime(data.numbers.map((entry) => entry.value))
        : null;
    final n = data.entries.length;
    final value = switch (tracker.kind) {
      TrackerKind.daily =>
        '${data.positive} / ${data.eligible} days \u00b7 ${percent(fraction(data.positive, data.eligible))}',
      TrackerKind.weekly => [
        if (closed.isNotEmpty)
          '${closed.where((week) => week.count >= week.target).length} / ${closed.length} weekly goals',
        if (partial != null)
          'Partial week \u00b7 ${data.entries.where((entry) => entry.value == true && !entry.day.isBefore(partial.monday) && !entry.day.isAfter(localDay(partial.monday, 6))).length} / ${partial.target}',
      ].join('\n'),
      TrackerKind.boolean => '$n entries \u00b7 ${data.positive} yes',
      TrackerKind.counter => '${data.sum.round()} total',
      TrackerKind.duration => trackerValue(context, tracker, data.sum.round()),
      TrackerKind.numeric || TrackerKind.rating =>
        data.average == null
            ? 'N/A'
            : '${trackerValue(context, tracker, data.average)} average \u00b7 $n / ${data.eligible} days',
      TrackerKind.limit =>
        '${data.numbers.where((entry) {
          final limit = snapshot.goal(tracker, entry.day)?.limit;
          return limit != null && entry.value > limit;
        }).length} over limit',
      TrackerKind.time =>
        meanTime == null
            ? 'N/A'
            : '${trackerValue(context, tracker, meanTime.round() % 1440)} average',
      TrackerKind.text => '$n records',
    };
    final lines = [
      if (!data.span.start.isAfter(data.span.end))
        if (value.isEmpty || n == 0 && !tracker.kind.habit)
          'No records'
        else
          value,
      if (calendarDays(future) > 0)
        switch (tracker.kind) {
          TrackerKind.daily =>
            '${calendarDays(future)} upcoming applicable days',
          TrackerKind.weekly =>
            'Upcoming goal: ${snapshot.goal(tracker, future.start)?.target ?? 1} per week',
          _ => 'No measurements on upcoming dates',
        },
    ];
    return TrackerCard(
      tracker: tracker,
      detail: Text(lines.join('\n'), style: const TextStyle(color: secondary)),
      actions: IconButton(
        tooltip: 'History for ${tracker.title}',
        icon: const Icon(Icons.chevron_right, size: 18),
        onPressed: () => _history(context, data),
      ),
    );
  }

  Future<void> _history(BuildContext context, TrackerStatistics data) async {
    final selected = await showDialog<DateTime>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(data.tracker.title),
        content: SizedBox(
          width: 360,
          height: 280,
          child: data.entries.isEmpty
              ? const Text('No records')
              : ListView.builder(
                  itemCount: data.entries.length,
                  itemBuilder: (context, index) {
                    final entry = data.entries[data.entries.length - 1 - index];
                    return ListTile(
                      title: Text(
                        MaterialLocalizations.of(context)
                            .formatFullDate(entry.day),
                      ),
                      subtitle: Text(
                        trackerValue(context, data.tracker, entry.value),
                      ),
                      onTap: () => Navigator.pop(context, entry.day),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context, later(span.start, data.tracker.start)),
            child: const Text('Open first applicable day'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (mounted && selected != null) widget.openDay(selected);
  }
}
