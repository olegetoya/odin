import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';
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
  Widget build(BuildContext context) => Panel(
    'Review reminders',
    Column(
      children: [
        for (final (kind, label) in [
          if (history.enabled(ReviewKind.daily, now))
            (ReviewReminder.daily, 'Daily review reminder'),
          if (history.enabled(ReviewKind.weekly, now))
            (ReviewReminder.weeklyReview, 'Weekly review reminder'),
          (ReviewReminder.weeklyPlanning, 'Weekly planning'),
          if (history.enabled(ReviewKind.daily, now))
            (ReviewReminder.gentle, 'Gentle reminders'),
        ])
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(label),
            value: schedule.enabled(kind),
            onChanged: (enabled) =>
                _save(context, schedule.key(kind), enabled ? 1 : 0),
          ),
        Wrap(
          children: [
            TextButton(
              onPressed: () => _pick(context, start: true),
              child: Text('From ${timeOfDay(schedule.start).format(context)}'),
            ),
            TextButton(
              onPressed: () => _pick(context, start: false),
              child: Text('Until ${timeOfDay(schedule.end).format(context)}'),
            ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Repeat interval'),
          trailing: DropdownButton<int>(
            value: schedule.interval,
            items: [
              for (final minutes in [30, 60, 120])
                DropdownMenuItem(value: minutes, child: Text('$minutes min')),
            ],
            onChanged: (minutes) {
              if (minutes != null) {
                _save(context, 'review_reminder_interval', minutes);
              }
            },
          ),
        ),
        if (history.enabled(ReviewKind.daily, now))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Late review cutoff'),
            trailing: TextButton(
              onPressed: () async {
                final time = await showTimePicker(
                  context: context,
                  initialTime: timeOfDay(schedule.lateCutoff),
                );
                if (context.mounted && time != null) {
                  await _save(
                    context,
                    'review_late_cutoff',
                    time.hour * 60 + time.minute,
                  );
                }
              },
              child: Text(timeOfDay(schedule.lateCutoff).format(context)),
            ),
          ),
        if (history.enabled(ReviewKind.daily, now))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Gentle reminder after'),
            trailing: DropdownButton<int>(
              value: schedule.gentleDays,
              items: [
                for (var days = 3; days <= 7; days++)
                  DropdownMenuItem(value: days, child: Text('$days days')),
              ],
              onChanged: (days) {
                if (days != null) _save(context, 'review_gentle_days', days);
              },
            ),
          ),
        const Text(
          'Delivery will be available when system notifications are connected.',
        ),
      ],
    ),
  );

  Future<void> _pick(BuildContext context, {required bool start}) async {
    final result = await showTimePicker(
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
