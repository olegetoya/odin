import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import '../trackers/day_conditions.dart';
import '../trackers/habit_progress.dart';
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
      detail: data.conditions(day).frozen ? 'Habits frozen' : null,
      titleAction: PopupMenuButton<bool>(
        tooltip: 'Tracker actions',
        icon: const Icon(Icons.more_horiz),
        onSelected: (_) => changeIllnessFreeze(context, data, repository),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: true,
            child: Text(
              data.freezeActive ? 'End illness freeze' : 'Illness freeze',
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
    final progress = tracker.kind.habit
        ? HabitProgress.calculate(tracker, data, day)
        : null;
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          if (checkable)
            Checkbox(
              semanticLabel: tracker.kind.habit
                  ? 'Complete ${tracker.title}'
                  : 'Mark ${tracker.title} yes or no',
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
          if (tracker.kind == TrackerKind.weekly &&
              progress != null &&
              progress.weekTarget > 0)
            SizedBox(
              width: 52,
              child: Column(
                spacing: 4,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${progress.weekCount} / ${progress.weekTarget}',
                    maxLines: 1,
                  ),
                  LinearProgressIndicator(
                    value: (progress.weekCount / progress.weekTarget)
                        .clamp(0, 1)
                        .toDouble(),
                    minHeight: 4,
                  ),
                ],
              ),
            )
          else if (progress != null)
            Flexible(
              child: Text(
                'Streak ${progress.current}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: secondary),
              ),
            )
          else if (!checkable)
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
