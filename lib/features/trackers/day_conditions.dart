import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

class StreakFreezeButton extends StatelessWidget {
  const StreakFreezeButton(
    this.data,
    this.repository, {
    this.compact = false,
    super.key,
  });

  final TrackerSnapshot data;
  final TrackerRepository repository;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final active = data.freezeActive;
    final accent = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: active ? 'End Streak Freeze' : 'Start Streak Freeze',
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: active ? accent : border),
          backgroundColor: active ? accent.withValues(alpha: .14) : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: () => changeStreakFreeze(context, data, repository),
        icon: const Icon(Icons.ac_unit, size: 17),
        label: Text(
          active
              ? 'Frozen'
              : compact
              ? 'Freeze'
              : 'Streak Freeze',
        ),
      ),
    );
  }
}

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
              'Protects habit streaks starting today. Actual completions still count.',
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
  if (!enabled) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('End Streak Freeze?'),
        content: const Text('Today stays protected. The freeze ends tomorrow.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('End freeze'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
  }
  await runChange(context, () => repository.setFreeze(enabled, reason: reason));
}
