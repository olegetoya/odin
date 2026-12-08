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

  Future<void> _comment(BuildContext context, String? initial) async {
    var draft = initial ?? '';
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Comment'),
        content: TextFormField(
          autofocus: true,
          initialValue: draft,
          maxLines: 3,
          onChanged: (value) => draft = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!context.mounted || note == null) return;
    await runUndoableChange(
      context,
      'Comment updated',
      () => repository.setNote(tracker.id, day, note),
      repository.undo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = data.entry(tracker, day);
    final value = entry?.value;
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
              if (editable)
                IconButton(
                  tooltip: entry?.note == null
                      ? 'Add comment for ${tracker.title}'
                      : 'Edit comment for ${tracker.title}',
                  onPressed: () => _comment(context, entry?.note),
                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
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
              onAdjust: (delta) => showUndoableChange(
                messenger,
                'Count updated',
                () => repository.increment(tracker.id, day, delta),
                repository.undo,
              ),
            ),
          if (entry?.note != null)
            Text(entry!.note!, style: const TextStyle(color: secondary)),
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
