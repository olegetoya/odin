import '../../core/day.dart';
import '../tasks/task.dart';
import '../trackers/habit_progress.dart';
import '../trackers/tracker.dart';
import 'review_repository.dart';

enum DayStatus {
  perfect('Perfect'),
  partial('Partial'),
  failed('Failed'),
  unplanned('Unplanned'),
  missed('Missed'),
  unconfirmed('Unconfirmed');

  const DayStatus(this.label);
  final String label;
}

class DayReviewSummary {
  DayReviewSummary(
    this.day,
    this.tasks,
    this.active,
    this.trackers,
    this.record,
    this.reviewRequired,
  );
  final DateTime day;
  final List<Task> tasks;
  final List<Tracker> active;
  final TrackerSnapshot trackers;
  final DailyRecord? record;
  final bool reviewRequired;

  List<Tracker> get dailyHabits =>
      active.where((item) => item.kind == TrackerKind.daily).toList();
  List<Tracker> get requiredHabits =>
      dailyHabits.where((item) => !trackers.protectsMiss(item, day)).toList();
  int get completeTasks => tasks.where((task) => task.done).length;
  int get trackerValues => active.where(_hasTrackerValue).length;
  bool get completed => record?.completedAt != null;
  bool get hasActivity =>
      completeTasks > 0 || trackerValues > 0 || record != null;

  bool _hasTrackerValue(Tracker tracker) {
    final value = trackers.value(tracker, day);
    return tracker.kind.checkable ? value == true : value != null;
  }

  bool get hasData => tasks.isNotEmpty || hasActivity;

  String get reviewLabel {
    if (completed) return 'Recorded';
    if (record?.mood != null && record?.fullStarted != true) {
      return 'Quick check-in';
    }
    if (record != null) return 'Draft';
    return 'No report';
  }

  DayStatus status(DateTime today, DateTime? firstUse) {
    if (day.isAfter(localDay(today))) {
      return tasks.isEmpty ? DayStatus.unplanned : DayStatus.unconfirmed;
    }
    if (completed || !reviewRequired) {
      if (tasks.isEmpty) return DayStatus.unplanned;
      final doneHabits = dailyHabits
          .where((tracker) => trackers.value(tracker, day) == true)
          .length;
      if (completeTasks == tasks.length && doneHabits == dailyHabits.length) {
        return DayStatus.perfect;
      }
      return completeTasks + doneHabits == 0
          ? (!completed && day == localDay(today)
                ? DayStatus.unconfirmed
                : DayStatus.failed)
          : DayStatus.partial;
    }
    if (hasActivity) return DayStatus.unconfirmed;
    if (day.isBefore(localDay(today)) &&
        (tasks.isNotEmpty || (firstUse != null && !day.isBefore(firstUse)))) {
      return DayStatus.missed;
    }
    return tasks.isEmpty ? DayStatus.unplanned : DayStatus.unconfirmed;
  }
}

class ReviewFacts {
  const ReviewFacts(this.tasks, this.trackers, this.history);
  final TaskPlan tasks;
  final TrackerSnapshot trackers;
  final ReviewHistory history;

  DayReviewSummary on(DateTime date) {
    final day = localDay(date);
    return DayReviewSummary(
      day,
      tasks.on(day),
      trackers.trackers
          .where(
            (tracker) =>
                tracker.covers(day) &&
                (!tracker.kind.legacy ||
                    trackers.entry(tracker, day)?.value != null),
          )
          .toList(),
      trackers,
      history.daily[day],
      history.enabled(ReviewKind.daily, day),
    );
  }

  ({int current, int best}) consistency(DateTime asOf) {
    final today = localDay(asOf);
    final days =
        history.daily.keys
            .where((day) => !day.isAfter(today) && on(day).completed)
            .toList()
          ..sort();
    DateTime? previous;
    var run = 0;
    var best = 0;
    for (final day in days) {
      run = previous != null && day == localDay(previous, 1) ? run + 1 : 1;
      if (run > best) best = run;
      previous = day;
    }
    final current = previous != null && !previous.isBefore(localDay(today, -1))
        ? run
        : 0;
    return (current: current, best: best);
  }

