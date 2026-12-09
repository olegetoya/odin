import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../trackers/tracker.dart';
import '../trackers/day_conditions.dart';
import '../trackers/tracker_card.dart';
import '../trackers/tracker_repository.dart';
import '../trackers/tracker_row.dart';

class TodayTrackers extends StatefulWidget {
  const TodayTrackers(
    this.day,
    this.data,
    this.repository, {
    this.panelWidth,
    this.calendarToday,
    this.freezeAvailable = false,
    super.key,
  });
  final DateTime day;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final double? panelWidth;
  final DateTime? calendarToday;
  final bool freezeAvailable;

  @override
  State<TodayTrackers> createState() => _TodayTrackersState();
}

class _TodayTrackersState extends State<TodayTrackers> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final TodayTrackers(:day, :data, :repository, :panelWidth, :calendarToday) =
        widget;
    final onToday = calendarToday == null;
    final cardWidth = panelWidth == null
        ? null
        : math.min(
            TrackerCard.maxDesktopWidth,
            panelWidth - 2 * (Panel.inset + Panel.outline),
          );
    final listed = data.trackers
        .where(
          (tracker) =>
              (!onToday || tracker.archived == null) &&
              tracker.covers(day) &&
              (!tracker.kind.legacy || data.entry(tracker, day)?.value != null),
        )
        .toList();
    final limit = OdinLayout.todayLimit;
    if (listed.length <= limit) expanded = false;
    return Panel(
      onToday ? 'Today’s trackers' : 'Trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (listed.isEmpty)
            Text(
              onToday ? 'No active trackers.' : 'No trackers for this date.',
            ),
          for (final tracker in listed.take(expanded ? listed.length : limit))
            ConstrainedBox(
              key: ValueKey((tracker.id, day)),
              constraints: const BoxConstraints(
                maxWidth: TrackerCard.maxDesktopWidth,
              ),
              child: TrackerRow(
                tracker: tracker,
                day: day,
                today: calendarToday ?? day,
                data: data,
                repository: repository,
                compact: onToday && !expanded,
                onToday: onToday,
                showHabitStats: false,
                cardWidth: cardWidth,
              ),
            ),
        ],
      ),
      trailingTitleAction: true,
      titleAction: onToday && widget.freezeAvailable
          ? StreakFreezeButton(data, repository, compact: !OdinLayout.windows)
          : null,
      footer: listed.length > limit
          ? TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(expanded ? 'Show less' : 'Show all trackers'),
            )
          : null,
    );
  }
}
