import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

class FreezeIndicator extends StatelessWidget {
  const FreezeIndicator(this.period, {this.active = true, super.key});
  final IllnessPeriod period;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final label = active ? 'Streak Freeze active' : 'Streak Freeze';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.ac_unit, size: 15, color: secondary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            period.reason == null ? label : '$label · ${period.reason!}',
            maxLines: active ? 2 : null,
            overflow: active ? TextOverflow.ellipsis : null,
            style: const TextStyle(color: secondary),
          ),
        ),
      ],
    );
  }
}

Future<void> changeStreakFreeze(
  BuildContext context,
  TrackerSnapshot data,
  TrackerRepository repository,
) async {
  final enabled = !data.freezeActive;
  String? reason;
  if (enabled) {
    var text = '';
    reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start Streak Freeze'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            const Text(
              'All habits pause until you end the freeze. '
              'Recorded values are kept.',
            ),
            TextField(
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
              onChanged: (value) => text = value,
            ),
          ],
        ),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, text),
            child: const Text('Start freeze'),
          ),
        ],
      ),
    );
    if (!context.mounted || reason == null) return;
  }
  await runUndoableChange(
    context,
    enabled ? 'Streak Freeze active' : 'Habits resume tomorrow',
    () => repository.setFreeze(enabled, reason: reason),
    repository.undo,
  );
}
