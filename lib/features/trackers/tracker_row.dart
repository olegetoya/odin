import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';

import 'habit_progress.dart';
import 'tracker.dart';
import 'tracker_editor.dart';
import 'tracker_repository.dart';
import 'tracker_value_input.dart';

class TrackerRow extends StatelessWidget {
  const TrackerRow({
    required this.tracker,
    required this.day,
    required this.today,
    required this.data,
    required this.repository,
    this.management,
    super.key,
  });

  final Tracker tracker;
  final DateTime day;
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;
  final Widget? management;

  bool get editable => tracker.covers(day) && !day.isAfter(today);

  @override
  Widget build(BuildContext context) {
    final value = data.value(tracker, day);
    final l = MaterialLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final progress = tracker.kind.habit && !day.isBefore(tracker.start)
        ? HabitProgress.calculate(
            tracker,
            data,
            day.isAfter(today) ? today : day,
          )
        : null;
    final goal = data.goal(tracker, day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                trackerIcons[tracker.icon],
                size: 19,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tracker.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              ?management,
            ],
          ),
          if (!tracker.covers(day))
            Text(
              'Starts ${l.formatMediumDate(tracker.start)}',
              style: const TextStyle(color: secondary),
            )
          else if (!editable)
            Text(
              trackerValue(context, tracker, value),
              style: const TextStyle(color: secondary),
            )
          else
            TrackerValueInput(
              key: ValueKey((tracker.id, day)),
              tracker: tracker,
              value: value,
              limit: goal?.limit,
              onSave: (value) => showUndoableChange(
                messenger,
                'Entry updated',
                () => repository.setValue(tracker.id, day, value),
                repository.undo,
              ),
              onToggle: () => showUndoableChange(
                messenger,
                'Entry updated',
                () => repository.toggle(tracker.id, day),
                repository.undo,
              ),
              onAdjust: (delta) => showUndoableChange(
                messenger,
                'Count updated',
                () => repository.increment(tracker.id, day, delta),
                repository.undo,
              ),
            ),
          if (progress != null) ...[
            if (tracker.kind == TrackerKind.weekly &&
                progress.weekTarget > 0) ...[
              Text(
                '${progress.weekCount} / ${progress.weekTarget} this week'
                '${progress.weekFrozen ? ' · Frozen' : ''}',
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: (progress.weekCount / progress.weekTarget)
                    .clamp(0, 1)
                    .toDouble(),
                minHeight: 4,
              ),
            ],
            Text(
              'Streak ${progress.current} · Best ${progress.best} · Total ${progress.total}'
              '  (${tracker.kind == TrackerKind.weekly ? 'weeks' : 'days'} for streaks)',
              style: const TextStyle(color: secondary, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
