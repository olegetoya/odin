import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/panel_preview.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../insights/statistics.dart';
import '../today/dashboard.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_card.dart';
import '../trackers/tracker_value_input.dart';

class CalendarPeriodTrackers extends StatefulWidget {
  const CalendarPeriodTrackers(
    this.stats,
    this.span,
    this.openDay, {
    this.freezeAction,
    super.key,
  });

  final Statistics stats;
  final DateSpan span;
  final ValueChanged<DateTime> openDay;
  final Widget? freezeAction;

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
    if (trackers.length <= OdinLayout.todayLimit) expanded = false;
    return Panel(
      'Trackers',
      const SizedBox.shrink(),
      minimumHeaderHeight: 48,
      trailingTitleAction: true,
      titleAction: widget.freezeAction,
      buildPreview: (header) => PanelPreview(
        header: header,
        label: 'trackers',
        rows: [
          for (final tracker in trackers)
            _tracker(context, stats.tracker(tracker, span)),
        ],
        empty: const Text('No applicable trackers.'),
        expanded: expanded,
        toggle: () => setState(() => expanded = !expanded),
      ),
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
      detail: Text(
        lines.join('\n'),
        style: TextStyle(color: context.odin.secondary),
      ),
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
