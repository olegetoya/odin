import 'package:material_ui/material_ui.dart';

import '../../app/time_editor.dart';

import '../tasks/task_dialogs.dart';
import '../reviews/review_schedule.dart';
import 'settings_section.dart';
import '../../app/layout.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_repository.dart';
import '../reviews/review_workspace.dart';
import '../trackers/tracker.dart';

class BehaviorSettings extends StatelessWidget {
  const BehaviorSettings(
    this.facts,
    this.workspace,
    this.now, {
    required this.classic,
    required this.haptics,
    required this.save,
    super.key,
  });
  final ReviewFacts facts;
  final ReviewWorkspace workspace;
  final DateTime now;
  final bool classic, haptics;
  final Future<void> Function(String, int) save;

  @override
  Widget build(BuildContext context) {
    final history = facts.history;
    final schedule = ReviewSchedule(history.preferences);
    return Column(
      spacing: OdinLayout.gap,
      children: [
        SettingsSection(
          'Habits & streaks',
          [
            SettingSwitch(
              'Enable Streak Freeze',
              freezeEnabled(history.preferences),
              (value) => _freeze(context, value),
            ),
            SettingRow(
              'Streak display',
              SettingChoice(classic, const {
                false: 'Dynamic',
                true: 'Classic',
              }, (value) => save('classic_streaks', value! ? 1 : 0)),
            ),
          ],
          more: [
            SettingSwitch(
              'Haptic feedback',
              haptics,
              (value) => save('habit_haptics', value ? 1 : 0),
            ),
          ],
        ),
        SettingsSection(
          'Planning & reviews',
          [
            for (final (kind, label) in [
              (ReviewKind.daily, 'Daily Review'),
              (ReviewKind.weekly, 'Weekly Review'),
            ])
              SettingSwitch(
                label,
                history.enabled(kind, now),
                (value) => _save(
                  context,
                  () => workspace.reviews.setMode(kind, value),
                ),
              ),
          ],
          more: [
            if (history.enabled(ReviewKind.daily, now))
              SettingRow(
                'Late review cutoff',
                TextButton(
                  onPressed: () async {
                    final time = await pickOdinTime(
                      context: context,
                      initialTime: timeOfDay(schedule.lateCutoff),
                    );
                    if (context.mounted && time != null) {
                      await _save(
                        context,
                        () => workspace.reviews.setPreference(
                          'review_late_cutoff',
                          time.hour * 60 + time.minute,
                        ),
                      );
                    }
                  },
                  child: Text(timeOfDay(schedule.lateCutoff).format(context)),
                ),
              ),
          ],
        ),
        ReviewReminderSettings(schedule, workspace.reviews, history, now),
      ],
    );
  }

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