  List<DateTime> missedSinceLastReview(
    DateTime now, {
    int graceEndMinute = 120,
    bool honorDismissal = true,
  }) {
    final first = history.firstUse;
    if (!history.enabled(ReviewKind.daily, now) ||
        first == null ||
        (honorDismissal && history.welcomeAcknowledged == localDay(now))) {
      return [];
    }
    final minute = now.hour * 60 + now.minute;
    final start = localDay(now, minute < graceEndMinute ? -2 : -1);
    final missed = <DateTime>[];
    for (
      var day = start;
      !day.isBefore(first) &&
          history.enabled(ReviewKind.daily, day) &&
          !on(day).completed;
      day = localDay(day, -1)
    ) {
      missed.add(day);
    }
    return missed;
  }

  WeeklySummary week(DateTime date, DateTime through) {
    final monday = weekStart(date);
    final sunday = localDay(monday, 6);
    final bound = localDay(through);
    final end = bound.isBefore(sunday) ? bound : sunday;
    final days = [
      for (var day = monday; !day.isAfter(end); day = localDay(day, 1)) on(day),
    ];
    return WeeklySummary(
      days.length,
      days.fold(0, (total, day) => total + day.tasks.length),
      days.fold(0, (total, day) => total + day.completeTasks),
      days
          .where(
            (day) => day.status(bound, history.firstUse) == DayStatus.perfect,
          )
          .length,
      days.where((day) => day.completed).length,
      days.where((day) => day.reviewRequired).length,
      days.any((day) => day.hasData),
      [
        for (final tracker in trackers.trackers)
          if (tracker.kind == TrackerKind.weekly &&
              !end.isBefore(monday) &&
              !tracker.start.isAfter(end) &&
              (tracker.archived == null || !tracker.archived!.isBefore(monday)))
            (
              tracker: tracker,
              progress: HabitProgress.calculate(tracker, trackers, end),
            ),
      ],
    );
  }

  ({double planned, double completed, int weeks})? weeklyAverage(
    DateTime today,
  ) {
    final closedBefore = weekStart(today);
    final observed = {
      ...tasks.firstCandidates,
      for (final entries in trackers.entries.values)
        for (final entry in entries.entries)
          if (entry.value.value != null && entry.value.value != false)
            entry.key,
      if (history.firstUse != null) history.firstUse!,
    }.where((day) => day.isBefore(closedBefore)).toList()..sort();
    if (observed.isEmpty) return null;
    final first = observed.first;
    final firstWeek = weekStart(first);
    final skipPartial =
        firstWeek.isBefore(first) &&
        !List.generate(
          7,
          (i) => on(localDay(firstWeek, i)),
        ).any((day) => day.hasData);
    final start = skipPartial ? localDay(firstWeek, 7) : firstWeek;
    int utcDay(DateTime d) =>
        DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch;
    final weeks =
        (utcDay(closedBefore) - utcDay(start)) ~/
        const Duration(days: 7).inMilliseconds;
    var planned = 0;
    var completed = 0;
    for (final entry
        in tasks.between(start, localDay(closedBefore, -1)).entries) {
      if (entry.key.isBefore(start) || !entry.key.isBefore(closedBefore)) {
        continue;
      }
      planned += entry.value.length;
      completed += entry.value.where((task) => task.done).length;
    }
    return weeks == 0
        ? null
        : (
            planned: planned / weeks,
            completed: completed / weeks,
            weeks: weeks,
          );
  }
}

class WeeklySummary {
  const WeeklySummary(
    this.days,
    this.planned,
    this.completedTasks,
    this.perfectDays,
    this.reports,
    this.expectedReports,
    this.hasData,
    this.habits,
  );
  final int days;
  final int planned;
  final int completedTasks;
  final int perfectDays;
  final int reports;
  final int expectedReports;
  final bool hasData;
  final List<({Tracker tracker, HabitProgress progress})> habits;

  double? get completion => planned == 0 ? null : completedTasks / planned;
}
