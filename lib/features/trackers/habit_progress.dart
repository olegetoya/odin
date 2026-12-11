import '../../core/day.dart';
import 'tracker.dart';

class HabitProgress {
  const HabitProgress({
    required this.current,
    required this.best,
    required this.total,
    this.weekCount = 0,
    this.weekTarget = 0,
    this.weekFrozen = false,
  });

  final int current;
  final int best;
  final int total;
  final int weekCount;
  final int weekTarget;
  final bool weekFrozen;

  factory HabitProgress.calculate(
    Tracker tracker,
    TrackerSnapshot data,
    DateTime through, {
    DateTime? currentDay,
    DateTime? from,
  }) {
    final first = from == null || from.isBefore(tracker.start)
        ? tracker.start
        : from;
    final today = localDay(currentDay ?? through);
    final anchor = localDay(through);
    final archived = tracker.archived;
    final last = archived != null && archived.isBefore(anchor)
        ? archived
        : anchor;
    final done = {
      for (final row
          in (data.entries[tracker.id] ?? const <DateTime, TrackerEntry>{})
              .entries)
        if (row.value.value == true &&
            tracker.covers(row.key) &&
            !row.key.isBefore(first) &&
            !row.key.isAfter(last))
          row.key,
    };
    var current = 0;
    var best = 0;
    void success() {
      current++;
      if (current > best) best = current;
    }

    if (tracker.kind == TrackerKind.daily) {
      for (var day = first; !day.isAfter(last); day = localDay(day, 1)) {
        if (!tracker.covers(day) ||
            data.conditions(day).legacyProtection ||
            data.protectsMiss(tracker, day)) {
          continue;
        }
        if (done.contains(day)) {
          success();
        } else if (day.isBefore(today) && !tracker.archiveDay(day)) {
          current = 0;
        }
      }
      return HabitProgress(current: current, best: best, total: done.length);
    }

    final currentWeek = weekStart(last);
    final firstWeek = weekStart(first);
    var weekCount = 0;
    var weekGoal = 0;
    var weekFrozen = false;
    for (
      var week = firstWeek;
      !week.isAfter(currentWeek);
      week = localDay(week, 7)
    ) {
      final outcome = data.weeklyHabit(
        tracker,
        week,
        last,
        today,
        fromDate: from == null ? null : first,
      );
      if (week == currentWeek) {
        weekGoal = outcome.target;
        weekCount = outcome.count;
        weekFrozen = outcome.neutral;
      }
      if (!outcome.eligible) continue;
      if (outcome.count >= outcome.target) {
        success();
      } else {
        current = 0;
      }
    }
    return HabitProgress(
      current: current,
      best: best,
      total: done.length,
      weekCount: weekCount,
      weekTarget: weekGoal,
      weekFrozen: weekFrozen,
    );
  }
}
