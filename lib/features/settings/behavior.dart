import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_repository.dart';
import '../reviews/review_workspace.dart';
import '../trackers/tracker.dart';

class BehaviorSettings extends StatelessWidget {
  const BehaviorSettings(this.facts, this.workspace, this.now, {super.key});
  final ReviewFacts facts;
  final ReviewWorkspace workspace;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Panel(
    'Planning & habits',
    Column(
      children: [
        for (final (kind, title) in [
          (ReviewKind.daily, 'Daily Review'),
          (ReviewKind.weekly, 'Weekly Review'),
        ])
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            value: facts.history.enabled(kind, now),
            onChanged: (value) =>
                _save(context, () => workspace.reviews.setMode(kind, value)),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enable Streak Freeze'),
          value: freezeEnabled(facts.history.preferences),
          onChanged: (value) => _freeze(context, value),
        ),
      ],
    ),
  );

  Future<void> _freeze(BuildContext context, bool enabled) =>
      _save(context, () async {
        if (await workspace.trackers.setFreezeEnabled(enabled) ||
            !context.mounted) {
          return;
        }
        final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Disable Streak Freeze?'),
            content: const Text(
              'This ends any active freeze today and cancels scheduled protection. Earlier protected dates stay in your history.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('End and disable'),
              ),
            ],
          ),
        );
        if (confirm == true) {
          await workspace.trackers.setFreezeEnabled(false, endActive: true);
        }
      });

  Future<void> _save(BuildContext context, Future<void> Function() save) async {
    try {
      await save();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the setting. Try again.'),
          ),
        );
      }
    }
  }
}

class MotionSettings extends StatelessWidget {
  const MotionSettings({
    required this.classic,
    required this.haptics,
    required this.reducedMotion,
    required this.save,
    super.key,
  });
  final bool classic;
  final bool haptics;
  final bool reducedMotion;
  final Future<void> Function(String, int) save;

  @override
  Widget build(BuildContext context) => Panel(
    'Streaks & motion',
    Column(
      children: [
        DropdownButtonFormField<bool>(
          key: ValueKey(classic),
          initialValue: classic,
          decoration: const InputDecoration(labelText: 'Streak display'),
          items: const [
            DropdownMenuItem(value: false, child: Text('Dynamic')),
            DropdownMenuItem(value: true, child: Text('Classic')),
          ],
          onChanged: (value) => save('classic_streaks', value! ? 1 : 0),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Haptic feedback'),
          value: haptics,
          onChanged: (value) => save('habit_haptics', value ? 1 : 0),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Reduced motion'),
          value: reducedMotion,
          onChanged: (value) => save('reduced_motion', value ? 1 : 0),
        ),
      ],
    ),
  );
}
