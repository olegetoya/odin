import 'package:material_ui/material_ui.dart';

import '../../app/time_editor.dart';

import '../settings/settings_section.dart';
import '../../core/day.dart';
import '../tasks/task_dialogs.dart';
import 'review_facts.dart';
import 'review_repository.dart';

enum ReviewReminder { daily, weeklyReview, weeklyPlanning, gentle }

class ReviewSchedule {
  const ReviewSchedule(this.preferences);
  final Map<String, int> preferences;

  int get start => preferences['review_reminder_start'] ?? 22 * 60;
  int get end => preferences['review_reminder_end'] ?? 2 * 60;
  int get lateCutoff => preferences['review_late_cutoff'] ?? 2 * 60;
  int get interval => preferences['review_reminder_interval'] ?? 60;
  int get gentleDays => preferences['review_gentle_days'] ?? 3;
  String key(ReviewReminder kind) => 'review_reminder_${kind.name}';
  bool enabled(ReviewReminder kind) => preferences[key(kind)] != 0;

  DateTime? target(DateTime now) {
    final minute = now.hour * 60 + now.minute;
    if (start < end) {
      return minute >= start && minute < end ? localDay(now) : null;
    }
    if (minute >= start) return localDay(now);
    if (minute < end) return localDay(now, -1);
    return null;
  }

  DateTime? previousDraft(DateTime now, ReviewFacts facts) {
    if (now.hour * 60 + now.minute >= lateCutoff ||
        !facts.history.enabled(ReviewKind.daily, now)) {
      return null;
    }
    final date = localDay(now, -1);
    final day = facts.on(date);
    final first = facts.history.firstUse;
    return day.reviewRequired &&
            !day.completed &&
            (day.hasData || (first != null && !date.isBefore(first)))
        ? date
        : null;
  }

  /// Calendar dates at a reminder slot. Delivery can deduplicate by kind, date and time.
  Map<ReviewReminder, DateTime> due(
    DateTime now,
    ReviewFacts facts, {
    required bool planningDone,
  }) {
    final date = target(now);
    final minute = now.hour * 60 + now.minute;
    final elapsed = (minute - start + 1440) % 1440;
    if (date == null || elapsed % interval != 0) return const {};
    final sunday = date.weekday == DateTime.sunday;
    final week = weekStart(date);
    final daily =
        facts.history.enabled(ReviewKind.daily, now) &&
        facts.history.enabled(ReviewKind.daily, date);
    return {
      if (daily && enabled(ReviewReminder.daily) && !facts.on(date).completed)
        ReviewReminder.daily: date,
      if (sunday &&
          facts.history.enabled(ReviewKind.weekly, now) &&
          facts.history.enabled(ReviewKind.weekly, date) &&
          enabled(ReviewReminder.weeklyReview) &&
          facts.history.weekly[week]?.completedAt == null)
        ReviewReminder.weeklyReview: week,
      if (sunday && enabled(ReviewReminder.weeklyPlanning) && !planningDone)
        ReviewReminder.weeklyPlanning: localDay(week, 7),
      if (date == localDay(now) &&
          elapsed == 0 &&
          daily &&
          enabled(ReviewReminder.gentle) &&
          facts
                  .missedSinceLastReview(
                    now,
                    graceEndMinute: lateCutoff,
                    honorDismissal: false,
                  )
                  .length ==
              gentleDays &&
          !facts.on(date).completed)
        ReviewReminder.gentle: date,
    };
  }
}

class ReviewReminderSettings extends StatelessWidget {
  const ReviewReminderSettings(
    this.schedule,
    this.repository,
    this.history,
    this.now, {
    super.key,
  });
  final ReviewSchedule schedule;
  final ReviewRepository repository;
  final ReviewHistory history;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final daily = history.enabled(ReviewKind.daily, now);
    final weekly = history.enabled(ReviewKind.weekly, now);
    const needsDaily =
        'Enable Daily Review in Planning & reviews to use this reminder.';
    const needsWeekly =
        'Enable Weekly Review in Planning & reviews to use this reminder.';
    Widget reminder(ReviewReminder kind, String label, {String? disabled}) =>
        SettingSwitch(
          label,
          schedule.enabled(kind),
          disabled != null
              ? null
              : (enabled) =>
                    _save(context, schedule.key(kind), enabled ? 1 : 0),
          help: disabled,
        );
    return SettingsSection(
      'Notifications & reminders',
      [
        reminder(
          ReviewReminder.daily,
          'Daily review reminder',
          disabled: daily ? null : needsDaily,
        ),
        reminder(
          ReviewReminder.weeklyReview,
          'Weekly review reminder',
          disabled: weekly ? null : needsWeekly,
        ),
        reminder(ReviewReminder.weeklyPlanning, 'Weekly planning'),
      ],
      more: [
        for (final (label, minute, start) in [
          ('From', schedule.start, true),
          ('Until', schedule.end, false),
        ])
          SettingRow(
            label,
            TextButton(
              onPressed: () => _pick(context, start: start),
              child: Text(timeOfDay(minute).format(context)),
            ),
          ),
        SettingRow(
          'Repeat interval',
          SettingChoice<int>(
            schedule.interval,
            {
              for (final minutes in [30, 60, 120]) minutes: '$minutes min',
            },
            (minutes) {
              if (minutes != null) {
                _save(context, 'review_reminder_interval', minutes);
              }
            },
          ),
        ),
        reminder(
          ReviewReminder.gentle,
          'Gentle reminders',
          disabled: daily ? null : needsDaily,
        ),
        SettingRow(
          'Gentle reminder after',
          SettingChoice<int>(
            schedule.gentleDays,
            {for (var days = 3; days <= 7; days++) days: '$days days'},
            daily && schedule.enabled(ReviewReminder.gentle)
                ? (days) {
                    if (days != null) {
                      _save(context, 'review_gentle_days', days);
                    }
                  }
                : null,
          ),
          enabled: daily && schedule.enabled(ReviewReminder.gentle),
          help: !daily
              ? needsDaily
              : !schedule.enabled(ReviewReminder.gentle)
              ? 'Enable Gentle reminders to use this threshold.'
              : null,
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Delivery will be available when system notifications are connected.',
          ),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context, {required bool start}) async {
    final result = await pickOdinTime(
      context: context,
      initialTime: timeOfDay(start ? schedule.start : schedule.end),
    );
    if (result == null || !context.mounted) return;
    final minute = result.hour * 60 + result.minute;
    if (minute == (start ? schedule.end : schedule.start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose different start and end times.')),
      );
      return;
    }
    await _save(
      context,
      start ? 'review_reminder_start' : 'review_reminder_end',
      minute,
    );
  }

  Future<void> _save(BuildContext context, String key, int value) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repository.setPreference(key, value);
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not save reminder settings.')),
        );
      }
    }
  }
}
