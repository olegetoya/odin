import 'package:material_ui/material_ui.dart';

import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

class IllnessFreezeControls extends StatelessWidget {
  const IllnessFreezeControls({
    required this.day,
    required this.today,
    required this.data,
    required this.repository,
    super.key,
  });

  final DateTime day;
  final DateTime today;
  final TrackerSnapshot data;
  final TrackerRepository repository;

  @override
  Widget build(BuildContext context) {
    final conditions = data.conditions(day);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (conditions.frozen) const Text('Habits frozen'),
        if (day == today)
          TextButton(
            onPressed: () => changeIllnessFreeze(context, data, repository),
            child: Text(
              data.freezeActive ? 'End illness freeze' : 'Illness freeze',
            ),
          ),
      ],
    );
  }
}

Future<void> changeIllnessFreeze(
  BuildContext context,
  TrackerSnapshot data,
  TrackerRepository repository,
) async {
  final enabled = !data.freezeActive;
  if (enabled) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Are you sure?'),
        content: const Text(
          'Illness freeze applies to all habits until you end it. '
          'Frozen days and affected weeks pause streaks. '
          'Any values you record are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start illness freeze'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
  }
  await runUndoableChange(
    context,
    enabled ? 'Habits frozen' : 'Habits resume tomorrow',
    () => repository.setFreeze(enabled),
    repository.undo,
  );
}
