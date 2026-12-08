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
    DateTime through,
  ) {
    final today = localDay(through);
    final archived = tracker.archived;
    final last = archived != null && archived.isBefore(today)
        ? archived
        : today;
    final done = {
      for (final row
          in (data.entries[tracker.id] ?? const <DateTime, TrackerEntry>{})
              .entries)
        if (row.value.value == true &&
            tracker.covers(row.key) &&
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
      for (
        var day = tracker.start;
        !day.isAfter(last);
        day = localDay(day, 1)
      ) {
        if (data.conditions(day).dailyHabitsExcused) continue;
        if (done.contains(day)) {
          success();
        } else if (day.isBefore(today) && day != archived) {
          current = 0;
        }
      }
      return HabitProgress(current: current, best: best, total: done.length);
    }

    final currentWeek = weekStart(last);
    final firstWeek = weekStart(tracker.start);
    final counts = <DateTime, int>{};
    for (final day in done) {
      counts.update(weekStart(day), (count) => count + 1, ifAbsent: () => 1);
    }
    var weekGoal = 0;
    var weekFrozen = false;
    for (
      var week = firstWeek;
      !week.isAfter(currentWeek);
      week = localDay(week, 7)
    ) {
      final sunday = localDay(week, 6);
      final from = week.isBefore(tracker.start) ? tracker.start : week;
      final end = sunday.isAfter(last) ? last : sunday;
      final target = data.goal(tracker, end)?.target ?? 1;
      final frozen = data.illness.any((period) => period.overlaps(from, end));
      if (week == currentWeek) {
        weekGoal = target;
        weekFrozen = frozen;
      }
      if (frozen) continue;
      if ((counts[week] ?? 0) >= target) {
        success();
      } else if (sunday.isBefore(today) &&
          (archived == null || !sunday.isAfter(archived)) &&
          8 - from.weekday >= target) {
        current = 0;
      }
    }
    return HabitProgress(
      current: current,
      best: best,
      total: done.length,
      weekCount: counts[currentWeek] ?? 0,
      weekTarget: weekGoal,
      weekFrozen: weekFrozen,
    );
  }
}
