import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import '../trackers/habit_line.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_editor.dart';
import '../trackers/tracker_repository.dart';
import '../trackers/tracker_row.dart';
import '../trackers/tracker_value_input.dart';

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
    return Panel(
      'Today’s trackers',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (listed.isEmpty) const Text('No active trackers.'),
          if (expanded)
            for (final tracker in listed)
              TrackerRow(
                key: ValueKey((tracker.id, day)),
                tracker: tracker,
                day: day,
                today: day,
                data: data,
                repository: repository,
              )
          else
            for (final tracker in listed.take(2)) _preview(context, tracker),
          if (listed.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(
                expanded ? 'Show fewer trackers' : 'Show all trackers',
              ),
            ),
        ],
      ),
    );
  }

  Widget _preview(BuildContext context, Tracker tracker) {
    final TodayTrackers(:day, :data, :repository) = widget;
    final value = data.value(tracker, day);
    final checkable = tracker.kind.checkable;
    if (tracker.kind.habit) {
      return HabitLine(
        key: ValueKey((tracker.id, day)),
        tracker: tracker,
        day: day,
        today: day,
        data: data,
        repository: repository,
        compact: true,
      );
    }
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          if (checkable)
            Checkbox(
              semanticLabel: 'Mark ${tracker.title} yes or no',
              value: value == true,
              onChanged: (_) => runUndoableChange(
                context,
                'Entry updated',
                () => repository.toggle(tracker.id, day),
                repository.undo,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                trackerIcons[tracker.icon],
                color: secondary,
                size: 18,
              ),
            ),
          Expanded(
            child: Text(
              tracker.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          if (!checkable)
            Flexible(
              child: Text(
                trackerValue(context, tracker, value),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: secondary),
              ),
            ),
        ],
      ),
    );
  }
}
