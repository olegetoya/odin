import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/layout.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_card.dart';
import '../trackers/tracker_repository.dart';
import '../trackers/tracker_row.dart';

class TodayTrackers extends StatefulWidget {
  const TodayTrackers(this.day, this.data, this.repository, {super.key});
  final DateTime day;
  final TrackerSnapshot data;
  final TrackerRepository repository;

  @override
  State<TodayTrackers> createState() => _TodayTrackersState();
}

class _TodayTrackersState extends State<TodayTrackers> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final TodayTrackers(:day, :data, :repository) = widget;
    final listed = data.trackers
        .where((tracker) => tracker.archived == null && tracker.covers(day))
        .toList();
    final limit = OdinLayout.todayLimit;
    if (listed.length <= limit) expanded = false;
    return Panel(
      'Today’s trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (listed.isEmpty) const Text('No active trackers.'),
          for (final tracker in listed.take(expanded ? listed.length : limit))
            ConstrainedBox(
              key: ValueKey((tracker.id, day)),
              constraints: const BoxConstraints(
                maxWidth: TrackerCard.maxDesktopWidth,
              ),
              child: TrackerRow(
                tracker: tracker,
                day: day,
                today: day,
                data: data,
                repository: repository,
                compact: !expanded,
                showHabitStats: false,
              ),
            ),
          if (listed.length > limit)
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(expanded ? 'Show less' : 'Show all trackers'),
            ),
        ],
      ),
    );
  }
}
